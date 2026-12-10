#import "DKRuntimeLog.h"
#import "DKKeys.h"
#import "DKRuntimeLoadGuard.h"
#import <errno.h>
#import <fcntl.h>
#import <math.h>
#import <os/lock.h>
#import <stdatomic.h>
#import <sys/stat.h>
#import <stdbool.h>
#import <stdio.h>
#import <unistd.h>

static const NSUInteger kDKLogFileLimit = 256 * 1024;
static const unsigned kDKLogQueueLimit = 256;
static char kDKLogQueueKey;
static dispatch_queue_t gLogQueue;
static atomic_bool gLogEnabled;
static atomic_uint gPendingEvents;
static atomic_uint gDroppedEvents;
static NSString *gLogDirectory;
static NSISO8601DateFormatter *gLogFormatter;
static NSString *gLogSession;
static NSString *gLogStorageError;
static os_unfair_lock gThrottleLock = OS_UNFAIR_LOCK_INIT;
static NSMutableDictionary<NSString *, NSNumber *> *gThrottleTimes;

static NSString *DKLogPath(BOOL previous) {
    return [gLogDirectory stringByAppendingPathComponent:previous ? @"runtime.previous.jsonl" : @"runtime.jsonl"];
}

static void DKLogInitialize(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSUserDefaults.standardUserDefaults registerDefaults:@{DKKeyRuntimeLogEnabled: @YES}];
        atomic_init(&gLogEnabled, [NSUserDefaults.standardUserDefaults boolForKey:DKKeyRuntimeLogEnabled]);
        atomic_init(&gPendingEvents, 0);
        atomic_init(&gDroppedEvents, 0);
        gLogQueue = dispatch_queue_create("com.dykiller.runtime-log", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
        dispatch_queue_set_specific(gLogQueue, &kDKLogQueueKey, &kDKLogQueueKey, NULL);
        NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
        NSString *base = support ?: NSTemporaryDirectory();
        gLogDirectory = [[base stringByAppendingPathComponent:@"DYKiller"] stringByAppendingPathComponent:@"Logs"];
        gLogSession = NSUUID.UUID.UUIDString;
        gLogFormatter = [NSISO8601DateFormatter new];
        gLogFormatter.formatOptions = NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds;
        gThrottleTimes = [NSMutableDictionary dictionary];
    });
}

BOOL DKRuntimeLogEnabled(void) {
    DKLogInitialize();
    return atomic_load_explicit(&gLogEnabled, memory_order_relaxed);
}

static NSString *DKLogShortString(NSString *value, NSUInteger limit) {
    if (![value isKindOfClass:NSString.class]) return @"";
    if (value.length <= limit) return value;
    return [value substringWithRange:[value rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, limit)]];
}

static NSDictionary *DKLogFields(NSDictionary *fields) {
    NSMutableDictionary *safe = [NSMutableDictionary dictionary];
    for (id key in fields) {
        if (safe.count >= 24) break;
        if (![key isKindOfClass:NSString.class]) continue;
        id value = fields[key];
        if ([value isKindOfClass:NSString.class]) safe[DKLogShortString(key, 64)] = DKLogShortString(value, 256);
        else if ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue])) safe[DKLogShortString(key, 64)] = value;
        else if ([value isKindOfClass:NSArray.class]) {
            NSMutableArray *numbers = [NSMutableArray array];
            for (id number in value) {
                if (numbers.count >= 8) break;
                if ([number isKindOfClass:NSNumber.class] && isfinite([number doubleValue])) [numbers addObject:number];
            }
            if (numbers.count) safe[DKLogShortString(key, 64)] = numbers;
        }
    }
    return safe;
}

static void DKLogWriteAll(int descriptor, NSData *data) {
    off_t originalEnd = lseek(descriptor, 0, SEEK_END);
    const uint8_t *bytes = data.bytes;
    NSUInteger written = 0;
    while (written < data.length) {
        ssize_t count = write(descriptor, bytes + written, data.length - written);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) {
            int writeError = errno;
            BOOL rolledBack = originalEnd >= 0 && ftruncate(descriptor, originalEnd) == 0;
            gLogStorageError = [NSString stringWithFormat:@"write errno=%d rollback=%@", writeError, rolledBack ? @"yes" : @"no"];
            return;
        }
        written += (NSUInteger)count;
    }
}

// 上次进程可能在 write 中途退出。继续写入前丢弃末尾未完成的一行。
static BOOL DKLogRepairTail(int descriptor) {
    off_t end = lseek(descriptor, 0, SEEK_END);
    if (end <= 0) return end == 0;
    uint8_t chunk[4096];
    off_t cursor = end;
    while (cursor > 0) {
        size_t length = (size_t)MIN((off_t)sizeof(chunk), cursor);
        off_t start = cursor - (off_t)length;
        ssize_t count = pread(descriptor, chunk, length, start);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) return NO;
        for (ssize_t i = count - 1; i >= 0; i--) {
            if (chunk[i] == '\n') return start + i + 1 == end || ftruncate(descriptor, start + i + 1) == 0;
        }
        cursor = start;
    }
    return ftruncate(descriptor, 0) == 0;
}

static void DKLogAppend(NSDictionary *record) {
    NSError *error = nil;
    if (![NSFileManager.defaultManager createDirectoryAtPath:gLogDirectory withIntermediateDirectories:YES attributes:nil error:&error]) {
        gLogStorageError = [NSString stringWithFormat:@"directory %@/%ld", error.domain, (long)error.code];
        return;
    }
    [[NSURL fileURLWithPath:gLogDirectory isDirectory:YES] setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:NULL];
    NSData *json = [NSJSONSerialization dataWithJSONObject:record options:NSJSONWritingSortedKeys error:&error];
    if (!json || json.length >= kDKLogFileLimit) return;
    NSMutableData *line = [json mutableCopy];
    [line appendBytes:"\n" length:1];
    NSString *current = DKLogPath(NO);
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:current error:NULL];
    if ([attrs[NSFileSize] unsignedLongLongValue] + line.length > kDKLogFileLimit) {
        NSString *previous = DKLogPath(YES);
        if (rename(current.fileSystemRepresentation, previous.fileSystemRepresentation) != 0) {
            gLogStorageError = [NSString stringWithFormat:@"rotate errno=%d", errno];
            return;
        }
    }
    int descriptor = open(current.fileSystemRepresentation, O_RDWR | O_APPEND | O_CREAT, S_IRUSR | S_IWUSR);
    if (descriptor < 0) {
        gLogStorageError = [NSString stringWithFormat:@"open errno=%d", errno];
        return;
    }
    gLogStorageError = nil;
    if (DKLogRepairTail(descriptor)) DKLogWriteAll(descriptor, line);
    else gLogStorageError = [NSString stringWithFormat:@"repair errno=%d", errno];
    close(descriptor);
}

void DKRuntimeLogEvent(NSString *module, NSString *event, NSDictionary *fields) {
    if (!DKRuntimeLogEnabled()) return;
    unsigned pending = atomic_fetch_add_explicit(&gPendingEvents, 1, memory_order_relaxed);
    if (pending >= kDKLogQueueLimit) {
        atomic_fetch_sub_explicit(&gPendingEvents, 1, memory_order_relaxed);
        atomic_fetch_add_explicit(&gDroppedEvents, 1, memory_order_relaxed);
        return;
    }
    NSString *category = DKLogShortString(module, 48);
    NSString *name = DKLogShortString(event, 64);
    NSDictionary *details = DKLogFields(fields);
    NSDate *date = NSDate.date;
    BOOL main = NSThread.isMainThread;
    dispatch_async(gLogQueue, ^{
        @autoreleasepool {
            if (atomic_load_explicit(&gLogEnabled, memory_order_relaxed)) {
                DKLogAppend(@{@"time": [gLogFormatter stringFromDate:date], @"session": gLogSession,
                              @"pid": @(getpid()), @"module": category, @"event": name, @"mainThread": @(main), @"fields": details});
            }
            atomic_fetch_sub_explicit(&gPendingEvents, 1, memory_order_relaxed);
        }
    });
}

void DKRuntimeLogEventThrottled(NSString *module, NSString *event, NSDictionary *fields, NSTimeInterval minimumInterval) {
    if (!DKRuntimeLogEnabled()) return;
    NSString *key = [NSString stringWithFormat:@"%@/%@", DKLogShortString(module, 48), DKLogShortString(event, 64)];
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    os_unfair_lock_lock(&gThrottleLock);
    NSNumber *last = gThrottleTimes[key];
    BOOL emit = !last || now - last.doubleValue >= MAX(0.0, minimumInterval);
    if (emit) {
        if (gThrottleTimes.count >= 128) [gThrottleTimes removeAllObjects];
        gThrottleTimes[key] = @(now);
    }
    os_unfair_lock_unlock(&gThrottleLock);
    if (emit) DKRuntimeLogEvent(module, event, fields);
}

static NSDictionary *DKLogEnvironment(void) {
    return @{@"plugin": DK_VERSION, @"app": [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"",
             @"build": [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"",
             @"system": NSProcessInfo.processInfo.operatingSystemVersionString, @"pid": @(getpid())};
}

void DKRuntimeLogInstall(void) {
    DKLogInitialize();
    dispatch_async(gLogQueue, ^{
        // 上一进程在分享时被终止，完成回调不会执行；只清本功能专属的遗留副本。
        NSURL *temporary = [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
        for (NSURL *url in [NSFileManager.defaultManager contentsOfDirectoryAtURL:temporary includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:NULL]) {
            if ([url.lastPathComponent hasPrefix:@"DYKillerLog-"]) [NSFileManager.defaultManager removeItemAtURL:url error:NULL];
        }
    });
    DKRuntimeLogEvent(@"runtime", @"session_started", DKLogEnvironment());
    DKRuntimeLogEvent(@"runtime", @"image_context", DKRuntimeLoadGuardDiagnostics());
    for (NSDictionary *image in DKRuntimeLoadGuardLoadedImages()) DKRuntimeLogEvent(@"runtime", @"plugin_image", image);
}

void DKRuntimeLogSetEnabled(BOOL enabled) {
    DKLogInitialize();
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:DKKeyRuntimeLogEnabled];
    atomic_store_explicit(&gLogEnabled, enabled, memory_order_relaxed);
    if (enabled) DKRuntimeLogEvent(@"runtime", @"recording_enabled", DKLogEnvironment());
}

static NSString *DKLogReadOnQueue(void) {
    NSDictionary *environment = DKLogEnvironment();
    NSMutableString *text = [NSMutableString stringWithFormat:@"Douyin-Assistant %@ 诊断日志\n记录状态：%@；总容量上限：512 KiB\nApp %@ (%@)；系统 %@\n丢弃的过量事件：%u\n\n",
                            DK_VERSION, DKRuntimeLogEnabled() ? @"开启" : @"关闭", environment[@"app"], environment[@"build"], environment[@"system"], atomic_load(&gDroppedEvents)];
    NSDictionary *imageContext = DKRuntimeLoadGuardDiagnostics();
    NSArray<NSDictionary *> *loadedImages = DKRuntimeLoadGuardLoadedImages();
    [text appendFormat:@"当前进程：%@；本插件映像：%@；主映像：%@；相关映像：%lu\n",
        imageContext[@"pid"], imageContext[@"name"], [imageContext[@"primary_image"] boolValue] ? @"是" : @"否", (unsigned long)loadedImages.count];
    for (NSDictionary *image in loadedImages) {
        NSMutableString *path = [NSMutableString string];
        for (NSUInteger index = 0; index < [image[@"path_parts"] unsignedIntegerValue]; index++) {
            [path appendString:image[[NSString stringWithFormat:@"path_%lu", (unsigned long)index]] ?: @""];
        }
        [text appendFormat:@"  映像 %@：%@%@\n", image[@"index"], path, [image[@"path_truncated"] boolValue] ? @"…" : @""];
    }
    [text appendString:@"\n"];
    if (gLogStorageError) [text appendFormat:@"日志存储错误：%@\n\n", gLogStorageError];
    for (NSNumber *previous in @[@YES, @NO]) {
        NSError *error = nil;
        NSData *data = [NSData dataWithContentsOfFile:DKLogPath(previous.boolValue) options:0 error:&error];
        if (!data) {
            if (error && !(error.code == NSFileReadNoSuchFileError && [error.domain isEqualToString:NSCocoaErrorDomain])) {
                [text appendFormat:@"读取日志失败：%@/%ld\n", error.domain, (long)error.code];
            }
            continue;
        }
        const uint8_t *bytes = data.bytes;
        NSUInteger completeLength = data.length;
        while (completeLength && bytes[completeLength - 1] != '\n') completeLength--;
        NSString *contents = [[NSString alloc] initWithBytes:bytes length:completeLength encoding:NSUTF8StringEncoding];
        if (!contents && completeLength) [text appendString:@"日志包含无法解码的数据。\n"];
        if (contents.length) [text appendString:contents];
        if (completeLength < data.length) [text appendString:@"\n[忽略一条未写完整的日志]\n"];
    }
    return text;
}

NSString *DKRuntimeLogSnapshot(void) {
    DKLogInitialize();
    if (dispatch_get_specific(&kDKLogQueueKey)) return DKLogReadOnQueue();
    __block NSString *text;
    dispatch_sync(gLogQueue, ^{ text = DKLogReadOnQueue(); });
    return text;
}

void DKRuntimeLogFlush(void) {
    DKLogInitialize();
    if (!dispatch_get_specific(&kDKLogQueueKey)) dispatch_sync(gLogQueue, ^{});
}

void DKRuntimeLogRead(void (^completion)(NSString *text)) {
    DKLogInitialize();
    dispatch_async(gLogQueue, ^{
        NSString *text = DKLogReadOnQueue();
        dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(text); });
    });
}

void DKRuntimeLogClear(void (^completion)(NSError *error)) {
    DKLogInitialize();
    dispatch_async(gLogQueue, ^{
        NSError *error = nil;
        for (NSNumber *previous in @[@YES, @NO]) {
            NSString *path = DKLogPath(previous.boolValue);
            NSError *fileError = nil;
            if (![NSFileManager.defaultManager removeItemAtPath:path error:&fileError]
                && !([fileError.domain isEqualToString:NSCocoaErrorDomain] && fileError.code == NSFileNoSuchFileError)) error = fileError;
        }
        if (!error) gLogStorageError = nil;
        if (!error) atomic_store(&gDroppedEvents, 0);
        os_unfair_lock_lock(&gThrottleLock);
        [gThrottleTimes removeAllObjects];
        os_unfair_lock_unlock(&gThrottleLock);
        dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(error); });
    });
}

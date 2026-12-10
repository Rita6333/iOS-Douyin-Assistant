// 在 macOS 上执行真实 Foundation/文件操作，不依赖 UIKit 或抖音运行时。
#import <Foundation/Foundation.h>
#import <assert.h>
#import "../../src/Debug/DKRuntimeLog.m"

static void Check(BOOL passed, NSString *message) {
    if (!passed) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); }
}

static NSArray *Records(void) {
    NSMutableArray *records = [NSMutableArray array];
    for (NSString *line in [DKRuntimeLogSnapshot() componentsSeparatedByString:@"\n"]) {
        if (![line hasPrefix:@"{"]) continue;
        NSError *error = nil;
        id object = [NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding] options:0 error:&error];
        Check(object != nil && error == nil, @"every event must be valid JSON");
        [records addObject:object];
    }
    return records;
}

int main(void) {
    @autoreleasepool {
        DKLogInitialize();
        NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"DYKillerLogTests-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        dispatch_sync(gLogQueue, ^{ gLogDirectory = directory; });
        DKRuntimeLogSetEnabled(YES);
        DKRuntimeLogEvent(@"test", @"unicode", @{@"geometry": @[@1, @2, @3, @4], @"value": @"中文✓", @"bad": @(NAN)});
        DKRuntimeLogFlush();
        Check([[NSString stringWithContentsOfFile:DKLogPath(NO) encoding:NSUTF8StringEncoding error:NULL] containsString:@"unicode"], @"flush persists queued events without reading a snapshot");
        NSArray *initial = Records();
        Check(initial.count == 2, @"enable and event are persisted");
        NSDictionary *fields = [initial.lastObject objectForKey:@"fields"];
        Check([fields[@"geometry"] count] == 4 && !fields[@"bad"], @"geometry arrays survive; nonfinite values excluded");
        DKRuntimeLogSetEnabled(NO);
        DKRuntimeLogEvent(@"test", @"disabled", @{});
        Check(Records().count == initial.count, @"disabled logging stops new records");
        DKRuntimeLogSetEnabled(YES);
        for (NSUInteger i = 0; i < 20; i++) DKRuntimeLogEventThrottled(@"test", @"once", @{}, 60);
        NSUInteger matches = 0;
        for (NSDictionary *record in Records()) if ([record[@"event"] isEqual:@"once"]) matches++;
        Check(matches == 1, @"throttling deduplicates hot path events");
        dispatch_sync(gLogQueue, ^{
            NSString *padding = [@"" stringByPaddingToLength:1200 withString:@"x" startingAtIndex:0];
            for (NSUInteger i = 0; i < 800; i++) DKLogAppend(@{@"index": @(i), @"payload": padding});
        });
        for (NSNumber *previous in @[@YES, @NO]) {
            NSNumber *bytes = [[NSFileManager.defaultManager attributesOfItemAtPath:DKLogPath(previous.boolValue) error:NULL] objectForKey:NSFileSize];
            Check(bytes.unsignedIntegerValue > 0 && bytes.unsignedIntegerValue <= kDKLogFileLimit, @"both rotated files stay within size limit");
        }
        Check(Records().count > 0, @"rotated logs remain readable");
        dispatch_sync(gLogQueue, ^{
            int fd = open(DKLogPath(NO).fileSystemRepresentation, O_WRONLY | O_APPEND);
            uint8_t tail[] = {'{', '"', 0xe4, 0xb8};
            write(fd, tail, sizeof(tail)); close(fd);
        });
        Check([DKRuntimeLogSnapshot() containsString:@"忽略一条未写完整"], @"partial UTF-8 tail preserves complete prior records");
        Check(Records().count > 0, @"partial tail does not discard file");
        DKRuntimeLogEvent(@"test", @"after_interruption", @{});
        Check([[Records().lastObject objectForKey:@"event"] isEqual:@"after_interruption"], @"next append repairs interrupted tail and preserves history");
        __block BOOL cleared = NO;
        DKRuntimeLogClear(^(NSError *error) { Check(error == nil, @"clear succeeds"); cleared = YES; });
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
        while (!cleared && deadline.timeIntervalSinceNow > 0) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        Check(cleared && Records().count == 0, @"async clear completes and removes persisted records");
        dispatch_sync(gLogQueue, ^{
            DKLogAppend(@{@"event": @"restart_after_clear"});
            DKRuntimeLogFlush();
            Check([DKRuntimeLogSnapshot() containsString:@"restart_after_clear"], @"queue-local snapshot does not deadlock");
        });
        [NSFileManager.defaultManager removeItemAtPath:directory error:NULL];
        puts("Runtime log tests passed: JSON, enable/disable, throttle, rotation, partial UTF-8, clear, queue reentrancy.");
    }
    return 0;
}

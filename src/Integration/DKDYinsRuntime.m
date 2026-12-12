#import "DKDYinsRuntime.h"
#import "DKCompanionIntegrity.h"
#import "DKDySkinRuntime.h"
#import "DKHookCoverage.h"
#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKRuntimeLog.h"
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <string.h>
#if __has_feature(ptrauth_calls)
#include <ptrauth.h>
#endif

static NSString *const DKDYinsModule = @"DYins";
static NSString *const DKDYinsFilename = @"DYins.dylib";
static NSString *const DKDYinsPayloadSHA256 = @"bff3e9ec188234c49932bf80a8b51835025f502ffa2f6ca173666cde68b2fe74";
static NSString *const DKDYinsUUID = @"0c44a2b4-8331-325b-b848-6fac9f1eb528";
static const NSUInteger DKDYinsSignatureOffset = 75216;
static const NSUInteger DKDYinsMaxSize = 1024 * 1024;

typedef struct {
    __unsafe_unretained NSString *className;
    __unsafe_unretained NSString *selectorName;
    __unsafe_unretained NSString *enableKey;
    char returnType;
    DKHookCoverageCounter coverage;
    IMP original;
    BOOL enabledAtLaunch;
    __unsafe_unretained NSString *preflightError;
} DKDYinsHook;

static DKDYinsHook DKDYinsHooks[] = {
    {.className=@"UIWindow", .selectorName=@"makeKeyAndVisible", .returnType='v'},
    {.className=@"UIWindow", .selectorName=@"becomeKeyWindow", .returnType='v'},
    {.className=@"AWEIMBottomTipsContainerView", .selectorName=@"show", .enableKey=@"DYInsHideBottomTips", .returnType='v'},
    {.className=@"AWELongPressPanelTableViewController", .selectorName=@"dataArray", .enableKey=@"DYInsLongPressFilter", .returnType='@'},
};
static DKHookCoverageCounter DKDYinsFileCoverage, DKDYinsLoadCoverage;
static NSString *DKDYinsLoadedPath;
static NSString *DKDYinsReason;
static void *DKDYinsHandle;
static BOOL DKDYinsLookupAttempted;
static BOOL DKDYinsScheduled;
static NSUInteger DKDYinsObservedHooks;

static NSString *DKDYinsResolvePath(const char *value) {
    return value ? [NSString stringWithUTF8String:value].stringByResolvingSymlinksInPath : nil;
}

static NSString *DKDYinsImplementationPath(IMP implementation) {
    if (!implementation) return nil;
#if __has_feature(ptrauth_calls)
    implementation = ptrauth_strip(implementation, ptrauth_key_function_pointer);
#endif
    Dl_info info = {0};
    return dladdr((const void *)implementation, &info) ? DKDYinsResolvePath(info.dli_fname) : nil;
}

static NSUInteger DKDYinsImageCount(void) {
    NSUInteger matches = 0;
    for (uint32_t index = 0; index < _dyld_image_count(); index++) {
        const char *image = _dyld_get_image_name(index);
        const char *basename = image ? strrchr(image, '/') : NULL;
        const char *filename = basename ? basename + 1 : image;
        size_t length = filename ? strlen(filename) : 0;
        BOOL named = length >= strlen("DYins.dylib") && !strncasecmp(filename, "DYins", 5) &&
            !strcasecmp(filename + length - 6, ".dylib");
        if (named || [DKRuntimeLoadGuardImageUUID(_dyld_get_image_header(index)) isEqualToString:DKDYinsUUID]) matches++;
    }
    return matches;
}

static NSArray<NSString *> *DKDYinsCandidates(void) {
    NSMutableOrderedSet<NSString *> *paths = [NSMutableOrderedSet orderedSet];
    Dl_info info = {0};
    if (dladdr((const void *)&DKDYinsStatus, &info)) {
        NSString *directory = DKDYinsResolvePath(info.dli_fname).stringByDeletingLastPathComponent;
        if (directory.isAbsolutePath) {
            NSString *companionDirectory = [directory stringByAppendingPathComponent:@"Douyin-Assistant"];
            [paths addObject:[companionDirectory stringByAppendingPathComponent:DKDYinsFilename]];
        }
    }
    NSString *bundle = NSBundle.mainBundle.bundlePath.stringByResolvingSymlinksInPath;
    if (bundle.isAbsolutePath) for (NSString *subdirectory in @[@"Frameworks", @"PlugIns"]) {
        NSString *directory = [bundle stringByAppendingPathComponent:subdirectory];
        [paths addObject:[directory stringByAppendingPathComponent:DKDYinsFilename]];
    }
    return paths.array;
}

static NSString *DKDYinsVerifyFile(NSString *path) {
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL];
    if (![attributes[NSFileType] isEqualToString:NSFileTypeRegular]) return @"file_not_regular";
    unsigned long long size = [attributes[NSFileSize] unsignedLongLongValue];
    if (size <= DKDYinsSignatureOffset || size > DKDYinsMaxSize) return @"size_mismatch";
    NSData *data = [NSData dataWithContentsOfFile:path options:0 error:NULL];
    if (!data || data.length != size) return @"file_read_failed";
    return DKCompanionMatchesSignedPayload(data, DKDYinsSignatureOffset, DKDYinsMaxSize, DKDYinsPayloadSHA256)
        ? nil : @"payload_sha256_mismatch";
}

static Method DKDYinsMethod(DKDYinsHook *hook, Class *owner) {
    Class cls = NSClassFromString(hook->className);
    SEL selector = NSSelectorFromString(hook->selectorName);
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    *owner = cls;
    if (!method) return NULL;
    for (Class superclass = class_getSuperclass(cls); superclass; superclass = class_getSuperclass(superclass)) {
        if (class_getInstanceMethod(superclass, selector) != method) break;
        *owner = superclass;
    }
    return method;
}

static BOOL DKDYinsMethodMatches(Method method, char expected) {
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    char returnType[8] = {0}, receiver[8] = {0}, command[8] = {0};
    method_getReturnType(method, returnType, sizeof(returnType));
    method_getArgumentType(method, 0, receiver, sizeof(receiver));
    method_getArgumentType(method, 1, command, sizeof(command));
    return returnType[0] == expected && returnType[1] != '?' && receiver[0] == '@' && command[0] == ':';
}

static BOOL DKDYinsPreflight(void) {
    BOOL allowed = YES;
    for (NSUInteger index = 0; index < sizeof(DKDYinsHooks) / sizeof(DKDYinsHooks[0]); index++) {
        DKDYinsHook *hook = &DKDYinsHooks[index];
        Class owner = Nil;
        Method method = DKDYinsMethod(hook, &owner);
        IMP current = method ? method_getImplementation(method) : NULL;
        NSString *implementation = DKDYinsImplementationPath(current);
        NSString *classImage = owner ? DKDYinsResolvePath(class_getImageName(owner)) : nil;
        BOOL enabled = !hook->enableKey || [NSUserDefaults.standardUserDefaults boolForKey:hook->enableKey];
        NSString *reason = nil;
        if (enabled && method && (!implementation.length || ![implementation isEqualToString:classImage])) {
            reason = @"existing_imp_owner_conflict";
        } else if (enabled && !method) {
            reason = owner ? @"selector_missing" : @"class_missing";
        } else if (enabled && !DKDYinsMethodMatches(method, hook->returnType)) {
            reason = @"abi_mismatch";
        }
        DKHookCoverageSetConfigured(&hook->coverage, enabled);
        hook->original = current;
        hook->enabledAtLaunch = enabled;
        hook->preflightError = reason;
        if (reason) allowed = NO;
    }
    return allowed;
}

static void DKDYinsObserveHooks(NSString *unloadedReason) {
    NSUInteger installed = 0;
    for (NSUInteger index = 0; index < sizeof(DKDYinsHooks) / sizeof(DKDYinsHooks[0]); index++) {
        DKDYinsHook *hook = &DKDYinsHooks[index];
        Class owner = Nil;
        Method method = DKDYinsMethod(hook, &owner);
        IMP current = method ? method_getImplementation(method) : NULL;
        BOOL mounted = !unloadedReason && current && current != hook->original &&
            [DKDYinsImplementationPath(current) isEqualToString:DKDYinsLoadedPath];
        NSString *reason = nil;
        if (!mounted) {
            if (unloadedReason) reason = hook->preflightError ?: unloadedReason;
            else if (current != hook->original) reason = @"subsequent_imp_conflict";
            else reason = hook->enabledAtLaunch ? @"hook_not_observed" : @"disabled_at_launch";
        }
        if (mounted) installed++;
        DKHookCoverageSetStatus(DKDYinsModule, hook->className, hook->selectorName, &hook->coverage, mounted,
            method ? method_getTypeEncoding(method) : NULL, hook->original, reason);
    }
    DKDYinsObservedHooks = installed;
}

static void DKDYinsReport(NSString *reason, NSString *detail) {
    if ([DKDYinsReason isEqualToString:reason]) return;
    DKDYinsReason = [reason copy];
    NSLog(@"[DYKiller] DYins %@", reason);
    DKRuntimeLogEvent(DKDYinsModule, @"startup_state", @{
        @"reason": reason, @"loaded": @(DKDYinsHandle != NULL), @"observed_hooks": @(DKDYinsObservedHooks),
        @"detail": detail ?: @"", @"hit_counts_available": @NO,
    });
}

static void DKDYinsInstall(void) {
    if (!DKRuntimeLoadGuardShouldInitialize() || !DKLicenseFeaturesEnabledAtLaunch()) return;
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.ss.iphone.ugc.Aweme"]) {
        DKDYinsReport(@"bundle_outside_source_filter", nil);
        return;
    }
    if (@available(iOS 15.0, *)) {} else {
        DKDYinsReport(@"source_requires_ios_15", nil);
        return;
    }
    NSUInteger images = DKDYinsImageCount();
    if (DKDYinsHandle) {
        DKDYinsObserveHooks(nil);
        DKDYinsReport(images == 1 ? @"loaded" : @"unexpected_image_count", nil);
        return;
    }
    if (images || NSClassFromString(@"DKProgressTimeView")) {
        DKDYinsReport(@"preexisting_image_or_class", nil);
        return;
    }
    if (DKDYinsLookupAttempted) return;

    NSMutableArray<NSString *> *existing = [NSMutableArray array];
    for (NSString *candidate in DKDYinsCandidates()) {
        if ([NSFileManager.defaultManager fileExistsAtPath:candidate]) [existing addObject:candidate];
    }
    NSString *reason = nil;
    if (existing.count != 1) reason = existing.count ? @"multiple_payload_paths" : @"file_not_found";
    if (!reason) reason = DKDYinsVerifyFile(existing.firstObject);
    DKHookCoverageSetStatus(DKDYinsModule, @"Mach-O", @"file", &DKDYinsFileCoverage, reason == nil, NULL, NULL, reason);
    if (reason) {
        DKDYinsReport(reason, nil);
        return;
    }
    if (!DKDYinsPreflight()) {
        DKDYinsObserveHooks(@"hooks_preflight_failed");
        DKDYinsReport(@"hooks_preflight_failed", nil);
        return;
    }
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    DKDYinsLookupAttempted = YES;
    NSString *path = existing.firstObject.stringByResolvingSymlinksInPath;
    dlerror();
    DKDYinsHandle = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
    const char *error = DKDYinsHandle ? NULL : dlerror();
    DKHookCoverageSetStatus(DKDYinsModule, @"dyld", @"dlopen", &DKDYinsLoadCoverage,
        DKDYinsHandle != NULL, NULL, NULL, DKDYinsHandle ? nil : @"dlopen_failed");
    if (!DKDYinsHandle) {
        NSString *detail = error ? [NSString stringWithUTF8String:error] : nil;
        detail = [[detail componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet] componentsJoinedByString:@" "];
        DKDYinsObserveHooks(@"dlopen_failed");
        DKDYinsReport(@"dlopen_failed", detail);
        return;
    }
    DKDYinsLoadedPath = path;
    DKDYinsObserveHooks(nil);
    DKDYinsReport(DKDYinsImageCount() == 1 ? @"loaded" : @"unexpected_image_count", nil);
    DKHookCoverageLogSummary(DKDYinsModule);
}

NSString *DKDYinsStatus(void) {
    if (!DKLicenseFeaturesEnabledAtLaunch()) {
        if (DKDYinsHandle) return @"当前授权无效。已加载的 DYins 需完全退出抖音后卸载。";
        return @"启动或当前授权未生效，未加载 DYins。";
    }
    if (DKDYinsHandle) return [NSString stringWithFormat:@"%@ · 已观察 %lu/4 个 Hook，调用次数及页面效果待真机验证。",
        DKDYinsReason ?: @"loaded", (unsigned long)DKDYinsObservedHooks];
    return DKDYinsReason ? [NSString stringWithFormat:@"跳过 DYins（%@）", DKDYinsReason] : @"等待检查 DYins。";
}

__attribute__((constructor)) static void DKDYinsStart(void) {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        // The verified DySkin sample queues original adapter startup after 350 ms.
        DKDySkinInstall();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_MSEC * 750), dispatch_get_main_queue(), ^{
            DKDYinsScheduled = YES;
            DKDYinsInstall();
        });
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *notification) {
                if (DKDYinsScheduled) DKDYinsInstall();
            }];
    });
}

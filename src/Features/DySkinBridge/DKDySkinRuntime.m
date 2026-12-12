#import "DKDySkinRuntime.h"
#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKRuntimeLog.h"
#import "DKHookCoverage.h"
#import "DKCompanionIntegrity.h"
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <string.h>
#include <math.h>

static NSString *const DKDySkinFilename = @"DySkin_v1.8.1.dylib";
static NSString *const DKDySkinSuspensionKey = @"com.dy778.nativePages.licenseSuspension";
static NSString *const DKDySkinConfigurationNotification = @"DYMGConfigDidChangeNotification";
static NSString *const DKDySkinConfigClass = @"_C7d3b1001";
static NSString *const DKDySkinModule = @"DySkin";
static NSString *const DKDySkinExpectedSHA256 = @"1e52ef773566cb0697df5b2953a884fc20dc7df6967c1a74ad2993498a75500d";
static NSString *const DKDySkinPayloadSHA256 = @"2dc80be92f245366294e0f39d9fe3216fe7c4a31d42d1501fb14e6a3b3380dde";
static const NSUInteger DKDySkinExpectedSize = 2709104;
static const NSUInteger DKDySkinSignatureOffset = 2687936;
static const NSUInteger DKDySkinMaximumSize = 8 * 1024 * 1024;
static void *DKDySkinLibrary;
static id DKDySkinConfiguration;
static NSString *DKDySkinLoadStatus;
static NSString *DKDySkinLoadedPath;
static NSString *DKDySkinConfigError;
static BOOL DKDySkinLoading, DKDySkinNotifying, DKDySkinApplyingLicense, DKDySkinDiagnosticsQueued;
static BOOL DKDySkinInitialized, DKDySkinConfigReady;
static DKHookCoverageCounter DKDySkinFileCounter, DKDySkinLoadCounter, DKDySkinInitializerCounter;
static DKHookCoverageCounter DKDySkinConfigCounter, DKDySkinProfileCounter, DKDySkinUserDetailCounter;
static DKHookCoverageCounter DKDySkinRefreshCounter;

static BOOL DKDySkinMethod(Class cls, SEL selector, const char *result, const char *arguments) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != strlen(arguments) + 2 || strcmp(signature.methodReturnType, result)) return NO;
    for (NSUInteger index = 0; arguments[index]; index++)
        if ([signature getArgumentTypeAtIndex:index + 2][0] != arguments[index]) return NO;
    return YES;
}
static id DKDySkinObject(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (!object || !DKDySkinMethod(object_getClass(object), selector, "@", "")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, selector); }
    @catch (__unused NSException *exception) { return nil; }
}
static id DKDySkinShared(NSString *name) {
    Class cls = NSClassFromString(name);
    id result = DKDySkinObject(cls, @"shared");
    return cls && [result isKindOfClass:cls] ? result : nil;
}
static BOOL DKDySkinReadBool(id object, NSString *name, BOOL *value) {
    SEL selector = NSSelectorFromString(name);
    Class cls = object_getClass(object);
    if (DKDySkinMethod(cls, selector, "B", "")) {
        *value = ((BOOL (*)(id, SEL))objc_msgSend)(object, selector); return YES;
    }
    if (DKDySkinMethod(cls, selector, "c", "")) {
        *value = ((signed char (*)(id, SEL))objc_msgSend)(object, selector) != 0; return YES;
    }
    return NO;
}
static BOOL DKDySkinWriteBool(id object, NSString *name, BOOL value) {
    SEL selector = NSSelectorFromString(name);
    Class cls = object_getClass(object);
    if (DKDySkinMethod(cls, selector, "v", "B")) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(object, selector, value); return YES;
    }
    if (DKDySkinMethod(cls, selector, "v", "c")) {
        ((void (*)(id, SEL, signed char))objc_msgSend)(object, selector, value); return YES;
    }
    return NO;
}
static NSDictionary<NSString *, NSString *> *DKDySkinSwitches(void) {
    return @{@"enabled": @"enabled", @"chatGlass": @"chatGlassEnabled", @"chatMessages": @"chatMessageStyleEnabled",
        @"banner": @"inAppBannerGlassEnabled", @"homeRailAutoCollapse": @"homeRailAutoCollapse",
        @"homeRailGlass": @"homeRailGlassEnabled", @"homeGlass": @"homeGlassEnabled",
        @"homeDock": @"homeDockEnabled", @"floatingTabBar": @"floatingTabBarEnabled"};
}
static NSString *DKDySkinSetter(NSString *getter) {
    return [NSString stringWithFormat:@"set%@%@:", [getter substringToIndex:1].uppercaseString, [getter substringFromIndex:1]];
}
static void DKDySkinDisablePages(void) {
    for (NSString *getter in DKDySkinSwitches().allValues) {
        @try { DKDySkinWriteBool(DKDySkinConfiguration, DKDySkinSetter(getter), NO); }
        @catch (__unused NSException *exception) {}
    }
}
static BOOL DKDySkinNotify(void) {
    if (DKDySkinNotifying) return YES;
    DKDySkinNotifying = YES;
    @try {
        [NSNotificationCenter.defaultCenter postNotificationName:DKDySkinConfigurationNotification object:nil];
        if (DKDySkinConfiguration) DKHookCoverageHit(&DKDySkinRefreshCounter);
        return YES;
    } @catch (__unused NSException *exception) {
        DKHookCoverageSetLastError(&DKDySkinRefreshCounter, @"notification_exception");
        DKRuntimeLogEvent(DKDySkinModule, @"refresh_failed", @{@"reason":@"notification_exception"});
        return NO;
    }
    @finally { DKDySkinNotifying = NO; }
}

static NSArray<NSString *> *DKDySkinCandidates(void) {
    NSMutableOrderedSet<NSString *> *paths = [NSMutableOrderedSet orderedSet];
    Dl_info image = {0};
    if (dladdr((const void *)&DKDySkinInstall, &image) && image.dli_fname) {
        NSString *path = [NSString stringWithUTF8String:image.dli_fname];
        if (path.isAbsolutePath) {
            NSString *directory = path.stringByDeletingLastPathComponent;
            [paths addObject:[[directory stringByAppendingPathComponent:@"Douyin-Assistant"] stringByAppendingPathComponent:DKDySkinFilename]];
            [paths addObject:[directory stringByAppendingPathComponent:DKDySkinFilename]];
        }
    }
    NSString *bundle = NSBundle.mainBundle.bundlePath;
    if (bundle.isAbsolutePath) for (NSString *directory in @[@"Frameworks", @"PlugIns"])
        [paths addObject:[[bundle stringByAppendingPathComponent:directory] stringByAppendingPathComponent:DKDySkinFilename]];
    return paths.array;
}
static BOOL DKDySkinIsAppCompanion(NSString *path) {
    NSString *parent = path.stringByResolvingSymlinksInPath.stringByDeletingLastPathComponent;
    NSString *bundle = NSBundle.mainBundle.bundlePath.stringByResolvingSymlinksInPath;
    return [parent isEqualToString:[bundle stringByAppendingPathComponent:@"Frameworks"]] ||
        [parent isEqualToString:[bundle stringByAppendingPathComponent:@"PlugIns"]];
}
static NSString *DKDySkinVerifyFile(NSString *path, NSDictionary **fields) {
    NSString *resolved = path.stringByResolvingSymlinksInPath;
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:resolved error:NULL];
    if (!attributes) return @"file_not_found";
    if (![attributes[NSFileType] isEqualToString:NSFileTypeRegular]) return @"file_not_regular";
    unsigned long long size = [attributes[NSFileSize] unsignedLongLongValue];
    *fields = @{@"path":resolved, @"size":@(size), @"expected_size":@(DKDySkinExpectedSize)};
    BOOL appCompanion = DKDySkinIsAppCompanion(path);
    if (!size || size > DKDySkinMaximumSize || (!appCompanion && size != DKDySkinExpectedSize)) return @"size_mismatch";
    NSData *data = [NSData dataWithContentsOfFile:resolved options:NSDataReadingMappedIfSafe error:NULL];
    if (!data || data.length != size) return @"file_read_failed";
    NSString *sha256 = DKCompanionSHA256(data);
    BOOL exact = size == DKDySkinExpectedSize && [sha256 isEqualToString:DKDySkinExpectedSHA256];
    BOOL samePayload = !exact && appCompanion && DKCompanionMatchesSignedPayload(data, DKDySkinSignatureOffset, DKDySkinMaximumSize, DKDySkinPayloadSHA256);
    *fields = @{@"path":resolved, @"size":@(size), @"sha256":sha256, @"manifest_exact":@(exact),
        @"resigned_payload":@(samePayload)};
    return exact || samePayload ? nil : @"sha256_mismatch";
}
static BOOL DKDySkinChatGlassEnabled(void) {
    if (!DKDySkinConfiguration || !DKLicenseIsAuthorized()) return NO;
    BOOL enabled = NO;
    @try { return DKDySkinReadBool(DKDySkinConfiguration, @"chatGlassEnabled", &enabled) && enabled; }
    @catch (__unused NSException *exception) { return NO; }
}
static BOOL DKDySkinChatMessageStyleEnabled(void) {
    if (!DKDySkinConfiguration || !DKLicenseIsAuthorized()) return NO;
    BOOL enabled = NO, messages = NO;
    @try {
        return DKDySkinReadBool(DKDySkinConfiguration, @"enabled", &enabled) && enabled &&
            DKDySkinReadBool(DKDySkinConfiguration, @"chatMessageStyleEnabled", &messages) && messages;
    } @catch (__unused NSException *exception) { return NO; }
}
static BOOL DKDySkinNativeProfile(__unused id object, __unused SEL selector) {
    DKHookCoverageHit(&DKDySkinProfileCounter);
    return NO;
}
static NSInteger DKDySkinNativeUserDetail(__unused id object, __unused SEL selector) {
    DKHookCoverageHit(&DKDySkinUserDetailCounter);
    return 0;
}
static BOOL DKDySkinInstallNativeProfileGate(Class cls) {
    const struct {
        const char *selector;
        const char *result;
        IMP replacement;
        DKHookCoverageCounter *counter;
    } hooks[] = {
        {"profileGlassEnabled", @encode(BOOL), (IMP)DKDySkinNativeProfile, &DKDySkinProfileCounter},
        {"userDetailStyle", @encode(NSInteger), (IMP)DKDySkinNativeUserDetail, &DKDySkinUserDetailCounter},
    };
    Method methods[sizeof(hooks) / sizeof(hooks[0])] = {0};
    BOOL usable = YES;
    for (NSUInteger index = 0; index < sizeof(hooks) / sizeof(hooks[0]); index++) {
        SEL selector = sel_registerName(hooks[index].selector);
        Method method = class_getInstanceMethod(cls, selector);
        Method inherited = class_getInstanceMethod(class_getSuperclass(cls), selector);
        BOOL valid = method && method != inherited && DKDySkinMethod(cls, selector, hooks[index].result, "");
        if (valid) {
            methods[index] = method;
        } else {
            DKHookCoverageSetStatus(DKDySkinModule, DKDySkinConfigClass, NSStringFromSelector(selector),
                hooks[index].counter, NO, method ? method_getTypeEncoding(method) : NULL,
                method ? method_getImplementation(method) : NULL, method ? @"unexpected_abi_or_owner" : @"selector_missing");
            usable = NO;
        }
    }
    if (!usable) return NO;
    for (NSUInteger index = 0; index < sizeof(hooks) / sizeof(hooks[0]); index++) {
        Method method = methods[index];
        if (method_getImplementation(method) == hooks[index].replacement) continue;
        IMP original = method_setImplementation(method, hooks[index].replacement);
        DKHookCoverageSetStatus(DKDySkinModule, DKDySkinConfigClass, NSStringFromSelector(method_getName(method)),
            hooks[index].counter, YES, method_getTypeEncoding(method), original, nil);
    }
    return YES;
}
static BOOL DKDySkinConfigurationInterfaces(Class cls) {
    for (NSString *getter in DKDySkinSwitches().allValues) {
        SEL selector = NSSelectorFromString(getter);
        if (DKDySkinMethod(cls, selector, "B", "") || DKDySkinMethod(cls, selector, "c", "")) continue;
        DKDySkinConfigError = [@"getter_unavailable_" stringByAppendingString:getter.lowercaseString];
        return NO;
    }
    for (NSString *getter in DKDySkinSwitches().allValues) {
        NSString *setter = DKDySkinSetter(getter);
        SEL selector = NSSelectorFromString(setter);
        if (DKDySkinMethod(cls, selector, "v", "B") || DKDySkinMethod(cls, selector, "v", "c")) continue;
        DKDySkinConfigError = [@"setter_unavailable_" stringByAppendingString:
            [setter.lowercaseString stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@":"]]];
        return NO;
    }
    return YES;
}
static BOOL DKDySkinPrepareConfiguration(void) {
    Class cls = NSClassFromString(DKDySkinConfigClass);
    SEL shared = NSSelectorFromString(@"shared");
    Method method = class_getClassMethod(cls, shared);
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    IMP implementation = method ? method_getImplementation(method) : NULL;
    DKDySkinInitialized = NO;
    DKDySkinConfigReady = NO;
    DKDySkinConfigError = nil;
    @try {
        // +shared is the original dispatch_once path into the config initializer.
        DKDySkinConfiguration = DKDySkinShared(DKDySkinConfigClass);
        DKDySkinInitialized = DKDySkinConfiguration != nil;
        NSString *reason = DKDySkinInitialized ? nil : method ? @"initializer_unconfirmed" : @"class_or_selector_missing";
        DKHookCoverageSetStatus(DKDySkinModule, DKDySkinConfigClass, @"+shared", &DKDySkinInitializerCounter,
            DKDySkinInitialized, encoding, implementation, reason);
        if (DKDySkinInitialized) {
            DKHookCoverageHit(&DKDySkinInitializerCounter);
            if (!DKDySkinInstallNativeProfileGate(cls)) {
                DKDySkinConfigError = @"native_profile_gate_unavailable";
            } else if (DKDySkinConfigurationInterfaces(cls)) {
                DKDySkinConfigReady = YES;
                DKHookCoverageSetStatus(DKDySkinModule, DKDySkinConfigClass, @"configuration", &DKDySkinConfigCounter,
                    YES, NULL, NULL, nil);
                DKHookCoverageHit(&DKDySkinConfigCounter);
                return YES;
            }
        } else {
            DKDySkinConfigError = @"initializer_unavailable";
        }
    } @catch (__unused NSException *exception) {
        DKDySkinConfigError = @"configuration_exception";
    }
    DKHookCoverageSetStatus(DKDySkinModule, DKDySkinConfigClass, @"configuration", &DKDySkinConfigCounter,
        NO, NULL, NULL, DKDySkinConfigError);
    DKDySkinDisablePages();
    DKDySkinConfiguration = nil;
    return NO;
}
static UIView *DKDySkinView(id object, NSString *name) {
    id view = DKDySkinObject(object, name);
    return [view isKindOfClass:UIView.class] ? view : nil;
}
static NSNumber *DKDySkinDimension(CGFloat value) { return isfinite(value) ? @(round(value)) : @0; }
static void DKDySkinLogPages(void) {
    if (!DKDySkinConfiguration || DKDySkinDiagnosticsQueued) return;
    DKDySkinDiagnosticsQueued = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        DKDySkinDiagnosticsQueued = NO;
        @try {
            BOOL enabled = NO;
            DKDySkinReadBool(DKDySkinConfiguration, @"enabled", &enabled);
            id message = DKDySkinShared(@"_Cf41b67d8");
            UIView *overlay = DKDySkinView(message, @"overlayView");
            UIView *background = DKDySkinView(overlay, @"backgroundView");
            BOOL hasPhoto = NO;
            DKDySkinReadBool(background, @"hasActiveBackdropImage", &hasPhoto);
            DKRuntimeLogEvent(@"native_pages", @"page_status", @{
                @"enabled":@(enabled), @"message_mounted":@(overlay.superview != nil),
                @"chat_glass_enabled":@(DKDySkinChatGlassEnabled()),
                @"chat_message_style_enabled":@(DKDySkinChatMessageStyleEnabled()),
                @"message_visible":@(overlay.window && !overlay.hidden && overlay.alpha > .01),
                @"message_width":DKDySkinDimension(overlay.bounds.size.width),
                @"message_height":DKDySkinDimension(overlay.bounds.size.height),
                @"message_background_image":@(hasPhoto)});
        } @catch (__unused NSException *exception) {
            DKRuntimeLogEvent(@"native_pages", @"page_status_unavailable", @{});
        }
    });
}
static void DKDySkinSuspendForLicense(void) {
    if (!DKDySkinConfiguration || DKDySkinApplyingLicense) return;
    DKDySkinApplyingLicense = YES;
    @try {
        NSUserDefaults *preferences = NSUserDefaults.standardUserDefaults;
        id previous = [preferences objectForKey:DKDySkinSuspensionKey];
        NSMutableDictionary *saved = [previous isKindOfClass:NSDictionary.class] ?
            [previous mutableCopy] : [NSMutableDictionary dictionary];
        NSDictionary *switches = DKDySkinSwitches();
        BOOL changed = NO;
        for (NSString *key in switches) {
            BOOL value = NO;
            if (!DKDySkinReadBool(DKDySkinConfiguration, switches[key], &value)) continue;
            if (![saved[key] isKindOfClass:NSNumber.class]) saved[key] = @(value);
            changed |= value;
        }
        [preferences setObject:saved forKey:DKDySkinSuspensionKey];
        DKDySkinDisablePages();
        if (changed) DKDySkinNotify();
    } @finally { DKDySkinApplyingLicense = NO; }
}
static void DKDySkinResumeAfterLicense(void) {
    NSUserDefaults *preferences = NSUserDefaults.standardUserDefaults;
    id saved = [preferences objectForKey:DKDySkinSuspensionKey];
    if (![saved isKindOfClass:NSDictionary.class] || ![saved[@"enabled"] isKindOfClass:NSNumber.class]) return;
    NSDictionary *switches = DKDySkinSwitches();
    BOOL restored = YES;
    for (NSString *key in switches) {
        if (![saved[key] isKindOfClass:NSNumber.class]) continue;
        @try { if (!DKDySkinWriteBool(DKDySkinConfiguration, DKDySkinSetter(switches[key]), [saved[key] boolValue])) restored = NO; }
        @catch (__unused NSException *exception) { restored = NO; }
    }
    if (restored) {
        // Retain any unknown legacy preferences without applying them.
        NSMutableDictionary *remaining = [saved mutableCopy];
        [remaining removeObjectsForKeys:switches.allKeys];
        if (remaining.count) [preferences setObject:remaining forKey:DKDySkinSuspensionKey];
        else [preferences removeObjectForKey:DKDySkinSuspensionKey];
    }
}
static void DKDySkinLogStatus(NSString *event, NSString *reason, NSDictionary *details) {
    NSMutableDictionary *fields = [details mutableCopy] ?: [NSMutableDictionary dictionary];
    fields[@"loaded"] = @(DKDySkinLibrary != NULL);
    fields[@"initialized"] = @(DKDySkinInitialized);
    fields[@"config"] = @(DKDySkinConfigReady);
    if (reason) fields[@"reason"] = reason;
    DKRuntimeLogEvent(DKDySkinModule, event, fields);
}
static void DKDySkinReportFailure(NSString *status, NSString *reason, NSDictionary *details) {
    NSString *message = [NSString stringWithFormat:@"%@（%@）", status, reason];
    if (![message isEqualToString:DKDySkinLoadStatus]) NSLog(@"[DYKiller] DySkin load failed: %@", reason);
    DKDySkinLoadStatus = message;
    DKDySkinLogStatus(@"load_failed", reason, details);
}
static BOOL DKDySkinLoadLibrary(void) {
    if (DKDySkinLibrary) return YES;
    Class config = NSClassFromString(DKDySkinConfigClass);
    const char *configImage = config ? class_getImageName(config) : NULL;
    NSString *classPath = configImage ? [NSString stringWithUTF8String:configImage] : nil;
    NSMutableOrderedSet<NSString *> *images = [NSMutableOrderedSet orderedSet];
    NSUInteger namedImageCount = 0;
    for (uint32_t index = 0; index < _dyld_image_count(); index++) {
        const char *name = _dyld_get_image_name(index);
        NSString *path = name ? [NSString stringWithUTF8String:name] : nil;
        NSString *filename = path.lastPathComponent.lowercaseString;
        if ([filename hasPrefix:@"dyskin"] && [filename hasSuffix:@".dylib"]) {
            namedImageCount++;
            [images addObject:path.stringByResolvingSymlinksInPath];
        }
    }
    if (classPath.isAbsolutePath) [images addObject:classPath.stringByResolvingSymlinksInPath];
    NSUInteger imageCount = MAX(images.count, namedImageCount);
    if (imageCount > 1 || (imageCount && !classPath.isAbsolutePath)) {
        NSString *reason = imageCount > 1 ? @"multiple_dyskin_images" : @"preloaded_image_missing_config";
        DKHookCoverageSetStatus(DKDySkinModule, @"Mach-O", @"file", &DKDySkinFileCounter, NO, NULL, NULL, reason);
        DKHookCoverageSetStatus(DKDySkinModule, @"dyld", @"dlopen", &DKDySkinLoadCounter, NO, NULL, NULL, reason);
        DKDySkinReportFailure(@"已加载的装扮组件与配套文件冲突，请检查注入配置", reason,
            @{@"loaded_images":@(imageCount)});
        return NO;
    }
    NSArray<NSString *> *paths = images.count ? images.array : DKDySkinCandidates();
    NSMutableOrderedSet<NSString *> *present = [NSMutableOrderedSet orderedSet];
    for (NSString *path in paths) {
        if ([NSFileManager.defaultManager fileExistsAtPath:path]) [present addObject:path.stringByResolvingSymlinksInPath];
    }
    if (present.count > 1) {
        NSString *reason = @"multiple_payload_paths";
        DKHookCoverageSetStatus(DKDySkinModule, @"Mach-O", @"file", &DKDySkinFileCounter, NO, NULL, NULL, reason);
        DKHookCoverageSetStatus(DKDySkinModule, @"dyld", @"dlopen", &DKDySkinLoadCounter, NO, NULL, NULL, reason);
        DKDySkinReportFailure(@"检测到多份装扮配套文件，请保留一份", reason, @{@"payload_paths": @(present.count)});
        return NO;
    }
    NSString *lastReason = @"file_not_found";
    NSDictionary *lastDetails = nil;
    BOOL verifiedFile = NO, dlopenFailed = NO;
    for (NSString *path in paths) {
        NSDictionary *details = nil;
        NSString *failure = DKDySkinVerifyFile(path, &details);
        if (failure) {
            if (![failure isEqualToString:@"file_not_found"] && !dlopenFailed) {
                lastReason = failure;
                lastDetails = details ?: @{@"path":path};
            }
            continue;
        }
        verifiedFile = YES;
        DKHookCoverageSetStatus(DKDySkinModule, @"Mach-O", @"file", &DKDySkinFileCounter, YES, NULL, NULL, nil);
        DKHookCoverageHit(&DKDySkinFileCounter);
        DKDySkinLogStatus(@"file_verified", nil, details);
        NSString *resolved = details[@"path"];
        dlerror();
        DKDySkinLibrary = dlopen(resolved.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL);
        if (DKDySkinLibrary) {
            DKDySkinLoadedPath = resolved;
            DKHookCoverageSetStatus(DKDySkinModule, @"dyld", @"dlopen", &DKDySkinLoadCounter, YES, NULL, NULL, nil);
            DKHookCoverageHit(&DKDySkinLoadCounter);
            DKDySkinLogStatus(@"loaded", nil, details);
            return YES;
        }
        const char *error = dlerror();
        NSString *description = error ? [NSString stringWithUTF8String:error] : nil;
        description = [[description componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet]
            componentsJoinedByString:@" "];
        dlopenFailed = YES;
        lastReason = @"dlopen_failed";
        lastDetails = @{@"path":resolved, @"dlerror":description ?: @"unavailable"};
    }
    if (!verifiedFile) DKHookCoverageSetStatus(DKDySkinModule, @"Mach-O", @"file", &DKDySkinFileCounter,
        NO, NULL, NULL, lastReason);
    DKHookCoverageSetStatus(DKDySkinModule, @"dyld", @"dlopen", &DKDySkinLoadCounter,
        NO, NULL, NULL, dlopenFailed ? lastReason : @"file_unavailable");
    DKDySkinReportFailure(@"装扮组件无法加载，请检查配套文件和签名", lastReason, lastDetails);
    return NO;
}
static void DKDySkinRefreshAfterInitialization(void) {
    if (!DKDySkinNotify()) {
        DKDySkinConfigReady = NO;
        DKHookCoverageSetStatus(DKDySkinModule, DKDySkinConfigClass, @"configuration", &DKDySkinConfigCounter,
            NO, NULL, NULL, @"configuration_refresh_failed");
        DKDySkinReportFailure(@"装扮组件配置刷新失败", @"configuration_refresh_failed", nil);
        return;
    }
    DKDySkinConfigReady = YES;
    DKHookCoverageSetStatus(DKDySkinModule, DKDySkinConfigClass, @"configuration", &DKDySkinConfigCounter,
        YES, NULL, NULL, nil);
    DKHookCoverageSetLastError(&DKDySkinRefreshCounter, nil);
    // +shared verifies configuration initialization. The original Mach-O
    // constructor queues its adapter bootstrap and page activity is reported separately.
        DKDySkinLoadStatus = @"装扮组件已加载并初始化，请在原版设置中启用并验证页面效果";
    NSLog(@"[DYKiller] DySkin ready: loaded=1 initialized=1 config=1");
    DKDySkinLogStatus(@"ready", nil, @{
        @"message_class":@(NSClassFromString(@"_Cf41b67d8") != Nil),
        @"chat_class":@(NSClassFromString(@"_Cb61765d5") != Nil),
        @"settings_class":@(NSClassFromString(@"_C3c926b54") != Nil)});
    DKDySkinLogPages();
}
void DKDySkinInstall(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKDySkinInstall(); }); return; }
    BOOL primaryImage = DKRuntimeLoadGuardShouldInitialize();
    if (!primaryImage) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) {
        if (!DKLicenseIsAuthorized()) DKDySkinSuspendForLicense();
        return;
    }
    if (DKDySkinLoading) return;
    if (DKDySkinConfiguration && DKDySkinConfigReady) {
        DKDySkinResumeAfterLicense();
        return;
    }
    DKDySkinLoading = YES;
    @try {
        if (DKDySkinConfiguration) {
            DKDySkinResumeAfterLicense();
            DKDySkinRefreshAfterInitialization();
            return;
        }
        if (!DKDySkinLoadLibrary()) {
            DKHookCoverageSetStatus(DKDySkinModule, DKDySkinConfigClass, @"+shared", &DKDySkinInitializerCounter,
                NO, NULL, NULL, @"image_unavailable");
            DKHookCoverageSetStatus(DKDySkinModule, DKDySkinConfigClass, @"configuration", &DKDySkinConfigCounter,
                NO, NULL, NULL, @"image_unavailable");
            return;
        }
        Class config = NSClassFromString(DKDySkinConfigClass);
        const char *image = config ? class_getImageName(config) : NULL;
        NSString *owner = image ? [NSString stringWithUTF8String:image] : nil;
        if (![owner.stringByResolvingSymlinksInPath isEqualToString:DKDySkinLoadedPath]) {
            NSString *reason = owner ? @"unexpected_config_class_owner" : @"config_class_missing";
            DKHookCoverageSetStatus(DKDySkinModule, DKDySkinConfigClass, @"+shared", &DKDySkinInitializerCounter,
                NO, NULL, NULL, reason);
            DKHookCoverageSetStatus(DKDySkinModule, DKDySkinConfigClass, @"configuration", &DKDySkinConfigCounter,
                NO, NULL, NULL, @"initializer_unavailable");
            DKDySkinReportFailure(@"装扮组件无法初始化", reason, nil);
            return;
        }
        if (!DKDySkinPrepareConfiguration()) {
            DKDySkinReportFailure(@"装扮组件接口不匹配",
                DKDySkinInitialized ? DKDySkinConfigError ?: @"configuration_failed" : @"initializer_unconfirmed", nil);
            return;
        }
        DKDySkinResumeAfterLicense();
        DKHookCoverageSetStatus(DKDySkinModule, @"NSNotificationCenter", DKDySkinConfigurationNotification,
            &DKDySkinRefreshCounter, YES, NULL, NULL, nil);
        DKDySkinRefreshAfterInitialization();
    } @catch (__unused NSException *exception) {
        DKDySkinDisablePages();
        DKDySkinConfiguration = nil;
        DKDySkinConfigReady = NO;
        DKHookCoverageSetStatus(DKDySkinModule, DKDySkinConfigClass, @"configuration", &DKDySkinConfigCounter,
            NO, NULL, NULL, @"initialization_exception");
        DKDySkinReportFailure(@"装扮组件初始化未完成", @"initialization_exception", nil);
    } @finally {
        DKDySkinLoading = NO;
        DKHookCoverageLogSummary(DKDySkinModule);
    }
}
void DKDySkinRefresh(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKDySkinRefresh(); }); return; }
    DKDySkinInstall();
    if (DKDySkinConfigReady && DKLicenseFeaturesEnabledAtLaunch()) { DKDySkinNotify(); DKDySkinLogPages(); }
}
NSString *DKDySkinStatus(void) {
    if (!DKLicenseIsAuthorized()) return @"授权未生效，页面装扮未加载";
    if (!DKLicenseFeaturesEnabledAtLaunch()) return @"本次启动时授权未生效，请完全退出后重新打开抖音";
    @try {
        if (DKDySkinConfigReady) {
            BOOL active = NO;
            for (NSString *getter in DKDySkinSwitches().allValues) {
                BOOL enabled = NO;
                if (DKDySkinReadBool(DKDySkinConfiguration, getter, &enabled)) active |= enabled;
            }
            if (!active) return @"原版装扮开关均已关闭";
        }
    } @catch (__unused NSException *exception) {}
    return DKDySkinLoadStatus ?: @"等待加载页面装扮";
}

UIViewController *DKDySkinSettingsControllerForSection(DKDySkinSettingsPage section) {
    if (!NSThread.isMainThread) return nil;
    if (section < DKDySkinSettingsPageMessages || section > DKDySkinSettingsPageChat) return nil;
    DKDySkinInstall();
    if (!DKLicenseFeaturesEnabledAtLaunch() || !DKDySkinConfigReady) return nil;
    Class cls = NSClassFromString(@"_C3c926b54");
    SEL selectTab = NSSelectorFromString(@"setCurrentTab:");
    if (![cls isSubclassOfClass:UIViewController.class] || !DKDySkinMethod(cls, selectTab, "v", @encode(NSInteger))) {
        DKDySkinLogStatus(@"settings_unavailable", @"settings_class_or_tab_selector_unavailable", nil);
        return nil;
    }
    for (NSString *name in @[@"_m09264d97:", @"setPreviewChatWhenInMessageTab:", @"_mf171e0ce:"]) {
        SEL selector = NSSelectorFromString(name);
        if (DKDySkinMethod(cls, selector, "v", "B") || DKDySkinMethod(cls, selector, "v", "c")) continue;
        DKDySkinLogStatus(@"settings_unavailable", @"settings_selector_unavailable", @{@"selector":name});
        return nil;
    }
    @try {
        UIViewController *page = [[cls alloc] init];
        [page loadViewIfNeeded];
        // These are the original button handler's selection and render steps.
        // Original tab 1 combines messages and chat, with a separate chat preview.
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(page, selectTab, 1);
        DKDySkinWriteBool(page, @"setPreviewChatWhenInMessageTab:", section == DKDySkinSettingsPageChat);
        DKDySkinWriteBool(page, @"_m09264d97:", NO);
        DKDySkinWriteBool(page, @"_mf171e0ce:", NO);
        page.modalPresentationStyle = UIModalPresentationPageSheet;
        return page;
    } @catch (__unused NSException *exception) {
        DKDySkinLogStatus(@"settings_unavailable", @"settings_exception", nil);
        return nil;
    }
}
__attribute__((constructor)) static void DKDySkinRuntimeStart(void) {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        DKDySkinInstall();
        for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification, DKLicenseChangedNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(__unused NSNotification *note) { DKDySkinRefresh(); }];
        [NSNotificationCenter.defaultCenter addObserverForName:DKDySkinConfigurationNotification object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(__unused NSNotification *note) {
                if (DKDySkinNotifying) return;
                if (DKDySkinConfiguration) DKHookCoverageHit(&DKDySkinRefreshCounter);
                if (!DKLicenseIsAuthorized()) DKDySkinSuspendForLicense();
                DKDySkinLogPages();
            }];
    });
}

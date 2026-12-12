#import "DKDySkinRuntime.h"
#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKRuntimeLog.h"
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <string.h>
#include <math.h>

static NSString *const DKDySkinFilename = @"DySkin_v1.8.1.dylib";
static NSString *const DKDySkinMigrationKey = @"com.dy778.nativePages.1_8_1.initialized";
static NSString *const DKDySkinChatMigrationKey = @"com.dy778.nativePages.1_8_1.chatInitialized";
static NSString *const DKDySkinSuspensionKey = @"com.dy778.nativePages.licenseSuspension";
static NSString *const DKDySkinConfigurationNotification = @"DYMGConfigDidChangeNotification";
static void *DKDySkinLibrary;
static id DKDySkinConfiguration;
static NSString *DKDySkinLoadStatus;
static BOOL DKDySkinLoading, DKDySkinNotifying, DKDySkinApplyingLicense, DKDySkinDiagnosticsQueued;
static char DKDySkinSettingsTitleKey;
static void DKDySkinSettingsTitleHook(Class cls);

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
static void DKDySkinDisablePages(void) {
    // Each page has an independent gate. A broken setter must not prevent
    // cleanup of the other page after a partially completed initialization.
    for (NSString *selector in @[@"setEnabled:", @"setProfileGlassEnabled:",
            @"setChatGlassEnabled:", @"setChatMessageStyleEnabled:"]) {
        @try { DKDySkinWriteBool(DKDySkinConfiguration, selector, NO); }
        @catch (__unused NSException *exception) {}
    }
}
static void DKDySkinNotify(void) {
    if (DKDySkinNotifying) return;
    DKDySkinNotifying = YES;
    @try { [NSNotificationCenter.defaultCenter postNotificationName:DKDySkinConfigurationNotification object:nil]; }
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
static BOOL DKDySkinMigrate(void) {
    NSUserDefaults *preferences = NSUserDefaults.standardUserDefaults;
    NSInteger migration = [preferences integerForKey:DKDySkinMigrationKey];
    NSInteger chatMigration = [preferences integerForKey:DKDySkinChatMigrationKey];
    if (migration != 1) {
        // Home, dock and notification effects remain owned by existing modules.
        NSArray *disabled = @[@"setInAppBannerGlassEnabled:", @"setHomeRailAutoCollapse:",
            @"setHomeRailGlassEnabled:", @"setHomeGlassEnabled:", @"setHomeDockEnabled:", @"setFloatingTabBarEnabled:"];
        for (NSString *selector in disabled)
            if (!DKDySkinWriteBool(DKDySkinConfiguration, selector, NO)) return NO;
        SEL profileMode = NSSelectorFromString(@"setProfileMode:");
        if (!DKDySkinMethod(object_getClass(DKDySkinConfiguration), profileMode, "v", @encode(NSInteger))) return NO;
        // Mode 0 places the portrait above the centered name; preserve later choices.
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(DKDySkinConfiguration, profileMode, 0);
        BOOL enabled = migration != 2;
        if (!DKDySkinWriteBool(DKDySkinConfiguration, @"setProfileGlassEnabled:", enabled) ||
            !DKDySkinWriteBool(DKDySkinConfiguration, @"setEnabled:", enabled)) return NO;
    }
    if (chatMigration != 1) {
        // Earlier integration deliberately disabled these. Give existing installs
        // the missing chat surfaces once, without overwriting future choices.
        BOOL enabled = migration != 2 && chatMigration != 2;
        if (!DKDySkinWriteBool(DKDySkinConfiguration, @"setChatGlassEnabled:", enabled) ||
            !DKDySkinWriteBool(DKDySkinConfiguration, @"setChatMessageStyleEnabled:", enabled)) return NO;
    }
    // Commit migration markers only after every required setter succeeds.
    if (migration != 1) [preferences setInteger:1 forKey:DKDySkinMigrationKey];
    if (chatMigration != 1) [preferences setInteger:1 forKey:DKDySkinChatMigrationKey];
    return YES;
}
BOOL DKDySkinChatGlassEnabled(void) {
    if (!DKDySkinConfiguration || !DKLicenseIsAuthorized()) return NO;
    BOOL enabled = NO;
    @try { return DKDySkinReadBool(DKDySkinConfiguration, @"chatGlassEnabled", &enabled) && enabled; }
    @catch (__unused NSException *exception) { return NO; }
}
BOOL DKDySkinChatMessageStyleEnabled(void) {
    if (!DKDySkinConfiguration || !DKLicenseIsAuthorized()) return NO;
    BOOL enabled = NO, messages = NO;
    @try {
        return DKDySkinReadBool(DKDySkinConfiguration, @"enabled", &enabled) && enabled &&
            DKDySkinReadBool(DKDySkinConfiguration, @"chatMessageStyleEnabled", &messages) && messages;
    } @catch (__unused NSException *exception) { return NO; }
}
static BOOL DKDySkinPrepareConfiguration(void) {
    @try {
        DKDySkinConfiguration = DKDySkinShared(@"_C7d3b1001");
        if (DKDySkinConfiguration && DKDySkinMigrate()) return YES;
    } @catch (__unused NSException *exception) {}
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
            id message = DKDySkinShared(@"_Cf41b67d8"), profile = DKDySkinShared(@"_Cdc218910");
            UIView *overlay = DKDySkinView(message, @"overlayView");
            UIView *header = DKDySkinView(profile, @"editorialHeaderView");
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
                @"message_background_image":@(hasPhoto), @"profile_mounted":@(header.superview != nil),
                @"profile_visible":@(header.window && !header.hidden && header.alpha > .01),
                @"profile_width":DKDySkinDimension(header.bounds.size.width),
                @"profile_height":DKDySkinDimension(header.bounds.size.height)});
        } @catch (__unused NSException *exception) {
            DKRuntimeLogEvent(@"native_pages", @"page_status_unavailable", @{});
        }
    });
}
static void DKDySkinSuspendForLicense(void) {
    if (!DKDySkinConfiguration || DKDySkinApplyingLicense) return;
    DKDySkinApplyingLicense = YES;
    @try {
        BOOL enabled = NO, profile = NO, chatGlass = NO, chatMessages = NO;
        DKDySkinReadBool(DKDySkinConfiguration, @"enabled", &enabled);
        DKDySkinReadBool(DKDySkinConfiguration, @"profileGlassEnabled", &profile);
        DKDySkinReadBool(DKDySkinConfiguration, @"chatGlassEnabled", &chatGlass);
        DKDySkinReadBool(DKDySkinConfiguration, @"chatMessageStyleEnabled", &chatMessages);
        NSUserDefaults *preferences = NSUserDefaults.standardUserDefaults;
        id previous = [preferences objectForKey:DKDySkinSuspensionKey];
        NSMutableDictionary *saved = [previous isKindOfClass:NSDictionary.class] ?
            [previous mutableCopy] : [NSMutableDictionary dictionary];
        NSDictionary *current = @{@"enabled":@(enabled), @"profile":@(profile),
            @"chatGlass":@(chatGlass), @"chatMessages":@(chatMessages)};
        // Upgrade older two-field snapshots, preserving the first saved choices.
        for (NSString *key in current) if (![saved[key] isKindOfClass:NSNumber.class]) saved[key] = current[key];
        [preferences setObject:saved forKey:DKDySkinSuspensionKey];
        // Profile and chat glass use their own gates, independent of enabled.
        DKDySkinDisablePages();
        if (enabled || profile || chatGlass || chatMessages) DKDySkinNotify();
    } @finally { DKDySkinApplyingLicense = NO; }
}
static void DKDySkinResumeAfterLicense(void) {
    NSUserDefaults *preferences = NSUserDefaults.standardUserDefaults;
    id saved = [preferences objectForKey:DKDySkinSuspensionKey];
    if (![saved isKindOfClass:NSDictionary.class] || ![saved[@"enabled"] isKindOfClass:NSNumber.class] ||
        ![saved[@"profile"] isKindOfClass:NSNumber.class]) return;
    NSDictionary *setters = @{@"enabled":@"setEnabled:", @"profile":@"setProfileGlassEnabled:",
        @"chatGlass":@"setChatGlassEnabled:", @"chatMessages":@"setChatMessageStyleEnabled:"};
    BOOL restored = YES;
    for (NSString *key in setters) {
        // An older snapshot did not suspend chat; retain its current choices.
        if (![saved[key] isKindOfClass:NSNumber.class]) continue;
        @try { if (!DKDySkinWriteBool(DKDySkinConfiguration, setters[key], [saved[key] boolValue])) restored = NO; }
        @catch (__unused NSException *exception) { restored = NO; }
    }
    if (restored) [preferences removeObjectForKey:DKDySkinSuspensionKey];
}
void DKDySkinInstall(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKDySkinInstall(); }); return; }
    BOOL primaryImage = DKRuntimeLoadGuardShouldInitialize();
    if (!primaryImage) return;
    if (!DKLicenseIsAuthorized()) { DKDySkinSuspendForLicense(); return; }
    if (DKDySkinLoading) return;
    if (DKDySkinConfiguration) {
        DKDySkinResumeAfterLicense();
        return;
    }
    DKDySkinLoading = YES;
    @try {
        if (!NSClassFromString(@"_C7d3b1001")) {
            BOOL found = NO;
            for (NSString *path in DKDySkinCandidates()) {
                BOOL directory = NO;
                if (![NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&directory] || directory) continue;
                found = YES;
                DKDySkinLibrary = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL);
                if (DKDySkinLibrary) break;
            }
            if (!DKDySkinLibrary) {
                DKDySkinLoadStatus = found ? @"装扮组件加载失败，请重新安装完整插件" : @"未找到装扮组件，请重新安装完整插件";
                DKRuntimeLogEvent(@"native_pages", @"load_failed", @{@"file_found":@(found)});
                return;
            }
        }
        if (!DKDySkinPrepareConfiguration()) {
            DKDySkinLoadStatus = @"装扮组件接口不匹配";
            DKRuntimeLogEvent(@"native_pages", @"interface_unavailable", @{});
            return;
        }
        DKDySkinResumeAfterLicense();
        DKDySkinSettingsTitleHook(NSClassFromString(@"_C3c926b54"));
        // The unmodified library queues its own hook bootstrap on the main
        // queue after loading. Configuration is scoped before that work runs.
        DKDySkinLoadStatus = @"装扮组件已加载，打开消息、私信聊天或个人主页后生效";
        DKRuntimeLogEvent(@"native_pages", @"loaded", @{
            @"message_class":@(NSClassFromString(@"_Cf41b67d8") != Nil),
            @"profile_class":@(NSClassFromString(@"_Cdc218910") != Nil),
            @"chat_class":@(NSClassFromString(@"_Cb61765d5") != Nil),
            @"settings_class":@(NSClassFromString(@"_C3c926b54") != Nil)});
        DKDySkinNotify();
        DKDySkinLogPages();
    } @catch (__unused NSException *exception) {
        DKDySkinDisablePages();
        DKDySkinConfiguration = nil;
        DKDySkinLoadStatus = @"装扮组件初始化未完成";
        DKRuntimeLogEvent(@"native_pages", @"initialization_failed", @{});
    } @finally { DKDySkinLoading = NO; }
}
void DKDySkinRefresh(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKDySkinRefresh(); }); return; }
    DKDySkinInstall();
    if (DKDySkinConfiguration && DKLicenseIsAuthorized()) { DKDySkinNotify(); DKDySkinLogPages(); }
}
void DKDySkinReset(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKDySkinReset(); }); return; }
    // Restore native pages without deleting the original library's assets or
    // guessing private defaults keys. A later refresh must keep them disabled.
    [NSUserDefaults.standardUserDefaults removeObjectForKey:DKDySkinSuspensionKey];
    DKDySkinDisablePages();
    [NSUserDefaults.standardUserDefaults setInteger:DKDySkinConfiguration ? 1 : 2 forKey:DKDySkinMigrationKey];
    [NSUserDefaults.standardUserDefaults setInteger:DKDySkinConfiguration ? 1 : 2 forKey:DKDySkinChatMigrationKey];
    DKDySkinNotify();
}
NSString *DKDySkinStatus(void) {
    if (!DKLicenseIsAuthorized()) return @"授权未生效，页面装扮未加载";
    BOOL enabled = NO, profile = NO, chatGlass = NO;
    if (DKDySkinReadBool(DKDySkinConfiguration, @"enabled", &enabled) &&
        DKDySkinReadBool(DKDySkinConfiguration, @"profileGlassEnabled", &profile) &&
        DKDySkinReadBool(DKDySkinConfiguration, @"chatGlassEnabled", &chatGlass) &&
        !enabled && !profile && !chatGlass) return @"页面装扮已关闭";
    return DKDySkinLoadStatus ?: @"等待加载页面装扮";
}

// Only the original settings page receives a display title. Its controls and
// layout remain owned by the bundled implementation.
static NSAttributedString *DKDySkinSettingsText(NSAttributedString *text, NSString *title) {
    NSRange brand = [text.string rangeOfString:@"DySkin" options:NSCaseInsensitiveSearch];
    if (!text.length || brand.location == NSNotFound) return text;
    NSMutableAttributedString *value = [text mutableCopy];
    [value replaceCharactersInRange:brand withString:title];
    return value;
}
static void DKDySkinNameSettings(UIViewController *page) {
    NSString *title = objc_getAssociatedObject(page, &DKDySkinSettingsTitleKey) ?: @"页面装扮";
    if (!title.length || !page.viewIfLoaded) return;
    if (![page.title isEqualToString:title]) page.title = title;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:page.viewIfLoaded];
    for (NSUInteger index = 0; index < queue.count && index < 800; index++) {
        UIView *view = queue[index];
        if ([view isKindOfClass:UILabel.class]) {
            UILabel *label = (id)view;
            // The original header reads the decrypted title from its own
            // string table. Preserve fonts, suffixes and version text.
            if (label.attributedText.length) {
                NSAttributedString *value = DKDySkinSettingsText(label.attributedText, title);
                if (value != label.attributedText) label.attributedText = value;
            } else if (label.text.length && [label.text rangeOfString:@"DySkin" options:NSCaseInsensitiveSearch].location != NSNotFound) {
                label.text = DKDySkinSettingsText([[NSAttributedString alloc] initWithString:label.text], title).string;
            }
        }
        for (UIView *child in view.subviews) { if (queue.count >= 800) break; [queue addObject:child]; }
    }
}
static void DKDySkinSettingsTitleHook(Class cls) {
    static BOOL installed;
    SEL selector = @selector(viewDidLayoutSubviews);
    if (installed || !DKDySkinMethod(cls, selector, "v", "")) return;
    Method method = class_getInstanceMethod(cls, selector);
    IMP original = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^(UIViewController *page) {
        ((void (*)(id, SEL))original)(page, selector);
        DKDySkinNameSettings(page);
    });
    class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method));
    installed = YES;
}
UIViewController *DKDySkinSettingsControllerForSection(DKDySkinSettingsPage section) {
    if (!NSThread.isMainThread) return nil;
    if (section < DKDySkinSettingsPageMessages || section > DKDySkinSettingsPageChat) return nil;
    DKDySkinInstall();
    if (!DKLicenseIsAuthorized() || !DKDySkinConfiguration) return nil;
    Class cls = NSClassFromString(@"_C3c926b54");
    SEL selectTab = NSSelectorFromString(@"setCurrentTab:");
    if (![cls isSubclassOfClass:UIViewController.class] || !DKDySkinMethod(cls, selectTab, "v", @encode(NSInteger)) ||
        !DKDySkinMethod(cls, NSSelectorFromString(@"_m09264d97:"), "v", "B") ||
        !DKDySkinMethod(cls, NSSelectorFromString(@"setPreviewChatWhenInMessageTab:"), "v", "B") ||
        !DKDySkinMethod(cls, NSSelectorFromString(@"_mf171e0ce:"), "v", "B")) return nil;
    @try {
        DKDySkinSettingsTitleHook(cls);
        UIViewController *page = [[cls alloc] init];
        NSString *title = section == DKDySkinSettingsPageProfile ? @"个人主页装扮" :
            section == DKDySkinSettingsPageChat ? @"私信聊天装扮" : @"消息页装扮";
        objc_setAssociatedObject(page, &DKDySkinSettingsTitleKey, title, OBJC_ASSOCIATION_COPY_NONATOMIC);
        [page loadViewIfNeeded];
        // These are the original button handler's selection and render steps.
        // Original tab 1 combines messages and chat, with a separate chat preview.
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(page, selectTab, section == DKDySkinSettingsPageProfile ? 2 : 1);
        DKDySkinWriteBool(page, @"setPreviewChatWhenInMessageTab:", section == DKDySkinSettingsPageChat);
        DKDySkinWriteBool(page, @"_m09264d97:", NO);
        DKDySkinWriteBool(page, @"_mf171e0ce:", NO);
        DKDySkinNameSettings(page);
        page.modalPresentationStyle = UIModalPresentationPageSheet;
        return page;
    } @catch (__unused NSException *exception) {
        DKRuntimeLogEvent(@"native_pages", @"settings_unavailable", @{});
        return nil;
    }
}
UIViewController *DKDySkinSettingsControllerForPage(BOOL profile) {
    return DKDySkinSettingsControllerForSection(profile ? DKDySkinSettingsPageProfile : DKDySkinSettingsPageMessages);
}
UIViewController *DKDySkinSettingsController(void) { return DKDySkinSettingsControllerForPage(NO); }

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
                if (!DKLicenseIsAuthorized()) DKDySkinSuspendForLicense();
                DKDySkinLogPages();
            }];
    });
}

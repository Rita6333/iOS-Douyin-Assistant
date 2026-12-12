#import "DKDYtcSRuntime.h"
#import "DKHookCoverage.h"
#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKRuntimeLog.h"
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <os/lock.h>
#include <string.h>

// Static reconstruction of integration checks from the DYtcS 1.0.1 report and sample metadata.
// Each expected signature also appears in local host declarations or the public UIKit SDK.
typedef struct {
    __unsafe_unretained NSString *className;
    __unsafe_unretained NSString *selectorName;
    const char *type;
    BOOL classMethod;
    __unsafe_unretained NSString *skipReason;
    DKHookCoverageCounter coverage;
} DKDYtcSMethodProbe;

static NSString *const DKDYtcSModule = @"DYtcS.Static";
static DKDYtcSMethodProbe DKDYtcSMethods[] = {
    {.className = @"AWENormalModeTabBarController", .selectorName = @"setSelectedIndex:", .type = "v@:Q",
        .skipReason = @"tab_ownership_unconfirmed"},
    {.className = @"UIGlassEffect", .selectorName = @"effectWithStyle:", .type = "@@:q", .classMethod = YES,
        .skipReason = @"tab_ownership_unconfirmed"},
    {.className = @"AWEProfileHeaderNameAreaSectionCell_New", .selectorName = @"layoutSubviews", .type = "v@:",
        .skipReason = @"native_profile_owned_by_dyskin_bridge"},
    {.className = @"AWEAwemeDetailTableViewController", .selectorName = @"fixedCellHeight", .type = "d@:",
        .skipReason = @"fullscreen_behavior_unconfirmed"},
    {.className = @"AWEAwemeDetailTableViewController", .selectorName = @"cellHeightAtIndex:", .type = "d@:q",
        .skipReason = @"fullscreen_behavior_unconfirmed"},
    {.className = @"AWEAwemeDetailTableViewController", .selectorName = @"adjustTableViewHeightForTargetIndex:",
        .type = "v@:q", .skipReason = @"fullscreen_behavior_unconfirmed"},
    {.className = @"AWEAwemeDetailTableViewController", .selectorName = @"contentOffsetYForCellAtIndex:",
        .type = "d@:q", .skipReason = @"fullscreen_behavior_unconfirmed"},
    {.className = @"AWEPlayVideoViewController", .selectorName = @"updatePlayerBackgroundViewIfNeededWhenLandscape:fromHomepageHot:",
        .type = "v@:BB", .skipReason = @"fullscreen_behavior_unconfirmed"},
};

static NSString *const DKDYtcSPreferenceNames[] = {
    @"dytcsport_profile_layout_v1", @"dytcsport_profile_full_screen_enabled_v1", @"dytcsport_profile_page_wallpaper_data_v1",
    @"dytcsport_video_full_screen_enabled_v2", @"dytcsport_vfs_chat_video_fullscreen_20260715_v1",
    @"dytcsport_vfs_search_video_fullscreen_20260729_v1", @"dytcsport_vfs_hot_spot_video_fullscreen_20261018_v1",
    @"dytcsport_vfs_liked_video_fullscreen_20261018_v1", @"dytcsport_vfs_favorite_video_fullscreen_20261018_v1",
    @"dytcsport_vfs_playlet_detail_fullscreen_20261105_v1", @"dytcsport_vfs_allow_comment_video_scale_20260816_v1",
    @"dytcsport_vfs_remove_comment_bottom_bar_20260715_v1",
};
// The sample initializes NSUserDefaults with this suite before reading the listed switches.
static NSString *const DKDYtcSPreferenceDomain = @"com.siwenjiajia.DYtcS.ported";
static DKHookCoverageCounter DKDYtcSPreferenceCoverage[sizeof(DKDYtcSPreferenceNames) / sizeof(DKDYtcSPreferenceNames[0])];
static DKHookCoverageCounter DKDYtcSAdapterCoverage, DKDYtcSImageCoverage, DKDYtcSSubstrateCoverage;
static os_unfair_lock DKDYtcSStatusLock = OS_UNFAIR_LOCK_INIT;
static NSString *DKDYtcSLastStatus;

static NSDictionary<NSString *, NSNumber *> *DKDYtcSLoadedImages(void) {
    BOOL original = NSClassFromString(@"DYTCSPortGlassSystemCarrier") || NSClassFromString(@"DYTCSPortGlassQuickActionsDrawerView");
    BOOL substrate = NO;
    for (uint32_t index = 0; index < _dyld_image_count(); index++) {
        const char *raw = _dyld_get_image_name(index);
        if (!raw) continue;
        NSString *filename = [[NSString stringWithUTF8String:raw] lastPathComponent];
        if (!filename) continue;
        NSString *name = filename.lowercaseString;
        if ([name isEqualToString:@"dytcs.dylib"]) original = YES;
        if ([name isEqualToString:@"libsubstrate.dylib"] || [name isEqualToString:@"cydiasubstrate"] ||
            [name isEqualToString:@"substrateloader.dylib"]) substrate = YES;
    }
    return @{@"original": @(original), @"substrate": @(substrate)};
}

static BOOL DKDYtcSMatches(Method method, const char *expected) {
    if (!method || method_getNumberOfArguments(method) + 1 != strlen(expected)) return NO;
    char type[32] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != expected[0] || (type[0] == '@' && type[1] == '?')) return NO;
    for (unsigned int index = 0; index < method_getNumberOfArguments(method); index++) {
        method_getArgumentType(method, index, type, sizeof(type));
        if (type[0] != expected[index + 1] || (type[0] == '@' && type[1] == '?')) return NO;
    }
    return YES;
}

static const char *DKDYtcSPreferenceType(id value) {
    if (!value) return NULL;
    if (CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return "CFBoolean";
    if ([value isKindOfClass:NSNumber.class]) return "NSNumber";
    if ([value isKindOfClass:NSString.class]) return "NSString";
    if ([value isKindOfClass:NSData.class]) return "NSData";
    if ([value isKindOfClass:NSArray.class]) return "NSArray";
    if ([value isKindOfClass:NSDictionary.class]) return "NSDictionary";
    return "other";
}

static void DKDYtcSInspect(void) {
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
    NSDictionary<NSString *, NSNumber *> *images = DKDYtcSLoadedImages();
    BOOL originalLoaded = images[@"original"].boolValue;
    BOOL substrateLoaded = images[@"substrate"].boolValue;
    void *substrateAPI = dlsym(RTLD_DEFAULT, "MSHookMessageEx");
    NSString *blocked = originalLoaded ? @"external_original_image_loaded" : nil;
    if (!blocked && ![bundleID isEqualToString:@"com.ss.iphone.ugc.Aweme"]) blocked = @"host_bundle_not_in_source_filter";
    if (!blocked && NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 15) blocked = @"host_below_source_package_minimum";

    DKHookCoverageSetStatus(DKDYtcSModule, @"DKDYtcSRuntime", @"runtimeProbe", &DKDYtcSAdapterCoverage,
        !blocked, NULL, NULL, blocked);
    if (!blocked) DKHookCoverageHit(&DKDYtcSAdapterCoverage);
    DKHookCoverageSetStatus(DKDYtcSModule, @"dyld", @"DYtcS.dylib", &DKDYtcSImageCoverage, NO, NULL, NULL,
        originalLoaded ? @"external_original_image_loaded" : @"compiled_into_host");
    DKHookCoverageSetStatus(DKDYtcSModule, @"MobileSubstrate", @"MSHookMessageEx", &DKDYtcSSubstrateCoverage, NO, NULL, NULL,
        substrateAPI ? (substrateLoaded ? @"runtime_image_and_api_visible" : @"runtime_compatibility_api_visible")
            : (substrateLoaded ? @"runtime_image_without_api" : @"runtime_image_and_api_not_found"));

    NSUInteger matchingMethods = 0;
    for (NSUInteger index = 0; index < sizeof(DKDYtcSMethods) / sizeof(DKDYtcSMethods[0]); index++) {
        DKDYtcSMethodProbe *probe = &DKDYtcSMethods[index];
        Class cls = blocked ? Nil : NSClassFromString(probe->className);
        SEL selector = cls ? NSSelectorFromString(probe->selectorName) : NULL;
        Method method = cls ? (probe->classMethod ? class_getClassMethod(cls, selector) : class_getInstanceMethod(cls, selector)) : NULL;
        BOOL matches = DKDYtcSMatches(method, probe->type);
        NSString *reason = blocked ?: (matches ? probe->skipReason : !cls ? @"class_missing" : !method ? @"selector_missing" : @"abi_mismatch");
        if (matches) matchingMethods++;
        DKHookCoverageSetStatus(DKDYtcSModule, probe->className, probe->selectorName, &probe->coverage, NO,
            method ? method_getTypeEncoding(method) : NULL, method ? method_getImplementation(method) : NULL, reason);
    }

    NSUInteger observedSettings = 0;
    for (NSUInteger index = 0; index < sizeof(DKDYtcSPreferenceNames) / sizeof(DKDYtcSPreferenceNames[0]); index++) {
        NSString *name = DKDYtcSPreferenceNames[index];
        id value = blocked ? nil : CFBridgingRelease(CFPreferencesCopyValue((__bridge CFStringRef)name,
            (__bridge CFStringRef)DKDYtcSPreferenceDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
        const char *type = DKDYtcSPreferenceType(value);
        if (type) observedSettings++;
        DKHookCoverageSetStatus(DKDYtcSModule, @"CFPreferences", name, &DKDYtcSPreferenceCoverage[index], NO, type, NULL,
            blocked ?: (type ? @"stored_type_observed" : @"key_not_visible_in_source_domain"));
    }

    NSDictionary *diagnosis = @{ @"external_original_loaded": @(originalLoaded), @"substrate_image_visible": @(substrateLoaded),
        @"substrate_api_visible": @(substrateAPI != NULL),
        @"abi_matches": @(matchingMethods), @"keys_observed": @(observedSettings), @"reason": blocked ?: @"behavior_not_confirmed" };
    NSString *status = [NSString stringWithFormat:@"静态重建 · 非原 DYtcS 代码 · %@\n方法签名匹配 %lu，发现设置键 %lu，原版映像%@，Substrate 映像%@，API%@",
        originalLoaded ? @"检测到外置 DYtcS，静态适配已跳过" : blocked ? @"此宿主在原包范围外" : @"待真机验证",
        (unsigned long)matchingMethods, (unsigned long)observedSettings, originalLoaded ? @"在进程中" : @"未加载",
        substrateLoaded ? @"可见" : @"未发现", substrateAPI ? @"可见" : @"未发现"];
    os_unfair_lock_lock(&DKDYtcSStatusLock);
    BOOL changed = ![DKDYtcSLastStatus isEqualToString:status];
    if (changed) DKDYtcSLastStatus = status;
    os_unfair_lock_unlock(&DKDYtcSStatusLock);
    if (changed) DKRuntimeLogEvent(DKDYtcSModule, @"runtime_probe", diagnosis);
}

NSString *DKDYtcSStatus(void) {
    if (!DKLicenseFeaturesEnabledAtLaunch()) return @"静态重建 · 等待启动授权";
    os_unfair_lock_lock(&DKDYtcSStatusLock);
    NSString *status = DKDYtcSLastStatus;
    os_unfair_lock_unlock(&DKDYtcSStatusLock);
    return status ?: @"静态重建 · 等待运行时检查";
}

__attribute__((constructor)) static void DKDYtcSRuntimeStart(void) {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    @autoreleasepool {
        NSBundle *bundle = NSBundle.mainBundle;
        if ([bundle.bundlePath.pathExtension isEqualToString:@"appex"] || [bundle objectForInfoDictionaryKey:@"NSExtension"]) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            DKDYtcSInspect();
            [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DKDYtcSInspect(); }];
        });
    }
}

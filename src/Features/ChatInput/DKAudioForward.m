// 语音消息沿用抖音原生的联系人选择、上传和转发流程。
#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKRuntimeLog.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import <objc/runtime.h>
#include <string.h>

static char kDKAudioForwardInstalled;

static BOOL DKAudioForwardEnabled(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:DKKeyAudioForward] && DKLicenseIsAuthorized();
}

// 私信菜单的原生分享/转发类型为 3，与聊天表情菜单保持同一口径。
static id DKAudioForwardMenu(id original) {
    if (!DKAudioForwardEnabled()) return original;
    if (original && ![original isKindOfClass:NSArray.class]) return original;
    if ([original containsObject:@3]) return original;
    NSMutableArray *items = original ? [original mutableCopy] : [NSMutableArray array];
    [items addObject:@3];
    return [items copy];
}

static char DKAudioForwardGetterType(Method method) {
    if (!method || method_getNumberOfArguments(method) != 2) return '\0';
    char result[64] = {0};
    method_getReturnType(method, result, sizeof(result));
    const char *type = result;
    while (*type && strchr("rnNoORV", *type)) type++;
    return *type;
}

static BOOL DKAudioForwardInstall(Class cls) {
    if (!cls) return NO;
    if (objc_getAssociatedObject(cls, &kDKAudioForwardInstalled)) return YES;
    SEL forwardSelector = NSSelectorFromString(@"isSupportForward");
    SEL menuSelector = NSSelectorFromString(@"supportMessageMenuTypeList");
    Method forward = class_getInstanceMethod(cls, forwardSelector);
    Method menu = class_getInstanceMethod(cls, menuSelector);
    char result = DKAudioForwardGetterType(forward);
    if ((result != 'B' && result != 'c') || DKAudioForwardGetterType(menu) != '@') return NO;

    IMP originalForward = method_getImplementation(forward);
    IMP originalMenu = method_getImplementation(menu);
    IMP replacement;
    if (result == 'B') {
        replacement = imp_implementationWithBlock(^bool(id message) {
            if (DKAudioForwardEnabled()) return true;
            return ((bool (*)(id, SEL))originalForward)(message, forwardSelector);
        });
    } else {
        replacement = imp_implementationWithBlock(^signed char(id message) {
            if (DKAudioForwardEnabled()) return (signed char)1;
            return ((signed char (*)(id, SEL))originalForward)(message, forwardSelector);
        });
    }
    IMP menuReplacement = imp_implementationWithBlock(^id(id message) {
        return DKAudioForwardMenu(((id (*)(id, SEL))originalMenu)(message, menuSelector));
    });
    // Replace on the audio class itself, including inherited getters, so other
    // message classes keep their own forwarding restrictions.
    class_replaceMethod(cls, forwardSelector, replacement, method_getTypeEncoding(forward));
    class_replaceMethod(cls, menuSelector, menuReplacement, method_getTypeEncoding(menu));
    objc_setAssociatedObject(cls, &kDKAudioForwardInstalled, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}

__attribute__((constructor)) static void DKAudioForwardInitialize(void) {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    NSUserDefaults *preferences = NSUserDefaults.standardUserDefaults;
    if (![preferences objectForKey:DKKeyAudioForward] && [preferences objectForKey:@"XUUZEnableAudioShare"])
        [preferences setBool:[preferences boolForKey:@"XUUZEnableAudioShare"] forKey:DKKeyAudioForward];
    DKSettingsRegister(DKKeyAudioForward, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyAudioForward, @"允许转发私信语音",
            @"开启后，长按聊天中的语音消息可选择转发，再使用抖音原生联系人面板发送给好友。重新打开长按菜单生效。");
    });
    Class cls = NSClassFromString(@"AWEIMAudioMessage");
    Method forward = cls ? class_getInstanceMethod(cls, NSSelectorFromString(@"isSupportForward")) : NULL;
    Method menu = cls ? class_getInstanceMethod(cls, NSSelectorFromString(@"supportMessageMenuTypeList")) : NULL;
    BOOL installed = DKAudioForwardInstall(cls);
    DKRuntimeLogEvent(@"audio_forward", @"hook_status", @{
        @"installed": @(installed), @"class_present": @(cls != Nil),
        @"forward_encoding": forward ? [NSString stringWithUTF8String:method_getTypeEncoding(forward)] : @"",
        @"menu_encoding": menu ? [NSString stringWithUTF8String:method_getTypeEncoding(menu)] : @""
    });
}

#import "DKSettings.h"
#import "DKKeys.h"
#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKDySkinRuntime.h"
#import "DKTopBarGlass.h"
#import "DKTopBarFPSBadge.h"
#import "DKInteractionGlass.h"

static void DKOpenAppearanceSettings(UIViewController *presenter, DKDySkinSettingsPage section) {
    if (!presenter) return;
    UIViewController *page = DKDySkinSettingsControllerForSection(section);
    if (!page) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"装扮暂不可用"
            message:DKDySkinStatus() preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [presenter presentViewController:alert animated:YES completion:nil];
        return;
    }
    page.modalPresentationStyle = UIModalPresentationPageSheet;
    [presenter presentViewController:page animated:YES completion:nil];
}

__attribute__((constructor)) static void DKDySkinRegisterSettings(void) {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    @autoreleasepool {
        [NSUserDefaults.standardUserDefaults registerDefaults:@{DKKeyDySkinTheme:@YES}];
        DKSettingsRegister(DKKeyDySkinTheme, ^AWESettingItemModel *{
            return DKSettingsOnChange(DKMakeSwitch(DKKeyDySkinTheme, @"统一玻璃风格",
                @"统一已开启的首页和弹层样式。消息、私信聊天和个人主页在各自装扮页设置，底栏沿用原有设置。"), ^{
                DKDySkinRefresh();
                DKTopBarGlassRefresh(); DKTopBarFPSBadgeRefresh(); DKInteractionGlassRefresh();
            });
        });
        DKSettingsRegister(DKKeyProfileStudioSettings, ^AWESettingItemModel *{
            return DKSettingsWithoutBackup(DKMakeAction(DKKeyProfileStudioSettings, @"个人主页装扮",
                @"资料布局、背景与玻璃卡片", ^(__unused AWESettingItemModel *item, UIViewController *presenter) {
                    DKOpenAppearanceSettings(presenter, DKDySkinSettingsPageProfile);
                }));
        });
        DKSettingsRegister(DKKeyMessageStudioSettings, ^AWESettingItemModel *{
            return DKSettingsWithoutBackup(DKMakeAction(DKKeyMessageStudioSettings, @"消息页装扮",
                @"会话列表、背景与卡片", ^(__unused AWESettingItemModel *item, UIViewController *presenter) {
                    DKOpenAppearanceSettings(presenter, DKDySkinSettingsPageMessages);
                }));
        });
        DKSettingsRegister(DKKeyChatAppearanceSettings, ^AWESettingItemModel *{
            return DKSettingsWithoutBackup(DKMakeAction(DKKeyChatAppearanceSettings, @"私信聊天装扮",
                @"聊天背景、顶部、输入栏与消息样式", ^(__unused AWESettingItemModel *item, UIViewController *presenter) {
                    DKOpenAppearanceSettings(presenter, DKDySkinSettingsPageChat);
                }));
        });
    }
}

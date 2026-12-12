#import "DKSettings.h"
#import "DKKeys.h"
#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKProfileStudio.h"
#import "DKMessageStudio.h"
#import "DKChatInput.h"
#import "DKTopBarGlass.h"
#import "DKTopBarFPSBadge.h"
#import "DKInteractionGlass.h"

__attribute__((constructor)) static void DKDySkinRegisterSettings(void) {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    @autoreleasepool {
        [NSUserDefaults.standardUserDefaults registerDefaults:@{DKKeyDySkinTheme:@YES}];
        DKSettingsRegister(DKKeyDySkinTheme, ^AWESettingItemModel *{
            return DKSettingsOnChange(DKMakeSwitch(DKKeyDySkinTheme, @"DySkin 风格",
                @"统一已开启的首页、消息、聊天、个人主页和弹层样式。各项功能仍可单独开关，底栏沿用原有设置。"), ^{
                DKProfileStudioRefresh(); DKMessageStudioRefresh(); DKChatInputRefresh();
                DKTopBarGlassRefresh(); DKTopBarFPSBadgeRefresh(); DKInteractionGlassRefresh();
            });
        });
    }
}

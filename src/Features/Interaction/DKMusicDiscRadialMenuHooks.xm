#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
// DKMusicDiscRadialMenuHooks.xm — 音乐唱片交互盘 Hook 挂点与设置注册。

#import "DKMusicDiscRadialMenu.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"

%hook AWEPlayInteractionViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    DKMusicDiscSyncInteractionController(self, YES);
}

- (void)viewDidLayoutSubviews {
    %orig;
    if (DKMusicDiscIsCleanMode()) {
        DKMusicDiscSyncInteractionController(self, NO);
    }
}

%end

%hook AWEElementStackView

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *discHit = DKMusicDiscStackHitTest(self, point, event);
    if (discHit) return discHit;
    return %orig;
}

%end

// 当启用「单击唱片切换清屏」时，阻止原生单击直接跳入音乐详情页；长按菜单仍可点「原声」保存音乐。
%hook AWEMusicCoverButton

- (void)didMoveToWindow {
    %orig;
    if (self.window) DKMusicDiscAttachButton(self);
}

- (void)layoutSubviews {
    %orig;
    DKMusicDiscAttachButton(self);
}

- (void)sendAction:(SEL)action to:(id)target forEvent:(UIEvent *)event {
    if (DKPrefBool(DKKeyDiscTapClean) && DKPlayInteractionControllerForView(self)) {
        return;
    }
    %orig;
}

%end

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    [NSUserDefaults.standardUserDefaults registerDefaults:@{ DKKeyDiscParticles: @YES, DKKeyDiscDragTrailStyle: @1 }];
    DKSettingsRegister(DKKeyDiscRadialMenu, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKSettingsWithInfo(
            DKMakeSwitch(DKKeyDiscRadialMenu, @"音乐唱片弧形菜单", @"长按音乐唱片展开头像、赞、评、藏、转的弧形按钮，滑动选择、松手触发，保持清屏状态。"),
            @"默认采用参考视频的五键弧形与星尘拖尾；可切换双层快捷菜单使用保存、原声、文案和倍速。");
        return DKSettingsOnChange(item, ^{ DKMusicDiscRadialRefresh(); });
    });
    DKSettingsRegister(DKKeyDiscMenuStyle, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeChoice(DKKeyDiscMenuStyle, @"唱片菜单样式", @[@"参考视频弧形", @"双层快捷菜单"]), ^{ DKMusicDiscRadialRefresh(); });
    });
    DKSettingsRegister(DKKeyDiscTapClean, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKSettingsWithInfo(
            DKMakeSwitch(DKKeyDiscTapClean, @"单击唱片切换清屏", @"点击音乐唱片淡出顶栏、文案、互动按钮与进度条并进入清屏（保留底部导航栏），再点一次恢复；上下滑切换视频保持清屏。"),
            @"可独立开启，也可与「音乐唱片弧形菜单」配合使用；清屏后圆环位置跟随所选菜单样式。");
        return DKSettingsOnChange(item, ^{ DKMusicDiscRadialRefresh(); });
    });
    DKSettingsRegister(DKKeyDiscDragTrailStyle, ^AWESettingItemModel *{
        return DKMakeChoice(DKKeyDiscDragTrailStyle, @"滑选拖尾效果", @[ @"趣味萌虫", @"星尘流光", @"炫彩光束", @"极简光点" ]);
    });
    DKSettingsRegister(DKKeyDiscParticles, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyDiscParticles, @"星空粒子特效", @"展开菜单、滑动选择或清屏收拢时飘散微光星点粒子。");
    });
    %init;
}

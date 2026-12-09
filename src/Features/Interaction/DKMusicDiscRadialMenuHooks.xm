// DKMusicDiscRadialMenuHooks.xm — 音乐唱片交互盘 Hook 挂点与设置注册。

#import "DKMusicDiscRadialMenu.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"

%hook AWEPlayInteractionViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    DKMusicDiscSyncInteractionController(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    if (DKMusicDiscIsCleanMode()) {
        DKMusicDiscSyncInteractionController(self);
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
    DKSettingsRegister(DKKeyDiscRadialMenu, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKSettingsWithInfo(
            DKMakeSwitch(DKKeyDiscRadialMenu, @"音乐唱片双层弧形菜单", @"长按右下角音乐唱片展开双层弧形快捷菜单（内圈赞/评/藏/转，外圈弧形保存/原声/文案/倍速），松手即触发。"),
            @"按住唱片向左滑动可顺滑切换内圈互动或外圈弧形玻璃功能块。");
        return DKSettingsOnChange(item, ^{ DKMusicDiscRadialRefresh(); });
    });
    DKSettingsRegister(DKKeyDiscTapClean, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKSettingsWithInfo(
            DKMakeSwitch(DKKeyDiscTapClean, @"单击唱片切换清屏", @"点击音乐唱片将顶栏、底栏与互动按钮平滑收拢进唱片并进入清屏，再点一次恢复；上下滑切换视频保持清屏。"),
            @"可独立开启，也可与「音乐唱片双层弧形菜单」配合使用。");
        return DKSettingsOnChange(item, ^{ DKMusicDiscRadialRefresh(); });
    });
    DKSettingsRegister(DKKeyDiscDragTrailStyle, ^AWESettingItemModel *{
        return DKMakeChoice(DKKeyDiscDragTrailStyle, @"滑选拖尾效果", @[ @"炫彩光束", @"趣味萌虫", @"极简光点" ]);
    });
    DKSettingsRegister(DKKeyDiscParticles, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyDiscParticles, @"星空粒子特效", @"展开菜单、滑动选择或清屏收拢时飘散微光星点粒子。");
    });
    %init;
}

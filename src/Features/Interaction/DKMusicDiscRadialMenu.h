// DKMusicDiscRadialMenu.h — 音乐唱片悬浮交互盘：点击进退清屏、长按展开双层弧形快捷菜单与滑动拖尾。

#ifndef DKMusicDiscRadialMenu_h
#define DKMusicDiscRadialMenu_h

#import <UIKit/UIKit.h>

@class AWEElementStackView;
@class AWEMusicCoverButton;

#ifdef __cplusplus
extern "C" {
#endif

/// 右侧元素栈布局后挂载唱片手势并同步清屏态。
void DKMusicDiscRadialApplyStack(AWEElementStackView *stack);
/// 外观缩放前移除上一轮清屏位移，避免行缩放累积。
void DKMusicDiscPrepareStackAppearance(AWEElementStackView *stack);

/// 直接在音乐唱片按钮上挂载单击/长按交互手势（兼容非标准布局栈）。
void DKMusicDiscAttachButton(AWEMusicCoverButton *button);

/// 返回当前是否处于唱片快捷清屏模式。
BOOL DKMusicDiscIsCleanMode(void);

/// 供 AWEElementStackView hitTest: 调用，确保清屏上移后的音乐唱片可稳定响应触摸。
UIView *DKMusicDiscStackHitTest(AWEElementStackView *stack, CGPoint point, UIEvent *event);

/// 显示或布局时同步清屏态，页面显示时同步播放倍速。
void DKMusicDiscSyncInteractionController(UIViewController *controller, BOOL appearing);

/// 设置变更时刷新全部可见交互栈。
void DKMusicDiscRadialRefresh(void);

/// 打开指定场景中当前作品的原生分享面板；没有可用的分享按钮时返回 NO。
BOOL DKMusicDiscShareCurrentVideo(UIWindowScene *scene);

/// 主线程按指定场景、可见页面和实际命中 cell 解析当前交互控制器；请在弹出菜单前调用。
UIViewController *DKMusicDiscCurrentInteractionController(UIWindowScene *scene);

/// 统一设置当前视频倍速（供弧形菜单「倍速」与外部模块共享）。
double DKMusicDiscCyclePlaybackSpeed(UIViewController *interactionVC);
BOOL DKMusicDiscApplyPlaybackSpeed(UIViewController *interactionVC, double speed);
/// 仅向当前播放控制器应用指定倍速（按实际 ObjC 签名安全传参，不改写唱片菜单倍速状态）。
BOOL DKMusicDiscApplyRateWithoutStore(UIViewController *interactionVC, double speed);
double DKMusicDiscCurrentPlaybackSpeed(void);

#ifdef __cplusplus
}
#endif

#endif /* DKMusicDiscRadialMenu_h */

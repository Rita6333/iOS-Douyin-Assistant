#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
// DKFloatingButtonsHooks.xm — 悬浮倍速按钮、悬浮清屏按钮、完整互动数字与评论兼容毛玻璃宿主生命周期接入。

#import "DKDYYYShim.h"
#import "DKKeys.h"
#import "DKMusicDiscRadialMenu.h"
#import "DKPlaybackOverlay.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DY778Core.h"
#import "DYYYCommentBlurCoordinator.h"
#import "DYYYExactInteractionCountHooks.h"
#import "DYYYFloatClearButton.h"
#import "DYYYFloatSpeedButton.h"
#import "DYYYFloatingButtonCoordinator.h"
#import <objc/message.h>
#import <objc/runtime.h>

static id gDKFloatActiveToken = nil;
static id gDKFloatResignToken = nil;
static id gDKFloatKeyWindowToken = nil;

static BOOL DKFloatAnyEnabled(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    return [defaults boolForKey:DKKeyFloatSpeedButton] || [defaults boolForKey:DKKeyFloatClearButton];
}

static double DKFloatConfiguredDefaultSpeed(void) {
    id raw = [NSUserDefaults.standardUserDefaults objectForKey:DKKeyFloatSpeedDefault];
    double value = [raw respondsToSelector:@selector(doubleValue)] ? [raw doubleValue] : 1.0;
    return (isfinite(value) && value >= 0.25 && value <= 5.0) ? value : 1.0;
}

static double DKFloatConfiguredLongPressSpeed(void) {
    id raw = [NSUserDefaults.standardUserDefaults objectForKey:DKKeyFloatSpeedLongPress];
    double value = [raw respondsToSelector:@selector(doubleValue)] ? [raw doubleValue] : 2.0;
    return (isfinite(value) && value >= 0.5 && value <= 5.0) ? value : 2.0;
}

static void DKFloatSyncInteractionController(UIViewController *controller) {
    if (!controller) return;
    if (DKFloatAnyEnabled()) {
        [DYYYFloatingButtonCoordinator registerInteractionController:controller];
        [DYYYFloatingButtonCoordinator refresh];
    }
    if (DY778Bool(@"playback.defaultEnabled")) return;
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyFloatSpeedButton]) {
        double speed = getCurrentSpeed();
        if (speed >= 0.25 && fabs(speed - 1.0) > 0.01) {
            DKMusicDiscApplyRateWithoutStore(controller, speed);
        }
    } else {
        double defSpeed = DKFloatConfiguredDefaultSpeed();
        if (fabs(defSpeed - 1.0) > 0.01) {
            DKMusicDiscApplyRateWithoutStore(controller, defSpeed);
        }
    }
}

#pragma mark - 播放交互与悬浮按钮生命周期

%hook AWEPlayInteractionViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    DKFloatSyncInteractionController(self);
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton registerClearSubtree:self.viewIfLoaded];
        [hideButton hideUIElements];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if (DKFloatAnyEnabled()) {
        [DYYYFloatingButtonCoordinator registerInteractionController:self];
    }
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
}

%new
- (void)speedButtonTapped:(UIButton *)sender {
    [(FloatingSpeedButton *)sender resetFadeTimer];
    NSArray *speeds = getSpeedOptions();
    if (speeds.count == 0) return;

    NSInteger currentIndex = getCurrentSpeedIndex();
    NSInteger newIndex = (currentIndex + 1) % (NSInteger)speeds.count;
    setCurrentSpeedIndex(newIndex);

    double newSpeed = [speeds[newIndex] doubleValue];
    updateSpeedButtonUI();

    [UIView animateWithDuration:0.1
                          delay:0
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{
        sender.transform = CGAffineTransformMakeScale(1.1, 1.1);
    } completion:^(__unused BOOL finished) {
        [UIView animateWithDuration:0.1
                              delay:0
                            options:UIViewAnimationOptionCurveEaseIn
                         animations:^{
            sender.transform = CGAffineTransformIdentity;
        } completion:nil];
    }];

    UIViewController *currentController = DYYYCurrentSpeedInteractionController() ?: self;
    if (speedButton) {
        speedButton.interactionController = currentController;
    }
    DKMusicDiscApplyRateWithoutStore(currentController, newSpeed);
}

%end

#pragma mark - 原生长按倍速自定义速度（联动）

%group DKFloatLongPressSpeedGroup
%hook AWEPlayInteractionSpeedController

- (void)longPressSpeedControlDidChangeSpeed:(id)speedControl {
    %orig;
    if (![NSUserDefaults.standardUserDefaults boolForKey:DKKeyFloatSpeedGesture]) return;
    double target = DKFloatConfiguredLongPressSpeed();
    if (fabs(target - 2.0) <= 0.01) return;
    // 仅在原生长按加速确实处于激活态时覆写倍速，松手恢复 1.0x 时不干扰
    BOOL active = NO;
    @try {
        id v = [self valueForKey:@"isInLongPressFastSpeed"];
        if ([v respondsToSelector:@selector(boolValue)]) active = [v boolValue];
    } @catch (__unused NSException *e) {
        active = YES;
    }
    if (!active) return;
    UIViewController *current = DYYYCurrentSpeedInteractionController();
    if (current) {
        DKMusicDiscApplyRateWithoutStore(current, target);
    }
}

%end
%end

#pragma mark - 窗口可见性与清屏/纯净/评论协调

%hook UIViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (DKFloatAnyEnabled()) {
        [DYYYFloatingButtonCoordinator refresh];
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    if (DKFloatAnyEnabled()) {
        [DYYYFloatingButtonCoordinator refresh];
    }
}

%end

%hook AWENormalModeTabBarController

- (void)setSelectedIndex:(NSUInteger)index {
    %orig;
    if (DKFloatAnyEnabled()) {
        [DYYYFloatingButtonCoordinator refresh];
        [DYYYFloatingButtonCoordinator setNeedsRefresh];
    }
}

%end

%hook AFDPureModePageContainerViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (DKFloatAnyEnabled()) {
        [DYYYFloatingButtonCoordinator pureModeController:self visible:YES];
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    if (DKFloatAnyEnabled()) {
        [DYYYFloatingButtonCoordinator pureModeController:self visible:NO];
    }
}

%end

%hook AWEFeedContainerViewController

- (void)aweme:(id)model currentIndexDidChange:(NSInteger)index {
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
    %orig;
    UIViewController *current = DYYYCurrentSpeedInteractionController();
    if (current) {
        DKFloatSyncInteractionController(current);
    }
}

%end

%hook AWEFeedViewCell

- (void)didMoveToWindow {
    %orig;
    if (hideButton.isElementsHidden && self.window) {
        [hideButton registerClearSubtree:self];
        [hideButton hideUIElements];
    }
}

- (void)layoutSubviews {
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
    %orig;
}

%end

#pragma mark - 评论区低版本模糊兼容回退（仅非 iOS 26 液态玻璃模式时生效）

%group DKCommentBlurCompatInnerGroup
%hook AWECommentPanelContainerSwiftImpl_CommentContainerInnerViewController

- (void)viewDidLayoutSubviews {
    %orig;
    if (DKCommentBlurCompatShouldBeActive()) {
        [DYYYCommentBlurCoordinator layoutController:self];
    }
    if (DKFloatAnyEnabled()) {
        [DYYYFloatingButtonCoordinator commentController:self visible:YES];
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    if (DKFloatAnyEnabled()) {
        [DYYYFloatingButtonCoordinator commentController:self visible:NO];
    }
}

%end
%end

%hook AWEBaseListViewController

- (void)viewDidLayoutSubviews {
    %orig;
    if (DKCommentBlurCompatShouldBeActive()) {
        [DYYYCommentBlurCoordinator layoutController:self];
    }
}

%end

%hook YYLabel

- (void)setBackgroundColor:(UIColor *)color {
    if (DKCommentBlurCompatShouldBeActive()) {
        %orig([DYYYCommentBlurCoordinator backgroundColorForTextView:self proposed:color]);
    } else {
        %orig;
    }
}

- (void)setOpaque:(BOOL)opaque {
    if (DKCommentBlurCompatShouldBeActive()) {
        %orig([DYYYCommentBlurCoordinator opaqueForTextView:self proposed:opaque]);
    } else {
        %orig;
    }
}

- (void)didMoveToWindow {
    %orig;
    if (DKCommentBlurCompatShouldBeActive()) {
        [DYYYCommentBlurCoordinator layoutTextView:self];
    }
}

- (void)layoutSubviews {
    %orig;
    if (DKCommentBlurCompatShouldBeActive()) {
        [DYYYCommentBlurCoordinator layoutTextView:self];
    }
}

%end

#pragma mark - 构造器与设置注册

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    DKSettingsRegister(DKKeyFloatSpeedButton, ^AWESettingItemModel * {
        return DKSettingsOnChange(DKMakeSwitch(DKKeyFloatSpeedButton, @"启用悬浮倍速按钮",
            @"在播放界面显示可拖动悬浮倍速球，点击轮换倍速，长按锁定位置"), ^{
            if (![NSUserDefaults.standardUserDefaults boolForKey:DKKeyFloatSpeedButton]) {
                setCurrentSpeedValue(1.0f);
                UIViewController *cur = DYYYCurrentSpeedInteractionController();
                if (cur) DKMusicDiscApplyRateWithoutStore(cur, DKFloatConfiguredDefaultSpeed());
            }
            [DYYYFloatingButtonCoordinator reloadConfiguration];
        });
    });

    DKSettingsRegister(DKKeyFloatSpeedStickEdge, ^AWESettingItemModel * {
        return DKSettingsOnChange(DKMakeSwitch(DKKeyFloatSpeedStickEdge, @"悬浮倍速按钮贴边吸附",
            @"松手后自动吸附到屏幕边缘"), ^{
            [DYYYFloatingButtonCoordinator reloadConfiguration];
        });
    });

    DKSettingsRegister(DKKeyFloatSpeedAutoHide, ^AWESettingItemModel * {
        return DKSettingsOnChange(DKMakeSwitch(DKKeyFloatSpeedAutoHide, @"悬浮倍速自动隐藏",
            @"需同时开启贴边吸附；无操作 30 秒后贴边缩为细条"), ^{
            [DYYYFloatingButtonCoordinator reloadConfiguration];
        });
    });

    DKSettingsRegister(DKKeyFloatSpeedOptions, ^AWESettingItemModel * {
        AWESettingItemModel *item = DKMakeTextInput(DKKeyFloatSpeedOptions, @"悬浮倍速选项",
            @"0.75,1.0,1.25,1.5,2.0,2.5,3.0", 120);
        return DKSettingsWithInfo(DKSettingsOnChange(item, ^{
            DYYYNormalizeSpeedSettingsForRequiredSpeeds();
            updateSpeedButtonUI();
        }), @"用英文逗号分隔要循环切换的倍速，例如 0.75,1.0,1.25,1.5,2.0,3.0");
    });

    DKSettingsRegister(DKKeyFloatSpeedDefault, ^AWESettingItemModel * {
        AWESettingItemModel *item = DKMakeTextInput(DKKeyFloatSpeedDefault, @"默认播放倍速", @"1.0", 12);
        return DKSettingsWithInfo(DKSettingsOnChange(item, ^{
            DYYYNormalizeSpeedSettingsForRequiredSpeeds();
            [DYYYFloatingButtonCoordinator reloadConfiguration];
        }), @"进入视频时使用的悬浮倍速。需开启悬浮倍速按钮；已开启「视频默认倍速」时优先使用该项设置。");
    });

    DKSettingsRegister(DKKeyFloatSpeedLongPress, ^AWESettingItemModel * {
        AWESettingItemModel *item = DKMakeTextInput(DKKeyFloatSpeedLongPress, @"长按触发倍速值", @"2.0", 12);
        return DKSettingsWithInfo(DKSettingsOnChange(item, ^{
            DYYYNormalizeSpeedSettingsForRequiredSpeeds();
        }), @"自定义长按加速时的倍速数值，例如 1.5、2.0、3.0");
    });

    DKSettingsRegister(DKKeyFloatSpeedGesture, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyFloatSpeedGesture, @"接管原生长按加速倍速",
            @"开启后长按屏幕两侧使用上方自定义的「长按触发倍速值」");
    });

    DKSettingsRegister(DKKeyFloatSpeedReset, ^AWESettingItemModel * {
        return DKSettingsWithoutBackup(DKMakeAction(DKKeyFloatSpeedReset, @"重置悬浮倍速位置", @"恢复默认坐标",
            ^(__unused AWESettingItemModel *item, __unused UIViewController *presenter) {
            [NSUserDefaults.standardUserDefaults removeObjectForKey:@"DYYYSpeedButtonCenterXPercent"];
            [NSUserDefaults.standardUserDefaults removeObjectForKey:@"DYYYSpeedButtonCenterYPercent"];
            if (speedButton) {
                [speedButton resetToDefaultPosition];
            }
            [DKShimUtils showToast:@"已重置悬浮倍速按钮位置"];
        }));
    });

    DKSettingsRegister(DKKeyFloatClearButton, ^AWESettingItemModel * {
        return DKSettingsOnChange(DKMakeSwitch(DKKeyFloatClearButton, @"启用悬浮清屏按钮",
            @"在播放界面显示可拖动清屏圆球，点击一键隐藏/恢复界面控件"), ^{
            [DYYYFloatingButtonCoordinator reloadConfiguration];
        });
    });

    DKSettingsRegister(DKKeyFloatClearStickEdge, ^AWESettingItemModel * {
        return DKSettingsOnChange(DKMakeSwitch(DKKeyFloatClearStickEdge, @"悬浮清屏按钮贴边吸附",
            @"松手后自动吸附到屏幕边缘"), ^{
            [DYYYFloatingButtonCoordinator reloadConfiguration];
        });
    });

    DKSettingsRegister(DKKeyFloatClearHideStatusBar, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyFloatClearHideStatusBar, @"清屏时隐藏状态栏",
            @"悬浮清屏开启状态下同步隐藏顶部系统状态栏");
    });

    DKSettingsRegister(DKKeyFloatClearHidePauseIcon, ^AWESettingItemModel * {
        return DKSettingsOnChange(DKMakeSwitch(DKKeyFloatClearHidePauseIcon, @"清屏时隐藏暂停图标",
            @"悬浮清屏开启状态下同时隐藏视频中央暂停键"), ^{
            [DYYYFloatingButtonCoordinator reloadConfiguration];
        });
    });

    DKSettingsRegister(DKKeyFloatClearHideProgress, ^AWESettingItemModel * {
        return DKSettingsOnChange(DKMakeSwitch(DKKeyFloatClearHideProgress, @"清屏时隐藏进度条",
            @"悬浮清屏开启状态下隐藏底部视频进度条"), ^{
            [DYYYFloatingButtonCoordinator reloadConfiguration];
        });
    });

    DKSettingsRegister(DKKeyFloatClearHideTabBar, ^AWESettingItemModel * {
        return DKSettingsOnChange(DKMakeSwitch(DKKeyFloatClearHideTabBar, @"清屏时隐藏底栏",
            @"悬浮清屏开启状态下同时隐藏底部导航栏"), ^{
            [DYYYFloatingButtonCoordinator reloadConfiguration];
        });
    });

    DKSettingsRegister(DKKeyFloatClearReset, ^AWESettingItemModel * {
        return DKSettingsWithoutBackup(DKMakeAction(DKKeyFloatClearReset, @"重置悬浮清屏位置", @"恢复默认坐标",
            ^(__unused AWESettingItemModel *item, __unused UIViewController *presenter) {
            [NSUserDefaults.standardUserDefaults removeObjectForKey:@"DYYYHideButtonCenterXPercent"];
            [NSUserDefaults.standardUserDefaults removeObjectForKey:@"DYYYHideButtonCenterYPercent"];
            if (hideButton) {
                [hideButton resetToDefaultPosition];
            }
            [DKShimUtils showToast:@"已重置悬浮清屏按钮位置"];
        }));
    });

    DYYYStartExactInteractionCountHooks();

    Class innerClass = objc_getClass("AWECommentPanelContainerSwiftImpl.CommentContainerInnerViewController");
    if (innerClass && [innerClass isSubclassOfClass:UIViewController.class]) {
        %init(DKCommentBlurCompatInnerGroup,
              AWECommentPanelContainerSwiftImpl_CommentContainerInnerViewController = innerClass);
    }

    Class speedClass = objc_getClass("AWEPlayInteractionSpeedController");
    if (speedClass && class_getInstanceMethod(speedClass, @selector(longPressSpeedControlDidChangeSpeed:))) {
        %init(DKFloatLongPressSpeedGroup);
    }

    %init;

    dispatch_async(dispatch_get_main_queue(), ^{
        [DYYYFloatingButtonCoordinator reloadConfiguration];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        if (!gDKFloatKeyWindowToken) {
            gDKFloatKeyWindowToken = [center addObserverForName:UIWindowDidBecomeKeyNotification
                                                         object:nil
                                                          queue:NSOperationQueue.mainQueue
                                                     usingBlock:^(__unused NSNotification *note) {
                [DYYYFloatingButtonCoordinator reloadConfiguration];
            }];
        }
        if (!gDKFloatActiveToken) {
            gDKFloatActiveToken = [center addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(__unused NSNotification *note) {
                [DYYYFloatingButtonCoordinator setApplicationActive:YES];
                [DYYYFloatingButtonCoordinator reloadConfiguration];
            }];
        }
        if (!gDKFloatResignToken) {
            gDKFloatResignToken = [center addObserverForName:UIApplicationWillResignActiveNotification
                                                      object:nil
                                                       queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(__unused NSNotification *note) {
                [DYYYFloatingButtonCoordinator setApplicationActive:NO];
            }];
        }
    });
}

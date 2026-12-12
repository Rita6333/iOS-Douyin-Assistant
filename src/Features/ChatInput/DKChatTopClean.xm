#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
// DKChatTopClean.xm — 普通聊天顶栏精简：按钮与标题经原生 provider 退出布局，圆点缺口同步还原。

#import "DKChatInput.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"
#import "DouyinHeaders.h"
#import <objc/runtime.h>

static NSHashTable *gDKChatUnreadViews;
static NSHashTable *gDKChatAvatarComponents;
static NSHashTable *gDKChatGroupBars;
static NSHashTable *gDKChatNaviComponents;
static char kDKChatUnreadCountKey;
static char kDKChatAvatarNotchKey;

static BOOL DKChatTopRemoved(id component, NSString *key) {
    return DKPrefBool(key) && DKChatInputController(component);
}

static void DKChatBackSync(AWEIMNavigationUnreadView *view) {
    if (!DKChatInputControllerForPageView(view)) return;
    [gDKChatUnreadViews addObject:view];
    DKAdjustFade(view.backButton, DKPrefBool(DKKeyChatRemoveBack) ? 0.0 : 1.0, CGSizeZero);
}

// 在线圆点被移除时撤掉头像缺口；恢复显示时交回原生缺口。
static void DKChatAvatarNotchApply(AWEIMMessageListNaviBarTitleAvatarComponent *component) {
    UIView *dot = component.onlineDotView;
    BOOL away = DKPrefBool(DKKeyChatRemoveOnline);
    if (!away && !objc_getAssociatedObject(component, &kDKChatAvatarNotchKey)) return;
    objc_setAssociatedObject(component, &kDKChatAvatarNotchKey, away ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CALayer *layer = component.contentView.layer;
    CALayer *mask = !away && dot && !dot.hidden ? component.notchLayer : nil;
    if (layer.mask != mask) layer.mask = mask;
}

static void DKChatOnlineDotSync(AWEIMMessageListNaviBarTitleAvatarComponent *component) {
    if (!DKChatInputController(component)) return;
    [gDKChatAvatarComponents addObject:component];
    DKAdjustFade(component.onlineDotView, DKPrefBool(DKKeyChatRemoveOnline) ? 0.0 : 1.0, CGSizeZero);
    DKChatAvatarNotchApply(component);
}

static void DKChatGroupCleanSync(UIView *view) {
    if (!DKChatInputControllerForPageView(view)) return;
    [gDKChatGroupBars addObject:view];
    DKAdjustAlpha(view, DKPrefBool(DKKeyChatRemoveMenu) ? 0.0 : 1.0);
}

static void DKChatNativePageLayout(UIViewController *host) {
    id manager = DKChatInputObjectIvar(host, "_componentManager");
    for (id module in ((AWEIMComponentManager *)manager).components) {
        if (!DKChatInputIsKind(module, @"IESIMConversationLayoutModule")) continue;
        id children = DKChatInputObjectIvar(module, "componentManager");
        for (id child in ((AWEIMComponentManager *)children).components) {
            if (DKChatInputIsKind(child, @"AWEIMMessageListLayoutComponent")) {
                [(AWEIMMessageListLayoutComponent *)child p_layoutWithAnimation:NO coordinate:nil];
                return;
            }
        }
    }
}

void DKChatTopCleanRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKChatTopCleanRefresh(); });
        return;
    }
    for (AWEIMNavigationUnreadView *view in gDKChatUnreadViews.allObjects) {
        NSNumber *count = objc_getAssociatedObject(view, &kDKChatUnreadCountKey);
        if (count) [view updateWithCount:count.longLongValue];
        DKChatBackSync(view);
    }
    for (id component in gDKChatAvatarComponents.allObjects) DKChatOnlineDotSync(component);
    for (UIView *bar in gDKChatGroupBars.allObjects) DKChatGroupCleanSync(bar);
    for (AWEIMMessageListNaviBarComponent *component in gDKChatNaviComponents.allObjects) {
        if (!DKChatInputController(component)) continue;
        [component setNeedsUpdateNaviBar];
        [component.naviBarTitleService setNeedsUpdateNaviBarTitle];
        DKChatNativePageLayout(component.context.hostViewController);
        [component.context.hostViewController.viewIfLoaded setNeedsLayout];
    }
}

%group DKChatTopCleanHooks
%hook AWEIMMessageListNaviBarComponent
- (void)p_setupNaviBar {
    %orig;
    [gDKChatNaviComponents addObject:self];
}
%end
%hook AWEIMNavigationUnreadView
- (void)updateWithCount:(long long)count {
    objc_setAssociatedObject(self, &kDKChatUnreadCountKey, @(count), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL remove = DKPrefBool(DKKeyChatRemoveUnread) && DKChatInputControllerForPageView(self);
    %orig(remove ? 0 : count);
    DKChatBackSync(self);
}
- (void)p_updateUI { %orig; DKChatBackSync(self); }
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (DKPrefBool(DKKeyChatRemoveBack) && DKChatInputControllerForPageView(self)
        && CGRectContainsPoint(self.backButton.frame, point)) return nil;
    return %orig;
}
%end
%hook AWEIMMessageListNaviBarBackAndUnreadCountComponent
- (UIView *)naviBarView {
    AWEIMNavigationUnreadView *view = (id)%orig;
    if (!view || !DKChatInputController(self)) return view;
    NSNumber *count = objc_getAssociatedObject(view, &kDKChatUnreadCountKey);
    if (count) [view updateWithCount:count.longLongValue];
    DKChatBackSync(view);
    if (DKPrefBool(DKKeyChatRemoveBack) && (DKPrefBool(DKKeyChatRemoveUnread) || view.unreadCountView.hidden || view.unreadCountView.alpha <= 0.01)) return nil;
    return view;
}
%end
%hook AWEIMMessageListOnLineComponent
- (UIView *)naviBarTitleCustomView {
    UIView *view = %orig;
    return DKChatTopRemoved(self, DKKeyChatRemoveOnline) ? nil : view;
}
%end
%hook AWEIMMessageListNaviBarTitleAvatarComponent
- (void)p_updateDots { %orig; DKChatOnlineDotSync(self); }
- (UIView *)naviBarTitleCustomView {
    UIView *view = %orig;
    DKChatOnlineDotSync(self);
    return view;
}
%end
%hook AWEIMMessageListNaviVoIPEntryComponent
- (UIView *)naviBarView {
    UIView *view = %orig;
    return DKChatTopRemoved(self, DKKeyChatRemoveCall) ? nil : view;
}
%end
%hook AWEIMMessageListNaviBarChatDetailComponent
- (UIView *)naviBarView {
    UIView *view = %orig;
    return DKChatTopRemoved(self, DKKeyChatRemoveMenu) ? nil : view;
}
%end
%hook AWEIMMessageListNaviBarGroupZoneToggleComponent
- (UIView *)naviBarView {
    UIView *view = %orig;
    return DKChatTopRemoved(self, DKKeyChatRemoveMenu) ? nil : view;
}
%end
%hook AWEIMGroupZoneConversationComponent
- (double)desiredGroupZoneHeight {
    return DKChatTopRemoved(self, DKKeyChatRemoveMenu) ? 0.0 : %orig;
}
// 原生只在这里同步算一次是否展开（不带动画），之后才进入转场与首帧；此时收起，首帧即为收起态。
- (void)hostVC_viewDidLoad {
    %orig;
    if (DKPrefBool(DKKeyChatGroupZoneNoAutoExpand) && DKChatInputController(self) && self.isGroupZoneExpanded) {
        [self toggleGroupZoneExpanded:NO];
    }
}
%end
%hook DKChatCleanGroupEntryBar
- (void)layoutSubviews { %orig; DKChatGroupCleanSync(self); }
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (DKPrefBool(DKKeyChatRemoveMenu) && DKChatInputControllerForPageView(self)) return nil;
    return %orig;
}
%end
%end

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    gDKChatUnreadViews = [NSHashTable weakObjectsHashTable];
    gDKChatAvatarComponents = [NSHashTable weakObjectsHashTable];
    gDKChatGroupBars = [NSHashTable weakObjectsHashTable];
    gDKChatNaviComponents = [NSHashTable weakObjectsHashTable];
    NSArray *rows = @[
        @[ DKKeyChatRemoveBack, @"移除返回按钮", @"移除聊天页顶部的返回箭头并关闭箭头区域的点击，未读数字由独立设置控制。" ],
        @[ DKKeyChatRemoveUnread, @"移除未读数字显示", @"移除返回箭头旁的未读数字与底板，返回箭头保持原生功能。" ],
        @[ DKKeyChatRemoveOnline, @"移除在线状态显示", @"移除聊天页顶部头像上的在线圆点及名称下方的在线状态文字。" ],
        @[ DKKeyChatRemoveCall, @"移除通话按钮", @"移除聊天页顶部的通话入口，并收回布局占位。" ],
        @[ DKKeyChatRemoveMenu, @"移除菜单按钮", @"移除群聊顶部的展开按钮与群功能栏并收回占位；私聊移除右上角聊天详情入口。" ],
        @[ DKKeyChatGroupZoneNoAutoExpand, @"不自动展开群聊顶部",
           @"进入群聊时，若群功能栏被自动展开（群主、管理员或功能项有新内容时），在页面显示前收起；未展开时不做处理，仍可点右上角按钮手动展开。" ],
    ];
    for (NSArray *row in rows) DKSettingsRegister(row[0], ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(row[0], row[1], row[2]);
        DKSettingsOnChange(item, ^{ DKChatTopCleanRefresh(); });
        return item;
    });
    %init(DKChatTopCleanHooks, DKChatCleanGroupEntryBar = NSClassFromString(@"AWEIMGroupImpl.GroupZoneEntryBarView"));
}

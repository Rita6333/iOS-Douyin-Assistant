// DYins 1.1.1: bubble hooks at 0x209414, material/geometry at 0x20848c.
#import "DKChatLiquidBubble.h"
#import "DKChatDySkinCanvas.h"
#import "DKDySkinTheme.h"
#import "DKInsGlassView.h"
#import "DKKeys.h"
#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <objc/runtime.h>

@interface AWEIMMessageBubbleGradientView : UIView
- (UIView *)gradientView;
- (UIView *)userBubbleView;
- (void)setGradientImage:(id)image;
- (void)setImageView:(id)view;
- (void)setGradientHide:(BOOL)hidden checkDiff:(BOOL)checkDiff;
- (void)setBubbleViewHidden:(BOOL)hidden;
@end
@interface AWEIMReusableCommonCell : UITableViewCell
@end

@interface DKChatLiquidBubbleState : NSObject
@property (nonatomic, strong) DKInsGlassView *glass;
@property (nonatomic, strong) UIColor *background;
@property (nonatomic, strong) NSMapTable<UIView *, NSNumber *> *hiddenViews;
@property (nonatomic) BOOL syncing;
@property (nonatomic, weak) UITableViewCell *cell;
@property (nonatomic, weak) UIView *avatar;
@property (nonatomic) BOOL styled, dark, outgoing, clear, themed;
@property (nonatomic) CGFloat radius;
@end
@implementation DKChatLiquidBubbleState
@end

static char kDKChatLiquidBubbleState;
static char kDKChatLiquidBubbleHiddenByHost;
static char kDKChatCellBubbles;
static NSHashTable<UIView *> *gDKChatLiquidBubbles;

static NSInteger DKChatLiquidBubbleMode(void) {
    NSInteger mode = DKPrefInteger(DKKeyChatLiquidBubble);
    return mode == 1 || mode == 2 ? mode : 0;
}

static void DKChatLiquidBubbleRestore(UIView *bubble) {
    DKChatLiquidBubbleState *state = objc_getAssociatedObject(bubble, &kDKChatLiquidBubbleState);
    if (!state || state.syncing) return;
    state.syncing = YES;
    [state.glass removeFromSuperview];
    if ([bubble.backgroundColor isEqual:UIColor.clearColor]) bubble.backgroundColor = state.background;
    for (UIView *view in state.hiddenViews.keyEnumerator.allObjects) {
        if (view.hidden) view.hidden = [[state.hiddenViews objectForKey:view] boolValue];
    }
    objc_setAssociatedObject(bubble, &kDKChatLiquidBubbleState, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UITableViewCell *DKChatLiquidBubbleCell(UIView *bubble) {
    for (UIView *view = bubble.superview; view; view = view.superview) {
        if ([view isKindOfClass:UITableViewCell.class]) return (id)view;
    }
    return nil;
}

static BOOL DKChatLiquidBubbleOutgoing(UIView *bubble, UITableViewCell *cell, DKChatLiquidBubbleState *state) {
    UIView *content = cell.contentView;
    CGFloat width = CGRectGetWidth(content.bounds);
    if (width < 80) width = CGRectGetWidth(bubble.window.bounds);
    UIView *avatar = state.avatar;
    if (avatar && !avatar.hidden && [avatar isDescendantOfView:content])
        return [avatar.superview convertPoint:avatar.center toView:content].x > width * .5;
    CGRect frame = [bubble convertRect:bubble.bounds toView:content];
    if (CGRectGetMaxX(frame) < width * .5 || CGRectGetMinX(frame) > width * .5)
        return CGRectGetMidX(frame) > width * .5;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:content];
    for (NSUInteger index = 0; index < queue.count && index < 256; index++) {
        UIView *view = queue[index];
        if ([NSStringFromClass(view.class) isEqualToString:@"AWEIMMessageAvatarView"] && !view.hidden) {
            state.avatar = view;
            return [view.superview convertPoint:view.center toView:content].x > width * .5;
        }
        if (view == bubble || [view isKindOfClass:UIVisualEffectView.class] || [view isKindOfClass:UIImageView.class]) continue;
        for (UIView *child in view.subviews) { if (queue.count >= 256) break; [queue addObject:child]; }
    }
    return width - CGRectGetMaxX(frame) < CGRectGetMinX(frame);
}

static NSArray<UIView *> *DKChatLiquidBubbleNativeViews(UIView *bubble) {
    AWEIMMessageBubbleGradientView *host = (id)bubble;
    NSMutableArray<UIView *> *result = [NSMutableArray arrayWithCapacity:2];
    UIView *views[] = {
        [host respondsToSelector:@selector(gradientView)] ? [host gradientView] : nil,
        [host respondsToSelector:@selector(userBubbleView)] ? [host userBubbleView] : nil,
    };
    for (NSUInteger index = 0; index < sizeof(views) / sizeof(views[0]); index++) {
        UIView *view = views[index];
        if (![view isKindOfClass:UIView.class] || view == bubble || ![view isDescendantOfView:bubble]) continue;
        [result addObject:view];
    }
    return result;
}

static void DKChatLiquidBubbleHideNative(DKChatLiquidBubbleState *state, UIView *bubble) {
    for (UIView *view in DKChatLiquidBubbleNativeViews(bubble)) {
        if (![state.hiddenViews objectForKey:view] || !view.hidden) [state.hiddenViews setObject:@(view.hidden) forKey:view];
        if (!view.hidden) view.hidden = YES;
    }
    if (bubble.backgroundColor && ![bubble.backgroundColor isEqual:UIColor.clearColor]) state.background = bubble.backgroundColor;
    if (![bubble.backgroundColor isEqual:UIColor.clearColor]) bubble.backgroundColor = UIColor.clearColor;
}

static void DKChatLiquidBubbleSync(UIView *bubble) {
    if (!NSThread.isMainThread || !bubble) return;
    if (!gDKChatLiquidBubbles) gDKChatLiquidBubbles = [NSHashTable weakObjectsHashTable];
    [gDKChatLiquidBubbles addObject:bubble];
    DKChatLiquidBubbleState *state = objc_getAssociatedObject(bubble, &kDKChatLiquidBubbleState);
    if (state.syncing) return;
    NSInteger mode = DKChatLiquidBubbleMode();
    UITableViewCell *cell = DKChatLiquidBubbleCell(bubble);
    if (mode && cell && state.cell != cell) {
        NSHashTable *bubbles = objc_getAssociatedObject(cell,&kDKChatCellBubbles);
        if (!bubbles) {
            bubbles = [NSHashTable weakObjectsHashTable];
            objc_setAssociatedObject(cell,&kDKChatCellBubbles,bubbles,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [bubbles addObject:bubble];
    }
    // The original also styles unattached bubbles as incoming. Integration stays inside message cells.
    if (!mode || !bubble.window || !cell) { DKChatLiquidBubbleRestore(bubble); return; }
    BOOL hiddenByHost = [objc_getAssociatedObject(bubble, &kDKChatLiquidBubbleHiddenByHost) boolValue];
    if (hiddenByHost || bubble.hidden || bubble.alpha < .01 || CGRectGetWidth(bubble.bounds) < 16 || CGRectGetHeight(bubble.bounds) < 16) {
        state.glass.hidden = YES;
        return;
    }
    if (!state) {
        state = [DKChatLiquidBubbleState new];
        state.background = bubble.backgroundColor;
        state.hiddenViews = [NSMapTable weakToStrongObjectsMapTable];
        state.glass = [DKInsGlassView new];
        state.glass.flexSourceView = bubble;
        state.glass.userInteractionEnabled = NO;
        state.glass.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(bubble, &kDKChatLiquidBubbleState, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    state.syncing = YES;
    @try {
        if (state.cell != cell) { state.avatar = nil; state.cell = cell; }
        DKChatLiquidBubbleHideNative(state, bubble);
        DKInsGlassView *glass = state.glass;
        if (bubble.subviews.firstObject != glass) [bubble insertSubview:glass atIndex:0];
        if (glass.hidden) glass.hidden = NO;
        if (!CGRectEqualToRect(glass.frame,bubble.bounds)) glass.frame = bubble.bounds;
        BOOL dark = DKChatDySkinStyle(bubble.window.windowScene.traitCollection.userInterfaceStyle) == UIUserInterfaceStyleDark;
        BOOL outgoing = DKChatLiquidBubbleOutgoing(bubble, cell, state), clear = mode == 1, themed = DKDySkinEnabled();
        CGFloat radius = themed ? DKDySkinRadius(bubble.bounds.size,NO)
            : MIN(18.0, MIN(CGRectGetWidth(bubble.bounds), CGRectGetHeight(bubble.bounds)) * .5);
        if (state.styled && state.dark == dark && state.clear == clear && state.outgoing == outgoing &&
            state.themed == themed && state.radius == radius) return;
        state.styled = YES; state.dark = dark; state.clear = clear; state.outgoing = outgoing;
        state.radius = radius; state.themed = themed;
        [glass configureDark:dark clearStyle:clear cornerRadius:radius highlight:YES];
        glass.effectView.layer.borderWidth = outgoing ? .85 : .55;
        if (themed) {
            glass.effectView.layer.borderColor = DKDySkinRim(dark).CGColor;
            glass.contentView.backgroundColor = outgoing ?
                [UIColor colorWithRed:.23 green:.46 blue:.86 alpha:clear ? .16 : .26] : DKDySkinFill(dark,clear);
            return;
        }
        glass.effectView.layer.borderColor = [UIColor colorWithWhite:dark ? 1 : 0
            alpha:dark ? (outgoing ? .30 : .16) : (outgoing ? .14 : .08)].CGColor;
        CGFloat alpha = dark ? (clear ? (outgoing ? .06 : .04) : (outgoing ? .11 : .07))
                             : (clear ? (outgoing ? .18 : .10) : (outgoing ? .30 : .20));
        glass.contentView.backgroundColor = [UIColor colorWithWhite:dark ? (outgoing ? 1 : 0) : 1 alpha:alpha];
    } @finally { state.syncing = NO; }
}

// Before a native setter, expose the saved native values so its diff checks and partial
// updates see their own state. Afterwards every hidden value is the host's current intent.
static DKChatLiquidBubbleState *DKChatLiquidBubbleBeginNativeUpdate(UIView *bubble) {
    DKChatLiquidBubbleState *state = objc_getAssociatedObject(bubble, &kDKChatLiquidBubbleState);
    if (!state || state.syncing) return nil;
    state.syncing = YES;
    for (UIView *view in state.hiddenViews.keyEnumerator.allObjects) {
        view.hidden = [[state.hiddenViews objectForKey:view] boolValue];
    }
    return state;
}

static void DKChatLiquidBubbleEndNativeUpdate(UIView *bubble, DKChatLiquidBubbleState *state) {
    if (state) {
        for (UIView *view in DKChatLiquidBubbleNativeViews(bubble)) [state.hiddenViews setObject:@(view.hidden) forKey:view];
        state.syncing = NO;
    }
    DKChatLiquidBubbleSync(bubble);
}

void DKChatLiquidBubbleRefresh(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKChatLiquidBubbleRefresh(); }); return; }
    for (UIView *bubble in gDKChatLiquidBubbles.allObjects) DKChatLiquidBubbleSync(bubble);
}

%group DKChatLiquidBubbleHooks
%hook AWEIMMessageBubbleGradientView
- (void)layoutSubviews { %orig; DKChatLiquidBubbleSync(self); }
- (void)didMoveToWindow { %orig; DKChatLiquidBubbleSync(self); }
- (void)setHidden:(BOOL)hidden { %orig; DKChatLiquidBubbleSync(self); }
- (void)setGradientImage:(id)image {
    DKChatLiquidBubbleState *state = DKChatLiquidBubbleBeginNativeUpdate(self);
    @try { %orig; } @finally { DKChatLiquidBubbleEndNativeUpdate(self, state); }
}
- (void)setImageView:(id)view {
    DKChatLiquidBubbleState *state = DKChatLiquidBubbleBeginNativeUpdate(self);
    @try { %orig; } @finally { DKChatLiquidBubbleEndNativeUpdate(self, state); }
}
- (void)setGradientHide:(BOOL)hidden checkDiff:(BOOL)checkDiff {
    DKChatLiquidBubbleState *state = DKChatLiquidBubbleBeginNativeUpdate(self);
    @try { %orig; } @finally { DKChatLiquidBubbleEndNativeUpdate(self, state); }
}
- (void)setBubbleViewHidden:(BOOL)hidden {
    objc_setAssociatedObject(self, &kDKChatLiquidBubbleHiddenByHost, @(hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DKChatLiquidBubbleState *state = DKChatLiquidBubbleBeginNativeUpdate(self);
    @try { %orig; } @finally { DKChatLiquidBubbleEndNativeUpdate(self, state); }
}
%end
%hook AWEIMReusableCommonCell
- (void)prepareForReuse {
    NSHashTable *bubbles = objc_getAssociatedObject(self,&kDKChatCellBubbles);
    for (UIView *bubble in bubbles.allObjects) {
        if ([bubble isDescendantOfView:self]) {
            DKChatLiquidBubbleRestore(bubble);
            objc_setAssociatedObject(bubble, &kDKChatLiquidBubbleHiddenByHost, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    %orig;
    for (UIView *bubble in bubbles.allObjects) {
        if ([bubble isDescendantOfView:self]) DKChatLiquidBubbleRestore(bubble);
    }
}
%end
%end

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    DKSettingsRegister(DKKeyChatLiquidBubble, ^AWESettingItemModel *{
        return DKSettingsWithInfo(DKSettingsOnChange(DKMakeChoice(DKKeyChatLiquidBubble, @"聊天消息液态气泡",
            @[@"关闭", @"清透玻璃", @"模糊玻璃"]), ^{ DKChatLiquidBubbleRefresh(); DKChatDySkinCanvasRefresh(); }),
            @"私聊与群聊的原生消息气泡使用液态玻璃，左右气泡保留不同的边框与底色；旧系统使用仿液态玻璃。关闭恢复原生气泡。");
    });
    Class bubble = NSClassFromString(@"AWEIMMessageBubbleGradientView");
    if (bubble && [bubble isSubclassOfClass:UIView.class]) { %init(DKChatLiquidBubbleHooks); }
}

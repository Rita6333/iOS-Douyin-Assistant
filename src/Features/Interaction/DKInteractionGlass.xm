// DKInteractionGlass.xm — 为视频右侧互动按钮（赞/评/藏/转）与音乐唱片添加液态玻璃圆底。

#import "DKInteractionGlass.h"
#import "DKGlassGuard.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"

#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static char kDKInteractionGlassPillKey;
static char kDKMusicGlassRingKey;
static char kDKGlassAppliedClearKey;
static NSHashTable<AWEElementStackView *> *gDKGlassStacks;
static NSHashTable<AWEFeedVideoButton *> *gDKGlassButtons;
static NSHashTable<AWEMusicCoverButton *> *gDKGlassMusicButtons;

static BOOL DKInteractionGlassEnabled(void) {
    return DKPrefBool(DKKeyInteractionGlass);
}

static BOOL DKInteractionGlassClear(void) {
    return DKPrefBool(DKKeyInteractionGlassClear);
}

static UIVisualEffect *DKMakeInteractionGlassEffect(BOOL clear) {
    if (@available(iOS 26.0, *)) {
        UIGlassEffect *effect = [UIGlassEffect effectWithStyle:clear ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
        if (clear) effect.tintColor = [UIColor colorWithWhite:0.0 alpha:0.22];
        effect.interactive = YES;
        return effect;
    }
    return [UIBlurEffect effectWithStyle:clear ? UIBlurEffectStyleSystemUltraThinMaterialDark : UIBlurEffectStyleSystemThinMaterialDark];
}

static UIView *DKButtonIconView(AWEFeedVideoButton *button, UIView *excluding) {
    if ([button respondsToSelector:@selector(buttonImageView)] && [button.buttonImageView isKindOfClass:UIImageView.class]
        && !CGRectIsEmpty(button.buttonImageView.bounds)) {
        return button.buttonImageView;
    }
    if ([button respondsToSelector:@selector(aweImageView)] && [button.aweImageView isKindOfClass:UIImageView.class]
        && !CGRectIsEmpty(button.aweImageView.bounds)) {
        return button.aweImageView;
    }
    for (UIView *sub in button.subviews) {
        if (sub == excluding || sub.hidden || [sub isKindOfClass:UILabel.class]) continue;
        if ([sub isKindOfClass:UIImageView.class] && !CGRectIsEmpty(sub.bounds)) return sub;
    }
    // 点赞/收藏按钮可能使用 Lottie 动效容器而非 UIImageView
    for (UIView *sub in button.subviews) {
        if (sub == excluding || sub.hidden || [sub isKindOfClass:UILabel.class]) continue;
        CGFloat w = CGRectGetWidth(sub.bounds), h = CGRectGetHeight(sub.bounds);
        if (w >= 18.0 && w <= 64.0 && h >= 18.0 && h <= 64.0) return sub;
    }
    return nil;
}

static void DKApplyGlassEffectIfNeeded(UIVisualEffectView *view, BOOL clear) {
    NSNumber *applied = objc_getAssociatedObject(view, &kDKGlassAppliedClearKey);
    if (applied && applied.boolValue == clear && view.effect != nil) return;
    view.effect = DKMakeInteractionGlassEffect(clear);
    objc_setAssociatedObject(view, &kDKGlassAppliedClearKey, @(clear), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DKApplyButtonGlass(AWEFeedVideoButton *button) {
    if (!button) return;
    if (!gDKGlassButtons) gDKGlassButtons = [NSHashTable weakObjectsHashTable];
    [gDKGlassButtons addObject:button];

    UIVisualEffectView *pill = objc_getAssociatedObject(button, &kDKInteractionGlassPillKey);
    if (!DKInteractionGlassEnabled()) {
        if (pill) {
            [pill removeFromSuperview];
            objc_setAssociatedObject(button, &kDKInteractionGlassPillKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    UIView *iconView = DKButtonIconView(button, pill);
    UIView *container = (iconView && iconView.superview && iconView.superview != button) ? iconView.superview : button;
    if (CGRectIsEmpty(container.bounds)) return;
    button.clipsToBounds = NO;
    container.clipsToBounds = NO;

    BOOL clear = DKInteractionGlassClear();
    if (!pill) {
        pill = [[UIVisualEffectView alloc] initWithEffect:nil];
        pill.userInteractionEnabled = NO;
        pill.clipsToBounds = YES;
        pill.layer.borderWidth = 0.65;
        pill.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.25].CGColor;
        objc_setAssociatedObject(button, &kDKInteractionGlassPillKey, pill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [container insertSubview:pill atIndex:0];
    } else if (pill.superview != container) {
        [container insertSubview:pill atIndex:0];
    } else {
        // 确保保持在图标层之下
        [container sendSubviewToBack:pill];
    }

    DKApplyGlassEffectIfNeeded(pill, clear);

    CGPoint center;
    CGFloat diameter = 44.0;
    if (iconView && !CGRectIsEmpty(iconView.bounds)) {
        CGRect iconInContainer = [iconView convertRect:iconView.bounds toView:container];
        center = CGPointMake(CGRectGetMidX(iconInContainer), CGRectGetMidY(iconInContainer));
        CGFloat iconSide = MAX(CGRectGetWidth(iconInContainer), CGRectGetHeight(iconInContainer));
        diameter = MAX(42.0, MIN(48.0, iconSide + 12.0));
    } else {
        diameter = MAX(40.0, MIN(46.0, CGRectGetWidth(container.bounds) - 4.0));
        center = CGPointMake(CGRectGetMidX(container.bounds), diameter / 2.0 + 2.0);
    }

    pill.bounds = CGRectMake(0, 0, diameter, diameter);
    pill.center = center;
    pill.layer.cornerRadius = diameter / 2.0;
}

static void DKApplyMusicGlassRing(AWEMusicCoverButton *musicButton) {
    if (!musicButton) return;
    if (!gDKGlassMusicButtons) gDKGlassMusicButtons = [NSHashTable weakObjectsHashTable];
    [gDKGlassMusicButtons addObject:musicButton];

    UIVisualEffectView *ring = objc_getAssociatedObject(musicButton, &kDKMusicGlassRingKey);
    if (!DKInteractionGlassEnabled()) {
        if (ring) {
            [ring removeFromSuperview];
            objc_setAssociatedObject(musicButton, &kDKMusicGlassRingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    UIView *host = musicButton.superview ?: musicButton;
    if (CGRectIsEmpty(musicButton.bounds)) return;
    host.clipsToBounds = NO;

    BOOL clear = DKInteractionGlassClear();
    if (!ring) {
        ring = [[UIVisualEffectView alloc] initWithEffect:nil];
        ring.userInteractionEnabled = NO;
        ring.clipsToBounds = YES;
        ring.layer.borderWidth = 0.8;
        ring.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.32].CGColor;
        objc_setAssociatedObject(musicButton, &kDKMusicGlassRingKey, ring, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [host insertSubview:ring atIndex:0];
    } else if (ring.superview != host) {
        [host insertSubview:ring atIndex:0];
    } else {
        [host sendSubviewToBack:ring];
    }

    DKApplyGlassEffectIfNeeded(ring, clear);
    CGRect btnRect = [musicButton convertRect:musicButton.bounds toView:host];
    CGFloat diameter = MAX(CGRectGetWidth(btnRect), CGRectGetHeight(btnRect)) + 8.0;
    ring.bounds = CGRectMake(0, 0, diameter, diameter);
    ring.center = CGPointMake(CGRectGetMidX(btnRect), CGRectGetMidY(btnRect));
    ring.layer.cornerRadius = diameter / 2.0;
}

static void DKCollectClassInTree(UIView *root, Class cls, NSMutableArray *out) {
    if (!root || !cls) return;
    if ([root isKindOfClass:cls]) [out addObject:root];
    for (UIView *sub in root.subviews) DKCollectClassInTree(sub, cls, out);
}

void DKInteractionGlassApplyStack(AWEElementStackView *stack) {
    if (!stack || !DKPlayInteractionControllerForView(stack)) return;
    BOOL isRight = [stack.accessibilityLabel isEqualToString:@"right"];
    if (!isRight) {
        NSMutableArray *check = [NSMutableArray array];
        DKCollectClassInTree(stack, %c(AWEFeedVideoButton), check);
        if (check.count < 2) return;
    }
    if (!gDKGlassStacks) gDKGlassStacks = [NSHashTable weakObjectsHashTable];
    [gDKGlassStacks addObject:stack];

    NSMutableArray *buttons = [NSMutableArray array];
    DKCollectClassInTree(stack, %c(AWEFeedVideoButton), buttons);
    for (AWEFeedVideoButton *btn in buttons) DKApplyButtonGlass(btn);

    NSMutableArray *musics = [NSMutableArray array];
    DKCollectClassInTree(stack, %c(AWEMusicCoverButton), musics);
    for (AWEMusicCoverButton *m in musics) DKApplyMusicGlassRing(m);
}

void DKInteractionGlassRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKInteractionGlassRefresh(); });
        return;
    }
    for (AWEElementStackView *stack in gDKGlassStacks.allObjects) {
        DKInteractionGlassApplyStack(stack);
    }
    for (AWEFeedVideoButton *btn in gDKGlassButtons.allObjects) {
        DKApplyButtonGlass(btn);
    }
    for (AWEMusicCoverButton *m in gDKGlassMusicButtons.allObjects) {
        DKApplyMusicGlassRing(m);
    }
}

%hook AWEFeedVideoButton

- (void)layoutSubviews {
    %orig;
    if (DKPlayInteractionControllerForView(self)) {
        DKApplyButtonGlass(self);
    }
}

%end

%hook AWEMusicCoverButton

- (void)layoutSubviews {
    %orig;
    if (DKPlayInteractionControllerForView(self)) {
        DKApplyMusicGlassRing(self);
    }
}

%end

%ctor {
    DKSettingsRegister(DKKeyInteractionGlass, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKSettingsWithInfo(
            DKMakeGlassChoice(DKKeyInteractionGlass, DKKeyInteractionGlassClear, @"互动按钮玻璃圆底", ^{
                DKInteractionGlassRefresh();
            }),
            @"为视频右侧点赞、评论、收藏、分享及音乐唱片添加圆形玻璃底座（iOS 26+ 使用真实液态玻璃，低版本自动适配磨砂）。");
        return item;
    });
    %init;
}

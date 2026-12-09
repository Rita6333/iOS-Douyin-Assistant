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
static NSHashTable<AWEElementStackView *> *gDKGlassStacks;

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

static UIImageView *DKButtonIconView(AWEFeedVideoButton *button) {
    if ([button respondsToSelector:@selector(buttonImageView)] && [button.buttonImageView isKindOfClass:UIImageView.class]) {
        return button.buttonImageView;
    }
    if ([button respondsToSelector:@selector(aweImageView)] && [button.aweImageView isKindOfClass:UIImageView.class]) {
        return button.aweImageView;
    }
    for (UIView *sub in button.subviews) {
        if ([sub isKindOfClass:UIImageView.class]) return (UIImageView *)sub;
    }
    return nil;
}

static void DKApplyButtonGlass(AWEFeedVideoButton *button) {
    if (!button) return;
    UIVisualEffectView *pill = objc_getAssociatedObject(button, &kDKInteractionGlassPillKey);
    if (!DKInteractionGlassEnabled()) {
        if (pill) {
            [pill removeFromSuperview];
            objc_setAssociatedObject(button, &kDKInteractionGlassPillKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    UIImageView *iconView = DKButtonIconView(button);
    UIView *container = (iconView && iconView.superview && iconView.superview != button) ? iconView.superview : button;
    if (CGRectIsEmpty(container.bounds)) return;

    if (!pill) {
        pill = [[UIVisualEffectView alloc] initWithEffect:DKMakeInteractionGlassEffect(DKInteractionGlassClear())];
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

    pill.effect = DKMakeInteractionGlassEffect(DKInteractionGlassClear());

    CGPoint center;
    CGFloat diameter = 44.0;
    if (iconView && !CGRectIsEmpty(iconView.bounds)) {
        CGRect iconInContainer = [iconView convertRect:iconView.bounds toView:container];
        center = CGPointMake(CGRectGetMidX(iconInContainer), CGRectGetMidY(iconInContainer));
        CGFloat iconSide = MAX(CGRectGetWidth(iconInContainer), CGRectGetHeight(iconInContainer));
        diameter = MAX(42.0, MIN(48.0, iconSide + 12.0));
    } else {
        diameter = MIN(44.0, CGRectGetWidth(container.bounds) - 4.0);
        center = CGPointMake(CGRectGetMidX(container.bounds), diameter / 2.0 + 2.0);
    }

    pill.bounds = CGRectMake(0, 0, diameter, diameter);
    pill.center = center;
    pill.layer.cornerRadius = diameter / 2.0;
}

static void DKApplyMusicGlassRing(AWEMusicCoverButton *musicButton) {
    if (!musicButton) return;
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

    if (!ring) {
        ring = [[UIVisualEffectView alloc] initWithEffect:DKMakeInteractionGlassEffect(DKInteractionGlassClear())];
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

    ring.effect = DKMakeInteractionGlassEffect(DKInteractionGlassClear());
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
}

%hook AWEFeedVideoButton

- (void)layoutSubviews {
    %orig;
    if (DKInteractionGlassEnabled() && DKPlayInteractionControllerForView(self)) {
        DKApplyButtonGlass(self);
    }
}

%end

%hook AWEMusicCoverButton

- (void)layoutSubviews {
    %orig;
    if (DKInteractionGlassEnabled() && DKPlayInteractionControllerForView(self)) {
        DKApplyMusicGlassRing(self);
    }
}

%end

%ctor {
    %init;
    DKSettingsRegister(DKKeyInteractionGlass, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKSettingsWithInfo(
            DKMakeGlassChoice(DKKeyInteractionGlass, DKKeyInteractionGlassClear, @"互动按钮玻璃圆底", ^{
                DKInteractionGlassRefresh();
            }),
            @"为视频右侧点赞、评论、收藏、分享及音乐唱片添加圆形玻璃底座（iOS 26+ 使用真实液态玻璃，低版本自动适配磨砂）。");
        return item;
    });
}

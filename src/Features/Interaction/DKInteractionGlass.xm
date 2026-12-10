// DKInteractionGlass.xm — 为视频右侧互动按钮（赞/评/藏/转）与音乐唱片添加液态玻璃圆底。

#import "DKInteractionGlass.h"
#import "DKGlassGuard.h"
#import "DKInteractionIconRules.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"

#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static char kDKInteractionGlassPillKey;
static char kDKInteractionGlassClipsKey;
static char kDKMusicGlassRingKey;
static char kDKGlassAppliedClearKey;
static char kDKGlassRegisteredButtonKey;
static char kDKGlassRegisteredMusicKey;
static void DKCollectClassInTree(UIView *root, Class cls, NSMutableArray *out);
static NSHashTable<AWEElementStackView *> *gDKGlassStacks;
static NSHashTable<AWEFeedVideoButton *> *gDKGlassButtons;
static NSHashTable<AWEMusicCoverButton *> *gDKGlassMusicButtons;
static const CGFloat kDKGlassIconPadding = 7.0;
static const CGFloat kDKGlassLabelGap = 2.0;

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

static UILabel *DKButtonCountLabel(AWEFeedVideoButton *button) {
    if ([button respondsToSelector:@selector(label)] && [button.label isKindOfClass:UILabel.class]) {
        return button.label;
    }
    if ([button respondsToSelector:@selector(buttonLabel)] && [button.buttonLabel isKindOfClass:UILabel.class]) {
        return button.buttonLabel;
    }
    for (UIView *sub in button.subviews) {
        if ([sub isKindOfClass:UILabel.class] && !sub.hidden) return (UILabel *)sub;
    }
    return nil;
}

static BOOL DKIsCoreInteractionButton(AWEFeedVideoButton *button) {
    if (!button || CGRectIsEmpty(button.bounds)) return NO;
    NSString *name = [button respondsToSelector:@selector(imageNameString)] ? button.imageNameString : @"";
    if (DKInteractionIconSlotForName(name) != DKInteractionIconUnknown) return YES;
    // 排除位于作者头像上方的辅助按钮（例如 "..." 更多按钮）
    Class stackCls = NSClassFromString(@"AWEElementStackView");
    Class avatarCls = NSClassFromString(@"AWEPlayInteractionUserProfileContainerView");
    AWEElementStackView *stack = nil;
    for (UIView *p = button.superview; p; p = p.superview) {
        if (stackCls && [p isKindOfClass:stackCls]) {
            stack = (AWEElementStackView *)p;
            break;
        }
    }
    if (stack && avatarCls) {
        NSMutableArray<UIView *> *avatars = [NSMutableArray array];
        DKCollectClassInTree(stack, avatarCls, avatars);
        UIView *avatar = avatars.firstObject;
        if (avatar && !avatar.hidden && !CGRectIsEmpty(avatar.bounds)) {
            CGRect avRect = [avatar convertRect:avatar.bounds toView:stack];
            CGRect btnRect = [button convertRect:button.bounds toView:stack];
            if (CGRectGetMidY(btnRect) < CGRectGetMidY(avRect)) return NO;
        }
    }
    // 仅对标准尺寸互动按钮（赞/评/藏/转）生效，跳过无数字的小型功能按钮
    if (DKButtonCountLabel(button)) return YES;
    if ([name containsString:@"like"] || [name containsString:@"digg"] ||
        [name containsString:@"comment"] || [name containsString:@"favorite"] ||
        [name containsString:@"collect"] || [name containsString:@"star"] ||
        [name containsString:@"share"] || [name containsString:@"Share"]) {
        return YES;
    }
    return CGRectGetHeight(button.bounds) >= 48.0;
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
        if (w >= 18.0 && w <= 56.0 && h >= 18.0 && h <= 56.0) return sub;
    }
    return nil;
}

static void DKApplyGlassEffectIfNeeded(UIVisualEffectView *view, BOOL clear) {
    NSNumber *applied = objc_getAssociatedObject(view, &kDKGlassAppliedClearKey);
    if (applied && applied.boolValue == clear && view.effect != nil) return;
    view.effect = DKMakeInteractionGlassEffect(clear);
    objc_setAssociatedObject(view, &kDKGlassAppliedClearKey, @(clear), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 以整颗按钮的宽度和图标的长边定直径，再给下方实际绘制的数字让出空间。
// 使用按钮自身坐标，互动行的用户缩放会同时作用于图标和玻璃。
static CGRect DKButtonGlassFrame(AWEFeedVideoButton *button, UIView *icon) {
    CGRect bounds = button.bounds;
    CGRect iconRect = icon ? [icon convertRect:icon.bounds toView:button] : CGRectZero;
    CGFloat iconSide = MAX(CGRectGetWidth(iconRect), CGRectGetHeight(iconRect));
    CGFloat diameter = MIN(60.0, MAX(48.0, MAX(CGRectGetWidth(bounds), iconSide + 2.0 * kDKGlassIconPadding)));
    CGFloat overflow = button.clipsToBounds ? 0.0 : kDKGlassIconPadding;
    CGFloat top = CGRectGetMinY(bounds) - overflow;
    CGFloat bottom = CGRectGetMaxY(bounds) + overflow;
    UILabel *count = DKButtonCountLabel(button);
    if (count && !count.hidden && count.alpha > 0.01 && !CGRectIsEmpty(count.bounds)) {
        CGRect text = [count textRectForBounds:count.bounds limitedToNumberOfLines:count.numberOfLines];
        if (!CGRectIsEmpty(text) && (count.text.length || count.attributedText.length)) {
            bottom = MIN(bottom, CGRectGetMinY([count convertRect:text toView:button]) - kDKGlassLabelGap);
        }
    }
    diameter = MIN(diameter, MIN(bottom - top, CGRectGetWidth(bounds) + 2.0 * overflow));
    if (diameter <= 0.0) return CGRectZero;
    CGFloat x = CGRectIsEmpty(iconRect) ? CGRectGetMidX(bounds) : CGRectGetMidX(iconRect);
    CGFloat y = CGRectIsEmpty(iconRect) ? CGRectGetMinY(bounds) + diameter * 0.5 : CGRectGetMidY(iconRect);
    return CGRectMake(MIN(MAX(x - diameter * 0.5, CGRectGetMinX(bounds) - overflow),
                          CGRectGetMaxX(bounds) + overflow - diameter),
                      MIN(MAX(y - diameter * 0.5, top), bottom - diameter), diameter, diameter);
}

static void DKSetGlassCircleFrame(UIVisualEffectView *glass, CGRect frame) {
    if (!CGRectEqualToRect(glass.frame, frame)) glass.frame = frame;
    if (@available(iOS 26.0, *)) return; // 系统胶囊随 bounds 更新圆角。
    CGFloat radius = CGRectGetWidth(frame) * 0.5;
    if (glass.layer.cornerRadius != radius) glass.layer.cornerRadius = radius;
}

static void DKApplyButtonGlass(AWEFeedVideoButton *button) {
    if (!button) return;
    UIVisualEffectView *pill = objc_getAssociatedObject(button, &kDKInteractionGlassPillKey);
    if (!objc_getAssociatedObject(button, &kDKGlassRegisteredButtonKey)) {
        if (!gDKGlassButtons) gDKGlassButtons = [NSHashTable weakObjectsHashTable];
        [gDKGlassButtons addObject:button];
        objc_setAssociatedObject(button, &kDKGlassRegisteredButtonKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!DKInteractionGlassEnabled() || !DKIsCoreInteractionButton(button)) {
        if (pill) {
            [pill removeFromSuperview];
            objc_setAssociatedObject(button, &kDKInteractionGlassPillKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        NSNumber *clips = objc_getAssociatedObject(button, &kDKInteractionGlassClipsKey);
        if (clips) {
            objc_setAssociatedObject(button, &kDKInteractionGlassClipsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            button.clipsToBounds = clips.boolValue;
        }
        return;
    }

    UIView *iconView = DKButtonIconView(button, pill);
    if (!objc_getAssociatedObject(button, &kDKInteractionGlassClipsKey)) {
        objc_setAssociatedObject(button, &kDKInteractionGlassClipsKey, @(button.clipsToBounds), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (button.clipsToBounds) button.clipsToBounds = NO;
    BOOL clear = DKInteractionGlassClear();
    if (!pill) {
        pill = [[UIVisualEffectView alloc] initWithEffect:nil];
        pill.userInteractionEnabled = NO;
        pill.clipsToBounds = YES;
        if (@available(iOS 26.0, *)) {
            // iOS 26 原生 UIGlassEffect 自带真实玻璃高光轮廓，不叠人工白线框
            pill.cornerConfiguration = [UICornerConfiguration capsuleConfiguration];
        } else {
            pill.layer.borderWidth = 0.5;
            pill.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
        }
        objc_setAssociatedObject(button, &kDKInteractionGlassPillKey, pill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (button.subviews.firstObject != pill) [button insertSubview:pill atIndex:0];
    DKApplyGlassEffectIfNeeded(pill, clear);
    DKSetGlassCircleFrame(pill, DKButtonGlassFrame(button, iconView));
    BOOL hidden = DKPrefDisplayMode(DKKeyInteractionDisplay) != DKDisplayModeShow;
    if (pill.hidden != hidden) pill.hidden = hidden;
}

static void DKApplyMusicGlassRing(AWEMusicCoverButton *musicButton) {
    if (!musicButton) return;
    UIVisualEffectView *ring = objc_getAssociatedObject(musicButton, &kDKMusicGlassRingKey);
    if (!objc_getAssociatedObject(musicButton, &kDKGlassRegisteredMusicKey)) {
        if (!gDKGlassMusicButtons) gDKGlassMusicButtons = [NSHashTable weakObjectsHashTable];
        [gDKGlassMusicButtons addObject:musicButton];
        objc_setAssociatedObject(musicButton, &kDKGlassRegisteredMusicKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!DKInteractionGlassEnabled()) {
        if (ring) {
            [ring removeFromSuperview];
            objc_setAssociatedObject(musicButton, &kDKMusicGlassRingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    UIView *host = musicButton.superview ?: musicButton;
    if (CGRectIsEmpty(musicButton.bounds)) return;
    if (host.clipsToBounds) host.clipsToBounds = NO;

    BOOL clear = DKInteractionGlassClear();
    if (!ring) {
        ring = [[UIVisualEffectView alloc] initWithEffect:nil];
        ring.userInteractionEnabled = NO;
        ring.clipsToBounds = YES;
        if (@available(iOS 26.0, *)) {
            ring.cornerConfiguration = [UICornerConfiguration capsuleConfiguration];
        } else {
            ring.layer.borderWidth = 0.5;
            ring.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.20].CGColor;
        }
        objc_setAssociatedObject(musicButton, &kDKMusicGlassRingKey, ring, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [host insertSubview:ring atIndex:0];
    } else if (ring.superview != host) {
        [host insertSubview:ring atIndex:0];
    } else if (host.subviews.firstObject != ring) {
        [host sendSubviewToBack:ring];
    }

    DKApplyGlassEffectIfNeeded(ring, clear);
    CGRect btnRect = [musicButton convertRect:musicButton.bounds toView:host];
    CGFloat diameter = MAX(CGRectGetWidth(btnRect), CGRectGetHeight(btnRect)) + 2.0 * kDKGlassIconPadding;
    DKSetGlassCircleFrame(ring, CGRectMake(CGRectGetMidX(btnRect) - diameter * 0.5,
                                           CGRectGetMidY(btnRect) - diameter * 0.5,
                                           diameter, diameter));
}

static void DKCollectClassInTree(UIView *root, Class cls, NSMutableArray *out) {
    if (!root || !cls) return;
    if ([root isKindOfClass:cls]) [out addObject:root];
    for (UIView *sub in root.subviews) DKCollectClassInTree(sub, cls, out);
}

static void DKCollectInteractionViews(UIView *root, Class buttonClass, Class musicClass, NSMutableArray *buttons, NSMutableArray *musics) {
    if ([root isKindOfClass:buttonClass]) [buttons addObject:root];
    if ([root isKindOfClass:musicClass]) [musics addObject:root];
    for (UIView *sub in root.subviews) DKCollectInteractionViews(sub, buttonClass, musicClass, buttons, musics);
}

void DKInteractionGlassApplyStack(AWEElementStackView *stack) {
    if (!DKInteractionGlassEnabled() || !stack || !DKPlayInteractionControllerForView(stack)) return;
    NSMutableArray *buttons = [NSMutableArray array];
    NSMutableArray *musics = [NSMutableArray array];
    DKCollectInteractionViews(stack, %c(AWEFeedVideoButton), %c(AWEMusicCoverButton), buttons, musics);
    BOOL isRight = [stack.accessibilityLabel isEqualToString:@"right"];
    if (!isRight && buttons.count < 2) return;
    if (!gDKGlassStacks) gDKGlassStacks = [NSHashTable weakObjectsHashTable];
    [gDKGlassStacks addObject:stack];

    for (AWEFeedVideoButton *btn in buttons) DKApplyButtonGlass(btn);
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

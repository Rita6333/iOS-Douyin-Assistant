#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
// DKInteractionGlass.xm — 为视频右侧互动按钮（赞/评/藏/转）与音乐唱片添加液态玻璃圆底。

#import "DKInteractionGlass.h"
#import "DKInteractionRailGeometry.h"
#import "DKDySkinTheme.h"
#import "DKGlassGuard.h"
#import "DKImageOpaque.h"
#import "DKInteractionIconRules.h"
#import "DKKeys.h"
#import "DKRuntimeLog.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"

#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <objc/runtime.h>

static char kDKInteractionGlassPillKey;
static char kDKInteractionRailKey;
static char kDKInteractionGlassClipsKey;
static char kDKMusicGlassRingKey;
static char kDKGlassAppliedClearKey;
static char kDKGlassRegisteredButtonKey;
static char kDKGlassRegisteredMusicKey;
static char kDKCountInkKey;
static char kDKMusicHostClippingKey;
static void DKCollectClassInTree(UIView *root, Class cls, NSMutableArray *out);
static NSHashTable<AWEElementStackView *> *gDKGlassStacks;
static NSHashTable<AWEFeedVideoButton *> *gDKGlassButtons;
static NSHashTable<AWEMusicCoverButton *> *gDKGlassMusicButtons;
static const CGFloat kDKGlassIconPadding = 7.0;
static const CGFloat kDKGlassLabelGap = 2.0;

@interface DKGlassCountInk : NSObject
@property (nonatomic, copy) NSAttributedString *text;
@property (nonatomic, strong) UIFont *font;
@property (nonatomic) CGSize size;
@property (nonatomic) BOOL plain;
@property (nonatomic) CGFloat topInset;
@end
@implementation DKGlassCountInk
@end

// 圆环仍挂在图标父视图以允许外溢；绑定对象随按钮销毁时负责摘除兄弟圆环。
@interface DKMusicHostClipping : NSObject
@property (nonatomic) BOOL original;
@property (nonatomic) NSUInteger users;
@end
@implementation DKMusicHostClipping
@end

@interface DKMusicRingBinding : NSObject
@property (nonatomic, weak) UIView *host;
@property (nonatomic, strong) UIVisualEffectView *ring;
- (void)detach;
- (void)attachToHost:(UIView *)host;
@end

@implementation DKMusicRingBinding
- (void)detach {
    UIView *host = self.host;
    if (self.ring.superview == self.host) [self.ring removeFromSuperview];
    DKMusicHostClipping *clipping = objc_getAssociatedObject(host, &kDKMusicHostClippingKey);
    if (clipping.users > 0 && --clipping.users == 0) {
        if (host.clipsToBounds != clipping.original) host.clipsToBounds = clipping.original;
        objc_setAssociatedObject(host, &kDKMusicHostClippingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    self.host = nil;
}
- (void)attachToHost:(UIView *)host {
    if (self.host == host) return;
    [self detach];
    DKMusicHostClipping *clipping = objc_getAssociatedObject(host, &kDKMusicHostClippingKey);
    if (!clipping) {
        clipping = [DKMusicHostClipping new];
        clipping.original = host.clipsToBounds;
        objc_setAssociatedObject(host, &kDKMusicHostClippingKey, clipping, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    clipping.users++;
    if (host.clipsToBounds) host.clipsToBounds = NO;
    self.host = host;
}
- (void)dealloc { [self detach]; }
@end

static BOOL DKInteractionGlassEnabled(void) {
    return DKPrefBool(DKKeyInteractionGlass);
}

static BOOL DKInteractionGlassClear(void) {
    return DKPrefBool(DKKeyInteractionGlassClear);
}

static UIVisualEffect *DKMakeInteractionGlassEffect(BOOL clear, BOOL themed) {
    if (@available(iOS 26.0, *)) {
        UIGlassEffect *effect = [UIGlassEffect effectWithStyle:clear ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
        if (themed) effect.tintColor = DKDySkinFill(YES, clear);
        else if (clear) effect.tintColor = [UIColor colorWithWhite:0.0 alpha:0.22];
        effect.interactive = !themed;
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

static BOOL DKButtonHasImageView(AWEFeedVideoButton *button, UIImageView *view) {
    return [view isKindOfClass:UIImageView.class] && !view.hidden && !CGRectIsEmpty(view.bounds)
        && [view isDescendantOfView:button] && (view.image || (view.highlighted && view.highlightedImage));
}

static UIView *DKButtonIconView(AWEFeedVideoButton *button, UIView *excluding) {
    UIImageView *image = [button respondsToSelector:@selector(buttonImageView)] ? button.buttonImageView : nil;
    if (DKButtonHasImageView(button, image)) return image;
    image = [button respondsToSelector:@selector(aweImageView)] ? button.aweImageView : nil;
    if (DKButtonHasImageView(button, image)) return image;
    if (button.currentImage && DKButtonHasImageView(button, button.imageView)) return button.imageView;
    for (UIView *sub in button.subviews) {
        if (sub == excluding || sub.hidden || [sub isKindOfClass:UILabel.class]
            || [sub isKindOfClass:UIVisualEffectView.class]) continue;
        if (DKButtonHasImageView(button, (UIImageView *)sub)) return sub;
    }
    // 点赞/收藏按钮可能使用 Lottie 动效容器而非 UIImageView
    for (UIView *sub in button.subviews) {
        if (sub == excluding || sub.hidden || [sub isKindOfClass:UILabel.class]
            || [sub isKindOfClass:UIVisualEffectView.class]) continue;
        CGFloat w = CGRectGetWidth(sub.bounds), h = CGRectGetHeight(sub.bounds);
        if (w >= 18.0 && w <= 56.0 && h >= 18.0 && h <= 56.0) return sub;
    }
    return nil;
}

static void DKApplyGlassEffectIfNeeded(UIVisualEffectView *view, BOOL clear, CGFloat legacyBorderAlpha) {
    BOOL themed = DKDySkinEnabled();
    NSInteger signature = (themed ? 2 : 0) | (clear ? 1 : 0);
    NSNumber *applied = objc_getAssociatedObject(view, &kDKGlassAppliedClearKey);
    if (applied && applied.integerValue == signature && view.effect != nil) return;
    view.effect = DKMakeInteractionGlassEffect(clear, themed);
    if (themed) {
        view.layer.borderWidth = .75;
        view.layer.borderColor = DKDySkinRim(YES).CGColor;
    } else if (@available(iOS 26.0, *)) {
        view.layer.borderWidth = 0;
        view.layer.borderColor = NULL;
    } else {
        view.layer.borderWidth = .5;
        view.layer.borderColor = [UIColor colorWithWhite:1 alpha:legacyBorderAlpha].CGColor;
    }
    objc_setAssociatedObject(view, &kDKGlassAppliedClearKey, @(signature), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// textRect 包含行首留白。只在计数、字体或排版尺寸变化时量一次字形墨迹，
// 避免把整行的 ascender 留白也从玻璃直径中扣除。
static CGFloat DKCountInkInset(UILabel *label, CGRect textRect) {
    if (CGRectIsEmpty(textRect) || !isfinite(textRect.size.width) || !isfinite(textRect.size.height)
        || CGRectGetWidth(textRect) > 160 || CGRectGetHeight(textRect) > 48) return 0;
    DKGlassCountInk *cache = objc_getAssociatedObject(label, &kDKCountInkKey);
    NSAttributedString *text = label.attributedText;
    if (cache && cache.plain == (text == nil) && CGSizeEqualToSize(cache.size, textRect.size) && [cache.font isEqual:label.font]
        && (text ? [cache.text isEqualToAttributedString:text] : [cache.text.string isEqualToString:label.text])) {
        return cache.topInset;
    }
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.preferredFormat;
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:textRect.size format:format];
    UIImage *sample = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextTranslateCTM(context.CGContext, -textRect.origin.x, -textRect.origin.y);
        [label drawTextInRect:textRect];
    }];
    CGRect ink = DKImageOpaquePixelRect(sample);
    if (!cache) {
        cache = [DKGlassCountInk new];
        objc_setAssociatedObject(label, &kDKCountInkKey, cache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    cache.plain = text == nil;
    cache.text = text ?: [[NSAttributedString alloc] initWithString:label.text ?: @""];
    cache.font = label.font;
    cache.size = textRect.size;
    cache.topInset = CGRectIsEmpty(ink) ? 0.0 : CGRectGetMinY(ink) / sample.scale;
    return cache.topInset;
}

// 圆心跟随实际图形，直径沿用原按钮宽度与留白。允许溢出时仅需避开正在显示的计数。
static CGRect DKButtonGlassFrame(AWEFeedVideoButton *button, UIView *icon) {
    CGRect bounds = button.bounds;
    CGRect artwork = icon.bounds;
    if ([icon isKindOfClass:UIImageView.class]) {
        CGRect visible = DKImageOpaqueVisibleRect((UIImageView *)icon);
        if (!CGRectIsEmpty(visible)) artwork = visible;
    }
    CGRect iconRect = icon ? [icon convertRect:artwork toView:button] : CGRectZero;
    CGFloat iconSide = MAX(CGRectGetWidth(iconRect), CGRectGetHeight(iconRect));
    CGFloat diameter = MIN(60.0, MAX(48.0, MAX(CGRectGetWidth(bounds), iconSide + 2.0 * kDKGlassIconPadding)));
    CGFloat cx = CGRectIsEmpty(iconRect) ? CGRectGetMidX(bounds) : CGRectGetMidX(iconRect);
    CGFloat cy = CGRectIsEmpty(iconRect) ? CGRectGetMinY(bounds) + MIN(diameter, CGRectGetWidth(bounds)) * 0.5 : CGRectGetMidY(iconRect);
    CGFloat radius = diameter * 0.5;
    UILabel *count = DKButtonCountLabel(button);
    if (count && !count.hidden && count.alpha > 0.01 && !CGRectIsEmpty(count.bounds)) {
        CGRect text = [count textRectForBounds:count.bounds limitedToNumberOfLines:count.numberOfLines];
        if (!CGRectIsEmpty(text) && (count.text.length || count.attributedText.length)) {
            CGFloat inset = DKCountInkInset(count, text);
            text.origin.y += inset;
            text.size.height -= inset;
            CGFloat inkTop = CGRectGetMinY([count convertRect:text toView:button]);
            radius = MIN(radius, inkTop - kDKGlassLabelGap - cy);
        }
    }
    if (button.clipsToBounds) {
        radius = MIN(radius, MIN(cy - CGRectGetMinY(bounds), CGRectGetMaxY(bounds) - cy));
        radius = MIN(radius, MIN(cx - CGRectGetMinX(bounds), CGRectGetMaxX(bounds) - cx));
    }
    if (radius <= 0.0) return CGRectZero;
    return CGRectMake(cx - radius, cy - radius, 2.0 * radius, 2.0 * radius);
}

static void DKSetGlassCircleFrame(UIVisualEffectView *glass, CGRect frame) {
    if (!isfinite(frame.origin.x) || !isfinite(frame.origin.y) || !isfinite(frame.size.width) || !isfinite(frame.size.height)) {
        DKRuntimeLogEventThrottled(@"interaction_glass", @"invalid_geometry", @{}, 10.0);
        return;
    }
    if (!CGRectEqualToRect(glass.frame, frame)) glass.frame = frame;
    if (@available(iOS 26.0, *)) return; // 系统胶囊随 bounds 更新圆角。
    CGFloat radius = CGRectGetWidth(frame) * 0.5;
    if (glass.layer.cornerRadius != radius) glass.layer.cornerRadius = radius;
}

void DKInteractionGlassSyncButtonFrame(AWEFeedVideoButton *button) {
    if (!NSThread.isMainThread) return;
    UIVisualEffectView *pill = objc_getAssociatedObject(button, &kDKInteractionGlassPillKey);
    if (pill) DKSetGlassCircleFrame(pill, DKButtonGlassFrame(button, DKButtonIconView(button, pill)));
}

static void DKApplyButtonGlass(AWEFeedVideoButton *button) {
    if (!button) return;
    UIVisualEffectView *pill = objc_getAssociatedObject(button, &kDKInteractionGlassPillKey);
    if (!objc_getAssociatedObject(button, &kDKGlassRegisteredButtonKey)) {
        if (!gDKGlassButtons) gDKGlassButtons = [NSHashTable weakObjectsHashTable];
        [gDKGlassButtons addObject:button];
        objc_setAssociatedObject(button, &kDKGlassRegisteredButtonKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIVisualEffectView *plate = objc_getAssociatedObject(button, &kDKInteractionRailKey);
    BOOL grouped = plate.superview && [button isDescendantOfView:plate.superview];
    if (!grouped && plate) objc_setAssociatedObject(button, &kDKInteractionRailKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (grouped || !DKInteractionGlassEnabled() || !DKIsCoreInteractionButton(button)) {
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
        }
        objc_setAssociatedObject(button, &kDKInteractionGlassPillKey, pill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (button.subviews.firstObject != pill) [button insertSubview:pill atIndex:0];
    DKApplyGlassEffectIfNeeded(pill, clear, .18);
    DKInteractionGlassSyncButtonFrame(button);
    BOOL hidden = DKPrefDisplayMode(DKKeyInteractionDisplay) != DKDisplayModeShow;
    if (pill.hidden != hidden) pill.hidden = hidden;
}

static void DKApplyMusicGlassRing(AWEMusicCoverButton *musicButton) {
    if (!musicButton) return;
    DKMusicRingBinding *binding = objc_getAssociatedObject(musicButton, &kDKMusicGlassRingKey);
    UIVisualEffectView *ring = binding.ring;
    if (!objc_getAssociatedObject(musicButton, &kDKGlassRegisteredMusicKey)) {
        if (!gDKGlassMusicButtons) gDKGlassMusicButtons = [NSHashTable weakObjectsHashTable];
        [gDKGlassMusicButtons addObject:musicButton];
        objc_setAssociatedObject(musicButton, &kDKGlassRegisteredMusicKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!DKInteractionGlassEnabled() || !musicButton.superview || !musicButton.window || !DKPlayInteractionControllerForView(musicButton)) {
        if (binding) {
            [binding detach];
            objc_setAssociatedObject(musicButton, &kDKMusicGlassRingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    UIView *host = musicButton.superview;
    if (CGRectIsEmpty(musicButton.bounds)) return;

    BOOL clear = DKInteractionGlassClear();
    if (!ring) {
        ring = [[UIVisualEffectView alloc] initWithEffect:nil];
        ring.userInteractionEnabled = NO;
        ring.clipsToBounds = YES;
        if (@available(iOS 26.0, *)) {
            ring.cornerConfiguration = [UICornerConfiguration capsuleConfiguration];
        }
        binding = [DKMusicRingBinding new];
        binding.ring = ring;
        [binding attachToHost:host];
        objc_setAssociatedObject(musicButton, &kDKMusicGlassRingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [host insertSubview:ring atIndex:0];
    } else if (ring.superview != host) {
        [binding attachToHost:host];
        [host insertSubview:ring atIndex:0];
    } else if (host.subviews.firstObject != ring) {
        [host sendSubviewToBack:ring];
    }

    DKApplyGlassEffectIfNeeded(ring, clear, .20);
    CGRect btnRect = [musicButton convertRect:musicButton.bounds toView:host];
    if (!isfinite(btnRect.origin.x) || !isfinite(btnRect.origin.y) || !isfinite(btnRect.size.width) || !isfinite(btnRect.size.height)) return;
    CGFloat diameter = MAX(CGRectGetWidth(btnRect), CGRectGetHeight(btnRect)) + 2.0 * kDKGlassIconPadding;
    DKSetGlassCircleFrame(ring, CGRectMake(CGRectGetMidX(btnRect) - diameter * 0.5,
                                           CGRectGetMidY(btnRect) - diameter * 0.5,
                                           diameter, diameter));
}

static void DKCollectClassInTree(UIView *root, Class cls, NSMutableArray *out) {
    if (!root || !cls || [root isKindOfClass:UIVisualEffectView.class]) return;
    if ([root isKindOfClass:cls]) [out addObject:root];
    for (UIView *sub in root.subviews) DKCollectClassInTree(sub, cls, out);
}

static void DKCollectInteractionViews(UIView *root, Class buttonClass, Class musicClass, NSMutableArray *buttons, NSMutableArray *musics) {
    if ([root isKindOfClass:UIVisualEffectView.class]) return;
    if ([root isKindOfClass:buttonClass]) [buttons addObject:root];
    if ([root isKindOfClass:musicClass]) [musics addObject:root];
    for (UIView *sub in root.subviews) DKCollectInteractionViews(sub, buttonClass, musicClass, buttons, musics);
}

static void DKRemoveInteractionRail(AWEElementStackView *stack) {
    UIVisualEffectView *plate = objc_getAssociatedObject(stack, &kDKInteractionRailKey);
    if (!plate) return;
    [plate removeFromSuperview];
    objc_setAssociatedObject(stack, &kDKInteractionRailKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// One non-arranged background follows the native actions. The stack still
// owns layout, icon replacement, long presses, animated counts and hit areas.
static void DKApplyInteractionRail(AWEElementStackView *stack, NSArray<AWEFeedVideoButton *> *buttons) {
    if (!DKDySkinEnabled() || !stack.window || DKPrefDisplayMode(DKKeyInteractionDisplay) != DKDisplayModeShow) {
        DKRemoveInteractionRail(stack);
        return;
    }
    DKInteractionRailRect frames[8];
    NSUInteger count = 0;
    for (AWEFeedVideoButton *button in buttons) {
        if (!DKIsCoreInteractionButton(button)) continue;
        BOOL visible = YES;
        for (UIView *node = button; node && node != stack; node = node.superview) {
            if (node.hidden || node.alpha <= .01) { visible = NO; break; }
        }
        if (!visible) continue;
        if (count == 8) { DKRemoveInteractionRail(stack); return; }
        CGRect rect = [button convertRect:button.bounds toView:stack];
        frames[count++] = (DKInteractionRailRect){rect.origin.x, rect.origin.y, rect.size.width, rect.size.height};
    }
    DKInteractionRailRect area = DKInteractionRailMeasure(frames, count);
    if (area.width <= 0) { DKRemoveInteractionRail(stack); return; }
    UIVisualEffectView *plate = objc_getAssociatedObject(stack, &kDKInteractionRailKey);
    if (!plate) {
        plate = [[UIVisualEffectView alloc] initWithEffect:nil];
        plate.userInteractionEnabled = NO;
        plate.accessibilityElementsHidden = YES;
        plate.clipsToBounds = YES;
        plate.layer.cornerCurve = kCACornerCurveContinuous;
        if (@available(iOS 26.0, *)) plate.cornerConfiguration = [UICornerConfiguration capsuleConfiguration];
        objc_setAssociatedObject(stack, &kDKInteractionRailKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGRect frame = CGRectMake(area.x, area.y, area.width, area.height);
    if (!CGRectEqualToRect(frame, plate.frame)) {
        plate.frame = frame;
        plate.layer.cornerRadius = DKDySkinRadius(frame.size, YES);
    }
    if (stack.subviews.firstObject != plate) [stack insertSubview:plate atIndex:0];
    DKApplyGlassEffectIfNeeded(plate, DKInteractionGlassClear(), .18);
    for (AWEFeedVideoButton *button in buttons) {
        if (objc_getAssociatedObject(button, &kDKInteractionRailKey) != plate)
            objc_setAssociatedObject(button, &kDKInteractionRailKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

void DKInteractionGlassApplyStack(AWEElementStackView *stack) {
    if (!stack) return;
    if (!DKInteractionGlassEnabled() || !DKPlayInteractionControllerForView(stack)) {
        DKRemoveInteractionRail(stack);
        return;
    }
    NSMutableArray *buttons = [NSMutableArray array];
    NSMutableArray *musics = [NSMutableArray array];
    DKCollectInteractionViews(stack, %c(AWEFeedVideoButton), %c(AWEMusicCoverButton), buttons, musics);
    BOOL isRight = [stack.accessibilityLabel isEqualToString:@"right"];
    if (!isRight && buttons.count < 2) { DKRemoveInteractionRail(stack); return; }
    if (!gDKGlassStacks) gDKGlassStacks = [NSHashTable weakObjectsHashTable];
    [gDKGlassStacks addObject:stack];

    DKApplyInteractionRail(stack, buttons);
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
    DKRuntimeLogEvent(@"interaction_glass", @"preferences_refreshed", @{@"enabled": @(DKInteractionGlassEnabled()), @"clear": @(DKInteractionGlassClear()), @"buttons": @(gDKGlassButtons.count), @"music_buttons": @(gDKGlassMusicButtons.count)});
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

- (void)didMoveToSuperview {
    %orig;
    DKApplyMusicGlassRing(self);
}

- (void)didMoveToWindow {
    %orig;
    DKApplyMusicGlassRing(self);
}

- (void)layoutSubviews {
    %orig;
    if (DKPlayInteractionControllerForView(self)) {
        DKApplyMusicGlassRing(self);
    }
}

%end

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    DKSettingsRegister(DKKeyInteractionGlass, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKSettingsWithInfo(
            DKMakeGlassChoice(DKKeyInteractionGlass, DKKeyInteractionGlassClear, @"互动按钮玻璃", ^{
                DKInteractionGlassRefresh();
            }),
            @"DySkin 主题下，点赞、评论、收藏和分享共用一条玻璃底板，唱片保留独立圆环。关闭主题后，各按钮恢复独立圆底。");
        return item;
    });
    %init;
}

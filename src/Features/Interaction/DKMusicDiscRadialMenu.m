// DKMusicDiscRadialMenu.m — 音乐唱片交互盘核心视图、弧形玻璃菜单绘制、星空粒子与滑选拖拽动效。

#import "DKMusicDiscRadialMenu.h"
#import "DYYYFloatingButtonCoordinator.h"
#import "DKInteractionIconRules.h"
#import "DKKeys.h"
#import "DKMediaResolver.h"
#import "DKMediaAlbumMeta.h"
#import "DKMediaSaveTask.h"
#import "DKMediaSelect.h"
#import "DKPrompt.h"
#import "DKRuntimeLog.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"

#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <objc/message.h>
#import <objc/runtime.h>

typedef NS_ENUM(NSInteger, DKDiscTrailStyle) {
    DKDiscTrailWorm = 0,
    DKDiscTrailStardust = 1,
    DKDiscTrailBeam = 2,
    DKDiscTrailDot = 3,
};

typedef NS_ENUM(NSInteger, DKRadialTargetKind) {
    DKRadialTargetNone = 0,
    DKRadialTargetDisc,
    // 内圈（原生互动按钮）
    DKRadialTargetAvatar,
    DKRadialTargetLike,
    DKRadialTargetComment,
    DKRadialTargetFavorite,
    DKRadialTargetShare,
    // 外圈（4 个弧形玻璃功能键）
    DKRadialTargetSave,
    DKRadialTargetAudio,
    DKRadialTargetCopyText,
    DKRadialTargetSpeed,
};

static BOOL gDKDiscCleanMode = NO;
static double gDKDiscSpeed = 1.0;
static NSHashTable<AWEElementStackView *> *gDKDiscStacks;
static NSHashTable<UIViewController *> *gDKDiscControllers;
static NSHashTable<AWEMusicCoverButton *> *gDKDiscButtons;
static NSHashTable<UIView *> *gDKDiscChangedViews;

static char kDKDiscTapGestureKey;
static char kDKDiscPressGestureKey;
static char kDKDiscButtonRoleKey;
static char kDKDiscOriginalAlphaKey;
static char kDKDiscOriginalInteractionKey;
static char kDKDiscOriginalTransformKey;
static char kDKDiscOriginalClipsKey;

#pragma mark - 工具与数据提取

static id DKSafeKVC(id obj, NSString *key) {
    if (!obj || !key.length) return nil;
    @try { return [obj valueForKey:key]; }
    @catch (__unused NSException *e) { return nil; }
}

static BOOL DKDiscMenuEnabled(void) {
    return DKPrefBool(DKKeyDiscRadialMenu);
}

static BOOL DKDiscTapCleanEnabled(void) {
    return DKPrefBool(DKKeyDiscTapClean);
}

static UIVisualEffect *DKRadialGlassEffect(BOOL clear, BOOL highlighted) {
    if (@available(iOS 26.0, *)) {
        UIGlassEffect *effect = [UIGlassEffect effectWithStyle:clear ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
        effect.tintColor = [UIColor colorWithWhite:(highlighted ? 1.0 : 0.0) alpha:(highlighted ? 0.20 : 0.30)];
        effect.interactive = YES;
        return effect;
    }
    return [UIBlurEffect effectWithStyle:highlighted ? UIBlurEffectStyleSystemMaterialDark : UIBlurEffectStyleSystemUltraThinMaterialDark];
}

static UIImage *DKRadialStarParticleImage(void) {
    static UIImage *img;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGSize s = CGSizeMake(24, 24);
        UIGraphicsImageRendererFormat *fmt = UIGraphicsImageRendererFormat.preferredFormat;
        fmt.opaque = NO;
        img = [[[UIGraphicsImageRenderer alloc] initWithSize:s format:fmt] imageWithActions:^(__unused UIGraphicsImageRendererContext *ctx) {
            CGPoint c = CGPointMake(12, 12);
            UIBezierPath *p = [UIBezierPath bezierPath];
            [p moveToPoint:CGPointMake(c.x, 1)];
            [p addQuadCurveToPoint:CGPointMake(23, c.y) controlPoint:CGPointMake(13.5, 10.5)];
            [p addQuadCurveToPoint:CGPointMake(c.x, 23) controlPoint:CGPointMake(13.5, 13.5)];
            [p addQuadCurveToPoint:CGPointMake(1, c.y) controlPoint:CGPointMake(10.5, 13.5)];
            [p addQuadCurveToPoint:CGPointMake(c.x, 1) controlPoint:CGPointMake(10.5, 10.5)];
            [p closePath];
            [[UIColor whiteColor] setFill];
            [p fill];
        }];
    });
    return img;
}

static UIImage *DKRadialSmileyImage(void) {
    static UIImage *img;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGSize s = CGSizeMake(34, 34);
        UIGraphicsImageRendererFormat *fmt = UIGraphicsImageRendererFormat.preferredFormat;
        fmt.opaque = NO;
        img = [[[UIGraphicsImageRenderer alloc] initWithSize:s format:fmt] imageWithActions:^(__unused UIGraphicsImageRendererContext *ctx) {
            CGRect r = CGRectInset(CGRectMake(0, 0, s.width, s.height), 2, 2);
            UIBezierPath *circle = [UIBezierPath bezierPathWithOvalInRect:r];
            [[UIColor colorWithRed:1.0 green:0.84 blue:0.32 alpha:1.0] setFill];
            [circle fill];
            [[UIColor colorWithWhite:1.0 alpha:0.65] setStroke];
            circle.lineWidth = 1.4;
            [circle stroke];

            // 眼睛
            [[UIColor colorWithRed:0.32 green:0.20 blue:0.06 alpha:1.0] setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(10.0, 11.5, 3.2, 4.0)] fill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(20.8, 11.5, 3.2, 4.0)] fill];

            // 微笑
            UIBezierPath *smile = [UIBezierPath bezierPath];
            [smile moveToPoint:CGPointMake(10.5, 19.5)];
            [smile addQuadCurveToPoint:CGPointMake(23.5, 19.5) controlPoint:CGPointMake(17.0, 26.0)];
            smile.lineWidth = 2.0;
            smile.lineCapStyle = kCGLineCapRound;
            [[UIColor colorWithRed:0.32 green:0.20 blue:0.06 alpha:1.0] setStroke];
            [smile stroke];
        }];
    });
    return img;
}

// 构造圆环扇形（带圆角端帽）的路径，角度采用 UIKit 弧度（0 = 右，pi/2 = 下，pi = 左，-pi/2 = 上）。
static UIBezierPath *DKAnnularArcPillPath(CGPoint center, CGFloat midRadius, CGFloat halfThickness,
                                           CGFloat startAngle, CGFloat endAngle) {
    CGFloat rOut = midRadius + halfThickness;
    CGFloat rIn = midRadius - halfThickness;
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path addArcWithCenter:center radius:rOut startAngle:startAngle endAngle:endAngle clockwise:YES];

    CGPoint endMid = CGPointMake(center.x + midRadius * cos(endAngle), center.y + midRadius * sin(endAngle));
    [path addArcWithCenter:endMid radius:halfThickness startAngle:endAngle endAngle:endAngle + M_PI clockwise:YES];

    [path addArcWithCenter:center radius:rIn startAngle:endAngle endAngle:startAngle clockwise:NO];

    CGPoint startMid = CGPointMake(center.x + midRadius * cos(startAngle), center.y + midRadius * sin(startAngle));
    [path addArcWithCenter:startMid radius:halfThickness startAngle:startAngle + M_PI endAngle:startAngle clockwise:YES];

    [path closePath];
    return path;
}

static void DKCollectViewsOfClass(UIView *root, Class cls, NSMutableArray *out) {
    if (!root || !cls) return;
    if ([root isKindOfClass:cls]) [out addObject:root];
    for (UIView *sub in root.subviews) DKCollectViewsOfClass(sub, cls, out);
}

static AWEMusicCoverButton *DKFindMusicButton(UIView *view, Class musicClass) {
    if (!musicClass) return nil;
    if ([view isKindOfClass:musicClass]) return (AWEMusicCoverButton *)view;
    for (UIView *subview in view.subviews) {
        AWEMusicCoverButton *button = DKFindMusicButton(subview, musicClass);
        if (button) return button;
    }
    return nil;
}

static BOOL DKIsRightStack(AWEElementStackView *stack, AWEMusicCoverButton *musicButton) {
    if (musicButton) return YES;
    if ([stack.accessibilityLabel isEqualToString:@"right"]) return YES;
    NSMutableArray *btns = [NSMutableArray array];
    DKCollectViewsOfClass(stack, NSClassFromString(@"AWEFeedVideoButton"), btns);
    return btns.count >= 2;
}

static DKRadialTargetKind DKRoleForVideoButton(AWEFeedVideoButton *button, NSUInteger fallbackIndex) {
    NSString *name = [button respondsToSelector:@selector(imageNameString)] ? button.imageNameString : @"";
    if ([name containsString:@"like"] || [name containsString:@"digg"]) return DKRadialTargetLike;
    if ([name containsString:@"comment"]) return DKRadialTargetComment;
    if ([name containsString:@"favorite"] || [name containsString:@"collect"] || [name containsString:@"star"]) return DKRadialTargetFavorite;
    if ([name containsString:@"share"] || [name containsString:@"Share"]) return DKRadialTargetShare;

    DKInteractionIconSlot slot = DKInteractionIconSlotForName(name);
    switch (slot) {
        case DKInteractionIconLikeBefore: case DKInteractionIconLikeAfter: return DKRadialTargetLike;
        case DKInteractionIconComment: return DKRadialTargetComment;
        case DKInteractionIconFavoriteBefore: case DKInteractionIconFavoriteAfter: return DKRadialTargetFavorite;
        case DKInteractionIconShare: return DKRadialTargetShare;
        default: break;
    }
    switch (fallbackIndex) {
        case 0: return DKRadialTargetLike;
        case 1: return DKRadialTargetComment;
        case 2: return DKRadialTargetFavorite;
        case 3: return DKRadialTargetShare;
        default: return DKRadialTargetNone;
    }
}

static BOOL DKDiscActivateShareButton(UIControl *button) {
    if (![button isKindOfClass:UIControl.class] || !button.enabled) return NO;
    void (^block)(void) = DKSafeKVC(button, @"touchUpInsideBlock");
    if (block) {
        block();
        return YES;
    }
    if (!(button.allControlEvents & UIControlEventTouchUpInside)) return NO;
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    return YES;
}

BOOL DKMusicDiscShareCurrentVideo(UIWindowScene *scene) {
    if (!NSThread.isMainThread || !scene) return NO;
    UIWindow *window = DKPromptWindowForScene(scene);
    if (!window) return NO;

    CGPoint center = CGPointMake(CGRectGetMidX(window.bounds), CGRectGetMidY(window.bounds));
    UIView *hit = [window hitTest:center withEvent:nil];
    UIViewController *current = nil;
    for (UIViewController *controller in gDKDiscControllers.allObjects) {
        UIView *root = controller.viewIfLoaded;
        if (root.window != window || ![DYYYFloatingButtonCoordinator isControllerVisible:controller]) continue;
        if (!CGRectContainsPoint(root.bounds, [root convertPoint:center fromView:window])) continue;
        // 播放画面和交互层可以是同一 cell 的兄弟视图。用实际命中的 cell 排除预载或被遮盖的作品。
        UIView *page = root;
        for (UIView *view = root; view && view != window; view = view.superview) {
            if ([view isKindOfClass:UITableViewCell.class] || [view isKindOfClass:UICollectionViewCell.class]) {
                page = view;
                break;
            }
        }
        if (![hit isDescendantOfView:page]) continue;
        if (current) return NO;
        current = controller;
    }
    NSMutableArray<AWEFeedVideoButton *> *buttons = [NSMutableArray array];
    DKCollectViewsOfClass(current.viewIfLoaded, NSClassFromString(@"AWEFeedVideoButton"), buttons);
    for (AWEFeedVideoButton *button in buttons) {
        if (DKPlayInteractionControllerForView(button) != current) continue;
        // 允许从清屏模式分享。按钮须由资源名识别，行顺序会随宿主配置变化。
        if (DKRoleForVideoButton(button, NSNotFound) == DKRadialTargetShare &&
            DKDiscActivateShareButton(button)) return YES;
    }
    return NO;
}

#pragma mark - 倍速统一工具

double DKMusicDiscCurrentPlaybackSpeed(void) {
    return gDKDiscSpeed;
}

static BOOL DKInvokeNumericRateSetter(id target, SEL sel, double speed) {
    if (!target || !sel) return NO;
    Method m = class_getInstanceMethod([target class], sel);
    if (!m || method_getNumberOfArguments(m) != 3) return NO;
    char retType[32] = {0}, argType[32] = {0};
    method_getReturnType(m, retType, sizeof(retType));
    method_getArgumentType(m, 2, argType, sizeof(argType));
    if (retType[0] != 'v') return NO;
    // ARM64 上 float (s0) 与 double (d0) 传参寄存器位宽不同，严格按实际方法签名分派避免慢放/0x
    if (argType[0] == 'f') {
        ((void (*)(id, SEL, float))objc_msgSend)(target, sel, (float)speed);
        return YES;
    }
    if (argType[0] == 'd') {
        ((void (*)(id, SEL, double))objc_msgSend)(target, sel, speed);
        return YES;
    }
    return NO;
}

static BOOL DKSetPlayerRate(id target, double speed) {
    if (!target || !isfinite(speed) || speed < 0.25 || speed > 5.0) return NO;
    @try {
        if (DKInvokeNumericRateSetter(target, @selector(setVideoControllerPlaybackRate:), speed)) return YES;
        if (DKInvokeNumericRateSetter(target, NSSelectorFromString(@"setPlaybackRate:"), speed)) return YES;
    } @catch (__unused NSException *e) {}
    return NO;
}

BOOL DKMusicDiscApplyRateWithoutStore(UIViewController *interactionVC, double speed) {
    if (!isfinite(speed) || speed < 0.25 || speed > 5.0) speed = 1.0;

    BOOL applied = NO;
    if (interactionVC) {
        Protocol *proto = NSProtocolFromString(@"AWEFastSpeedControllerProtocol");
        SEL byProto = NSSelectorFromString(@"controllerByProtocol:");
        if (proto && [interactionVC respondsToSelector:byProto]) {
            @try {
                id speedCtrl = ((id (*)(id, SEL, id))objc_msgSend)(interactionVC, byProto, proto);
                id playVC = DKSafeKVC(speedCtrl, @"playVideoViewController");
                if (DKSetPlayerRate(playVC, speed)) applied = YES;
            } @catch (__unused NSException *e) {}
        }
        if (!applied) {
            id videoDelegate = DKSafeKVC(interactionVC, @"videoDelegate");
            if (DKSetPlayerRate(videoDelegate, speed)) applied = YES;
        }
    }

    if (!applied) {
        UIWindow *win = DKPromptWindowForScene(DKPromptSceneForResponder(interactionVC));
        NSMutableArray<UIViewController *> *queue = [NSMutableArray array];
        if (win.rootViewController) [queue addObject:win.rootViewController];
        for (NSUInteger i = 0; i < queue.count && i < 128; i++) {
            UIViewController *vc = queue[i];
            if ([vc isKindOfClass:NSClassFromString(@"AWEAwemePlayVideoViewController")] ||
                [vc isKindOfClass:NSClassFromString(@"AWEDPlayerFeedPlayerViewController")] ||
                [vc isKindOfClass:NSClassFromString(@"AWEDPlayerViewController_Merge")]) {
                if (vc.isViewLoaded && vc.view.window && !vc.view.hidden && DKSetPlayerRate(vc, speed)) {
                    applied = YES;
                }
            }
            for (UIViewController *child in vc.childViewControllers) [queue addObject:child];
            if (vc.presentedViewController) [queue addObject:vc.presentedViewController];
        }
    }
    return applied;
}

BOOL DKMusicDiscApplyPlaybackSpeed(UIViewController *interactionVC, double speed) {
    if (!isfinite(speed) || speed < 0.25 || speed > 5.0) speed = 1.0;
    gDKDiscSpeed = speed;
    return DKMusicDiscApplyRateWithoutStore(interactionVC, speed);
}

double DKMusicDiscCyclePlaybackSpeed(UIViewController *interactionVC) {
    static const double kRates[] = { 1.0, 1.25, 1.5, 2.0, 3.0 };
    NSUInteger count = sizeof(kRates) / sizeof(kRates[0]);
    NSUInteger nextIdx = 1;
    for (NSUInteger i = 0; i < count; i++) {
        if (fabs(gDKDiscSpeed - kRates[i]) < 0.05) {
            nextIdx = (i + 1) % count;
            break;
        }
    }
    double next = kRates[nextIdx];
    DKMusicDiscApplyPlaybackSpeed(interactionVC, next);
    return next;
}

#pragma mark - 弧形菜单覆盖层

@interface DKRadialTargetProxy : NSObject
@property (nonatomic) DKRadialTargetKind kind;
@property (nonatomic, weak) UIView *nativeControl;
@property (nonatomic, strong) UIView *proxyView;
@property (nonatomic, strong) UIVisualEffectView *glassView;
@property (nonatomic, strong) CAShapeLayer *borderLayer;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic) CGPoint centerInOverlay;
// 外圈弧形判定角度（UIKit 弧度）
@property (nonatomic) CGFloat startAngle;
@property (nonatomic) CGFloat endAngle;
@property (nonatomic) CGFloat innerRadius;
@property (nonatomic) CGFloat outerRadius;
@end
@implementation DKRadialTargetProxy
@end

@interface DKArcMenuOverlay : UIView
@property (nonatomic, weak) UIViewController *interactionVC;
@property (nonatomic, weak) AWEMusicCoverButton *sourceMusicButton;
@property (nonatomic, weak) AWEElementStackView *rightStack;
@property (nonatomic, strong) NSMutableArray<UIScrollView *> *pausedScrollViews;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *pausedScrollStates;
@property (nonatomic) BOOL startedFromCleanMode;

@property (nonatomic) CGPoint discCenter;
@property (nonatomic, strong) UIView *dimView;
@property (nonatomic, strong) UIView *discGlowView;
@property (nonatomic, strong) UIImageView *discCopyView;
@property (nonatomic, strong) NSMutableArray<DKRadialTargetProxy *> *targets;

@property (nonatomic, strong) CAShapeLayer *trailGlowLayer;
@property (nonatomic, strong) CAShapeLayer *trailBodyLayer;
@property (nonatomic, strong) UIImageView *smileyHeadView;
@property (nonatomic, strong) CAEmitterLayer *particleEmitter;
@property (nonatomic, strong) CAEmitterLayer *dragSparkEmitter;
@property (nonatomic) CFTimeInterval lastRingPulseTime;
@property (nonatomic, strong) UISelectionFeedbackGenerator *selectionHaptic;

@property (nonatomic) DKRadialTargetKind activeTarget;
@property (nonatomic) CGPoint currentFingerPoint;

- (instancetype)initWithFrame:(CGRect)frame
                interactionVC:(UIViewController *)vc
                   rightStack:(AWEElementStackView *)stack
                  musicButton:(AWEMusicCoverButton *)musicButton
                   discCenter:(CGPoint)discCenter;
- (void)presentAnimated;
- (void)updateDragPoint:(CGPoint)pointInWindow;
- (void)finishDragAtPoint:(CGPoint)pointInWindow;
@end

#pragma mark - 清屏协调

static void DKDiscTrackChangedView(UIView *view) {
    if (!gDKDiscChangedViews) gDKDiscChangedViews = [NSHashTable weakObjectsHashTable];
    [gDKDiscChangedViews addObject:view];
}

static void DKDiscSetViewCleanState(UIView *view, BOOL clean, BOOL animated) {
    if (!view) return;
    if (clean) {
        if (view.userInteractionEnabled && !objc_getAssociatedObject(view, &kDKDiscOriginalInteractionKey)) {
            objc_setAssociatedObject(view, &kDKDiscOriginalInteractionKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            DKDiscTrackChangedView(view);
        }
        if (view.userInteractionEnabled) view.userInteractionEnabled = NO;
        if (view.alpha == 0.0) return;
        if (!objc_getAssociatedObject(view, &kDKDiscOriginalAlphaKey)) {
            objc_setAssociatedObject(view, &kDKDiscOriginalAlphaKey, @(view.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            DKDiscTrackChangedView(view);
        }
        if (animated) {
            [UIView animateWithDuration:0.30 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
                view.alpha = 0.0;
            } completion:nil];
        } else {
            view.alpha = 0.0;
        }
    } else {
        NSNumber *orig = objc_getAssociatedObject(view, &kDKDiscOriginalAlphaKey);
        NSNumber *interaction = objc_getAssociatedObject(view, &kDKDiscOriginalInteractionKey);
        if (!orig && !interaction) return;
        objc_setAssociatedObject(view, &kDKDiscOriginalAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view, &kDKDiscOriginalInteractionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (interaction && view.userInteractionEnabled != interaction.boolValue) view.userInteractionEnabled = interaction.boolValue;
        if (!orig) return;
        CGFloat targetAlpha = orig.doubleValue;
        if (view.alpha == targetAlpha) return;
        if (animated) {
            [UIView animateWithDuration:0.28 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
                view.alpha = targetAlpha;
            } completion:nil];
        } else {
            view.alpha = targetAlpha;
        }
    }
}

static BOOL DKDiscParticlesEnabled(void) {
    id raw = [NSUserDefaults.standardUserDefaults objectForKey:DKKeyDiscParticles];
    return raw ? [raw boolValue] : YES;
}

static void DKDiscBurstParticlesAt(UIView *host, CGPoint center) {
    if (!host || !DKDiscParticlesEnabled()) return;
    CAEmitterLayer *emitter = [CAEmitterLayer layer];
    emitter.emitterPosition = center;
    emitter.emitterSize = CGSizeMake(54, 54);
    emitter.emitterShape = kCAEmitterLayerCircle;
    emitter.renderMode = kCAEmitterLayerAdditive;

    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    cell.contents = (__bridge id)DKRadialStarParticleImage().CGImage;
    cell.birthRate = 28;
    cell.lifetime = 0.55;
    cell.velocity = 72;
    cell.velocityRange = 45;
    cell.emissionRange = M_PI * 2;
    cell.scale = 0.28;
    cell.scaleRange = 0.16;
    cell.alphaSpeed = -1.6;
    cell.color = [UIColor colorWithRed:0.85 green:0.95 blue:1.0 alpha:0.9].CGColor;
    emitter.emitterCells = @[cell];

    [host.layer addSublayer:emitter];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.14 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        emitter.birthRate = 0;
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.75 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [emitter removeFromSuperlayer];
    });
}

static UIView *DKFindViewOfClassInWindow(UIView *referenceView, NSString *className) {
    UIWindow *window = referenceView.window ?: DKPromptWindowForScene(nil);
    if (!window) return nil;
    Class cls = NSClassFromString(className);
    if (!cls) return nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:window];
    for (NSUInteger i = 0; i < queue.count && i < 320; i++) {
        UIView *v = queue[i];
        if ([v isKindOfClass:cls] && !v.hidden) return v;
        for (UIView *sub in v.subviews) [queue addObject:sub];
    }
    return nil;
}

static AWEFeedTopBarContainer *DKFindFeedTopBar(UIView *referenceView) {
    static __weak AWEFeedTopBarContainer *cachedBar;
    static __weak UIWindow *searchedWindow;
    static CFTimeInterval retryAfter;
    UIWindow *window = referenceView.window;
    if (!window) return nil;
    AWEFeedTopBarContainer *bar = cachedBar;
    if (bar.window == window && !bar.hidden) return bar;
    CFTimeInterval now = CACurrentMediaTime();
    if (searchedWindow == window && now < retryAfter) return nil;
    bar = (AWEFeedTopBarContainer *)DKFindViewOfClassInWindow(referenceView, @"AWEFeedTopBarContainer");
    cachedBar = bar;
    searchedWindow = window;
    retryAfter = bar ? 0 : now + 0.25;
    return bar;
}

static void DKDiscPositionRow(UIView *row, AWEElementStackView *stack, BOOL move, BOOL animated) {
    NSValue *original = objc_getAssociatedObject(row, &kDKDiscOriginalTransformKey);
    if (!move && !original) return;
    CGAffineTransform target = original ? original.CGAffineTransformValue : row.transform;
    if (move && stack.window) {
        CGPoint center = CGPointMake(row.center.x + target.tx, row.center.y + target.ty);
        CGPoint targetPoint = [stack convertPoint:center toView:stack.window];
        targetPoint.y = CGRectGetHeight(stack.window.bounds) * 0.62;
        target.ty = [stack convertPoint:targetPoint fromView:stack.window].y - row.center.y;
    } else if (!move) {
        objc_setAssociatedObject(row, &kDKDiscOriginalTransformKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (CGAffineTransformEqualToTransform(row.transform, target)) return;
    if (move && !original) {
        objc_setAssociatedObject(row, &kDKDiscOriginalTransformKey,
                                 [NSValue valueWithCGAffineTransform:row.transform], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DKDiscTrackChangedView(row);
    }
    if (animated) {
        [UIView animateWithDuration:0.25 delay:0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseInOut
                         animations:^{ row.transform = target; } completion:nil];
    } else {
        row.transform = target;
    }
}

static void DKDiscSetStackClipping(UIView *stack, BOOL clean) {
    NSNumber *original = objc_getAssociatedObject(stack, &kDKDiscOriginalClipsKey);
    if (clean) {
        if (!stack.clipsToBounds) return;
        if (!original) {
            objc_setAssociatedObject(stack, &kDKDiscOriginalClipsKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            DKDiscTrackChangedView(stack);
        }
        stack.clipsToBounds = NO;
    } else if (original) {
        objc_setAssociatedObject(stack, &kDKDiscOriginalClipsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (stack.clipsToBounds != original.boolValue) stack.clipsToBounds = original.boolValue;
    }
}

static void DKDiscRestoreChangedViews(BOOL animated) {
    NSUInteger detachedCount = 0;
    for (UIView *view in gDKDiscChangedViews.allObjects) {
        if (!objc_getAssociatedObject(view, &kDKDiscOriginalAlphaKey)
            && !objc_getAssociatedObject(view, &kDKDiscOriginalInteractionKey)
            && !objc_getAssociatedObject(view, &kDKDiscOriginalTransformKey)
            && !objc_getAssociatedObject(view, &kDKDiscOriginalClipsKey)) continue;
        if (!view.window) detachedCount++;
        DKDiscSetViewCleanState(view, NO, animated && view.window != nil);
        DKDiscPositionRow(view, nil, NO, animated && view.window != nil);
        DKDiscSetStackClipping(view, NO);
    }
    [gDKDiscChangedViews removeAllObjects];
    if (detachedCount) DKRuntimeLogEvent(@"disc_clear", @"restored_detached_views", @{@"count": @(detachedCount)});
}

static void DKDiscApplyStackRows(AWEElementStackView *stack, AWEMusicCoverButton *musicButton, BOOL clean, BOOL animated) {
    // 栈可能在唱片挂载前被当成普通栈隐藏。恢复整条可见链，并重新判断复用后的每一行。
    DKDiscSetViewCleanState(stack, NO, animated);
    DKDiscSetStackClipping(stack, clean && musicButton != nil);
    UIView *musicRow = musicButton;
    while (musicRow && musicRow.superview != stack) musicRow = musicRow.superview;
    for (UIView *row in stack.arrangedSubviews) {
        BOOL isMusic = row == musicRow;
        DKDiscSetViewCleanState(row, clean && !isMusic, animated);
        DKDiscPositionRow(row, stack, clean && isMusic, animated);
    }
}

static void DKApplyCleanChromeForVC(UIViewController *vc, BOOL clean, BOOL animated) {
    if (!vc || !vc.isViewLoaded) return;
    UIView *root = vc.view;

    // 查找并隐藏左侧栈、底部栈、进度条容器、全屏按钮等
    Class stackCls = NSClassFromString(@"AWEElementStackView");
    Class progressCls1 = NSClassFromString(@"AWEDPlayerProgressContainerView");
    Class progressCls2 = NSClassFromString(@"AWEPlayInteractionProgressContainerView");
    Class storyCls = NSClassFromString(@"AWEStoryProgressContainerView");
    Class landscapeCls = NSClassFromString(@"AWELandscapeFeedEntryView");

    for (UIView *sub in root.subviews) {
        if (stackCls && [sub isKindOfClass:stackCls]) {
            AWEElementStackView *stack = (AWEElementStackView *)sub;
            AWEMusicCoverButton *button = DKFindMusicButton(stack, NSClassFromString(@"AWEMusicCoverButton"));
            if (!clean || DKIsRightStack(stack, button)) {
                DKDiscApplyStackRows(stack, button, clean, animated);
            } else {
                DKDiscSetViewCleanState(stack, clean, animated);
            }
        } else if ((progressCls1 && [sub isKindOfClass:progressCls1]) ||
                   (progressCls2 && [sub isKindOfClass:progressCls2]) ||
                   (storyCls && [sub isKindOfClass:storyCls]) ||
                   (landscapeCls && [sub isKindOfClass:landscapeCls])) {
            DKDiscSetViewCleanState(sub, clean, animated);
        }
    }
    // 部分布局把互动栈包在容器内，栈布局时加上的清屏状态也要随同一页进退清屏。
    for (AWEElementStackView *stack in gDKDiscStacks) {
        if (stack.superview == root || ![stack isDescendantOfView:root]) continue;
        AWEMusicCoverButton *button = DKFindMusicButton(stack, NSClassFromString(@"AWEMusicCoverButton"));
        DKDiscApplyStackRows(stack, button, clean, animated);
    }

    AWEFeedTopBarContainer *topBar = DKFindFeedTopBar(root);
    if (topBar) DKDiscSetViewCleanState(topBar, clean, animated);
}

BOOL DKMusicDiscIsCleanMode(void) {
    return gDKDiscCleanMode && DKDiscTapCleanEnabled();
}

static void DKDiscSetCleanMode(BOOL clean, UIViewController *anchorVC, AWEMusicCoverButton *musicButton) {
    BOOL changed = gDKDiscCleanMode != clean;
    gDKDiscCleanMode = clean;
    if (changed) DKRuntimeLogEvent(@"disc_clear", clean ? @"enabled" : @"disabled", @{
        @"controllers": @(gDKDiscControllers.count), @"changedViews": @(gDKDiscChangedViews.count)
    });
    if (clean && musicButton && musicButton.window) {
        CGPoint pt = [musicButton convertPoint:CGPointMake(CGRectGetMidX(musicButton.bounds), CGRectGetMidY(musicButton.bounds))
                                        toView:musicButton.window];
        DKDiscBurstParticlesAt(musicButton.window, pt);
    }
    for (UIViewController *vc in gDKDiscControllers.allObjects) {
        DKApplyCleanChromeForVC(vc, clean, vc == anchorVC);
    }
    if (anchorVC && ![gDKDiscControllers containsObject:anchorVC]) {
        DKApplyCleanChromeForVC(anchorVC, clean, YES);
    }
    // 旧顶栏、已离树或已复用的行不一定还属于当前播放页，也必须按原字段还原。
    if (!clean) DKDiscRestoreChangedViews(YES);
}

#pragma mark - 弧形菜单实现

@implementation DKArcMenuOverlay

- (instancetype)initWithFrame:(CGRect)frame
                interactionVC:(UIViewController *)vc
                   rightStack:(AWEElementStackView *)stack
                  musicButton:(AWEMusicCoverButton *)musicButton
                   discCenter:(CGPoint)discCenter {
    if ((self = [super initWithFrame:frame])) {
        _interactionVC = vc;
        _rightStack = stack;
        _sourceMusicButton = musicButton;
        _targets = [NSMutableArray array];
        _activeTarget = DKRadialTargetNone;
        _selectionHaptic = [[UISelectionFeedbackGenerator alloc] init];
        [_selectionHaptic prepare];

        // 确保菜单中心落在安全纵向区间，避免顶部或底部出界
        CGFloat minCenterY = 230.0;
        CGFloat maxCenterY = CGRectGetHeight(frame) - 210.0;
        CGFloat safeY = MAX(minCenterY, MIN(maxCenterY, discCenter.y));
        CGFloat safeX = MIN(CGRectGetWidth(frame) - 34.0, discCenter.x);
        _discCenter = CGPointMake(safeX, safeY);

        _dimView = [[UIView alloc] initWithFrame:self.bounds];
        _dimView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.38];
        _dimView.alpha = 0.0;
        [self addSubview:_dimView];

        // 全屏柔和星空闪烁粒子层
        if (DKDiscParticlesEnabled()) {
            _particleEmitter = [CAEmitterLayer layer];
            _particleEmitter.emitterPosition = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
            _particleEmitter.emitterSize = self.bounds.size;
            _particleEmitter.emitterShape = kCAEmitterLayerRectangle;
            _particleEmitter.renderMode = kCAEmitterLayerAdditive;

            CAEmitterCell *starWhite = [CAEmitterCell emitterCell];
            starWhite.contents = (__bridge id)DKRadialStarParticleImage().CGImage;
            starWhite.birthRate = 16;
            starWhite.lifetime = 2.0;
            starWhite.velocity = 10;
            starWhite.velocityRange = 14;
            starWhite.emissionRange = M_PI * 2;
            starWhite.scale = 0.20;
            starWhite.scaleRange = 0.14;
            starWhite.alphaSpeed = -0.45;
            starWhite.color = [UIColor colorWithRed:0.86 green:0.96 blue:1.0 alpha:0.88].CGColor;

            CAEmitterCell *starGold = [CAEmitterCell emitterCell];
            starGold.contents = (__bridge id)DKRadialStarParticleImage().CGImage;
            starGold.birthRate = 8;
            starGold.lifetime = 1.8;
            starGold.velocity = 8;
            starGold.velocityRange = 10;
            starGold.emissionRange = M_PI * 2;
            starGold.scale = 0.18;
            starGold.scaleRange = 0.12;
            starGold.alphaSpeed = -0.5;
            starGold.color = [UIColor colorWithRed:1.0 green:0.88 blue:0.52 alpha:0.82].CGColor;

            _particleEmitter.emitterCells = @[starWhite, starGold];
            [self.layer addSublayer:_particleEmitter];

            // 指尖星尘拖尾发射器
            _dragSparkEmitter = [CAEmitterLayer layer];
            _dragSparkEmitter.emitterPosition = _discCenter;
            _dragSparkEmitter.emitterSize = CGSizeMake(14, 14);
            _dragSparkEmitter.emitterShape = kCAEmitterLayerCircle;
            _dragSparkEmitter.renderMode = kCAEmitterLayerAdditive;
            _dragSparkEmitter.birthRate = 0.0f;

            CAEmitterCell *cyanSpark = [CAEmitterCell emitterCell];
            cyanSpark.contents = (__bridge id)DKRadialStarParticleImage().CGImage;
            cyanSpark.birthRate = 36;
            cyanSpark.lifetime = 0.65;
            cyanSpark.velocity = 34;
            cyanSpark.velocityRange = 28;
            cyanSpark.emissionRange = M_PI * 2;
            cyanSpark.scale = 0.24;
            cyanSpark.scaleRange = 0.16;
            cyanSpark.alphaSpeed = -1.45;
            cyanSpark.color = [UIColor colorWithRed:0.32 green:0.95 blue:0.98 alpha:0.95].CGColor;

            CAEmitterCell *goldSpark = [CAEmitterCell emitterCell];
            goldSpark.contents = (__bridge id)DKRadialStarParticleImage().CGImage;
            goldSpark.birthRate = 24;
            goldSpark.lifetime = 0.55;
            goldSpark.velocity = 26;
            goldSpark.velocityRange = 22;
            goldSpark.emissionRange = M_PI * 2;
            goldSpark.scale = 0.20;
            goldSpark.scaleRange = 0.12;
            goldSpark.alphaSpeed = -1.6;
            goldSpark.color = [UIColor colorWithRed:1.0 green:0.86 blue:0.40 alpha:0.92].CGColor;

            _dragSparkEmitter.emitterCells = @[cyanSpark, goldSpark];
            [self.layer addSublayer:_dragSparkEmitter];
        }

        // 拖动轨迹层（光晕 + 主干 + 趣味萌虫笑脸头）
        _trailGlowLayer = [CAShapeLayer layer];
        _trailGlowLayer.lineCap = kCALineCapRound;
        _trailGlowLayer.fillColor = [UIColor clearColor].CGColor;
        [self.layer addSublayer:_trailGlowLayer];

        _trailBodyLayer = [CAShapeLayer layer];
        _trailBodyLayer.lineCap = kCALineCapRound;
        _trailBodyLayer.fillColor = [UIColor clearColor].CGColor;
        [self.layer addSublayer:_trailBodyLayer];

        [self buildInnerTargets];
        [self buildOuterArcTargets];
        [self buildCenterDisc];

        _smileyHeadView = [[UIImageView alloc] initWithImage:DKRadialSmileyImage()];
        _smileyHeadView.bounds = CGRectMake(0, 0, 32, 32);
        _smileyHeadView.center = _discCenter;
        _smileyHeadView.hidden = YES;
        _smileyHeadView.layer.shadowColor = [UIColor colorWithRed:1.0 green:0.82 blue:0.2 alpha:1.0].CGColor;
        _smileyHeadView.layer.shadowRadius = 8.0;
        _smileyHeadView.layer.shadowOpacity = 0.7;
        _smileyHeadView.layer.shadowOffset = CGSizeZero;
        [self addSubview:_smileyHeadView];
    }
    return self;
}

- (void)buildCenterDisc {
    CGFloat size = 50.0;
    _discGlowView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, size + 10.0, size + 10.0)];
    _discGlowView.center = _discCenter;
    _discGlowView.layer.cornerRadius = (size + 10.0) / 2.0;
    _discGlowView.layer.borderWidth = 1.2;
    _discGlowView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.55].CGColor;
    _discGlowView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    [self addSubview:_discGlowView];

    UIImage *discImage = nil;
    if (_sourceMusicButton) {
        UIImage *btnImg = [_sourceMusicButton imageForState:UIControlStateNormal] ?: _sourceMusicButton.currentImage;
        if (!btnImg) {
            for (UIView *sub in _sourceMusicButton.subviews) {
                if ([sub isKindOfClass:UIImageView.class] && ((UIImageView *)sub).image) {
                    btnImg = ((UIImageView *)sub).image;
                    break;
                }
            }
        }
        discImage = btnImg;
    }
    _discCopyView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, size, size)];
    _discCopyView.center = _discCenter;
    _discCopyView.layer.cornerRadius = size / 2.0;
    _discCopyView.clipsToBounds = YES;
    _discCopyView.contentMode = UIViewContentModeScaleAspectFill;
    _discCopyView.image = discImage ?: [UIImage systemImageNamed:@"music.note"];
    _discCopyView.tintColor = [UIColor whiteColor];
    [self addSubview:_discCopyView];
}

- (UIImage *)extractImageFromView:(UIView *)root {
    if (!root) return nil;
    if ([root isKindOfClass:UIImageView.class] && ((UIImageView *)root).image) return ((UIImageView *)root).image;
    if ([root isKindOfClass:UIButton.class]) {
        UIButton *btn = (UIButton *)root;
        UIImage *img = btn.currentImage ?: [btn imageForState:UIControlStateNormal];
        if (img) return img;
    }
    for (UIView *sub in root.subviews) {
        UIImage *found = [self extractImageFromView:sub];
        if (found) return found;
    }
    return nil;
}

- (NSString *)extractCountFromButton:(AWEFeedVideoButton *)btn {
    UILabel *lbl = nil;
    if ([btn respondsToSelector:@selector(label)] && [btn.label isKindOfClass:UILabel.class]) lbl = btn.label;
    else if ([btn respondsToSelector:@selector(buttonLabel)] && [btn.buttonLabel isKindOfClass:UILabel.class]) lbl = btn.buttonLabel;
    else {
        for (UIView *sub in btn.subviews) {
            if ([sub isKindOfClass:UILabel.class] && !sub.hidden) { lbl = (UILabel *)sub; break; }
        }
    }
    return lbl.text.length ? lbl.text : nil;
}

- (void)buildInnerTargets {
    UIView *avatarView = nil;
    NSMutableArray<AWEFeedVideoButton *> *videoBtns = [NSMutableArray array];
    DKCollectViewsOfClass(_rightStack, NSClassFromString(@"AWEFeedVideoButton"), videoBtns);
    NSMutableArray *avatars = [NSMutableArray array];
    DKCollectViewsOfClass(_rightStack, NSClassFromString(@"AWEPlayInteractionUserProfileContainerView"), avatars);
    avatarView = avatars.firstObject;

    NSMutableDictionary<NSNumber *, UIView *> *nativeMap = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSString *> *countMap = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, UIImage *> *imgMap = [NSMutableDictionary dictionary];

    if (avatarView) {
        nativeMap[@(DKRadialTargetAvatar)] = avatarView;
        UIImage *avImg = [self extractImageFromView:avatarView];
        if (avImg) imgMap[@(DKRadialTargetAvatar)] = avImg;
    }

    [videoBtns enumerateObjectsUsingBlock:^(AWEFeedVideoButton *btn, NSUInteger idx, __unused BOOL *stop) {
        DKRadialTargetKind kind = DKRoleForVideoButton(btn, idx);
        if (kind == DKRadialTargetNone) return;
        nativeMap[@(kind)] = btn;
        NSString *cnt = [self extractCountFromButton:btn];
        if (cnt) countMap[@(kind)] = cnt;
        UIImage *img = [btn respondsToSelector:@selector(buttonImageView)] ? btn.buttonImageView.image : nil;
        if (!img) img = [self extractImageFromView:btn];
        if (img) imgMap[@(kind)] = img;
    }];

    CGFloat rInner = 92.0;
    NSArray<NSDictionary *> *specs = @[
        @{@"kind": @(DKRadialTargetAvatar),   @"pos": [NSValue valueWithCGPoint:CGPointMake(_discCenter.x, _discCenter.y - 78.0)], @"sym": @"person.circle.fill"},
        @{@"kind": @(DKRadialTargetLike),     @"pos": [NSValue valueWithCGPoint:CGPointMake(_discCenter.x + rInner * cos(132.0 * M_PI / 180.0), _discCenter.y - rInner * sin(132.0 * M_PI / 180.0))], @"sym": @"heart"},
        @{@"kind": @(DKRadialTargetComment),  @"pos": [NSValue valueWithCGPoint:CGPointMake(_discCenter.x - rInner, _discCenter.y)], @"sym": @"bubble.left"},
        @{@"kind": @(DKRadialTargetFavorite), @"pos": [NSValue valueWithCGPoint:CGPointMake(_discCenter.x + rInner * cos(228.0 * M_PI / 180.0), _discCenter.y - rInner * sin(228.0 * M_PI / 180.0))], @"sym": @"star"},
        @{@"kind": @(DKRadialTargetShare),    @"pos": [NSValue valueWithCGPoint:CGPointMake(_discCenter.x, _discCenter.y + 78.0)], @"sym": @"arrowshape.turn.up.right"},
    ];

    for (NSDictionary *spec in specs) {
        DKRadialTargetKind kind = (DKRadialTargetKind)[spec[@"kind"] integerValue];
        CGPoint pos = [spec[@"pos"] CGPointValue];

        UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 56, 66)];
        container.center = _discCenter;
        container.alpha = 0.0;
        container.transform = CGAffineTransformMakeScale(0.3, 0.3);

        CGFloat circleSize = (kind == DKRadialTargetAvatar) ? 48.0 : 44.0;
        UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:DKRadialGlassEffect(NO, NO)];
        glass.frame = CGRectMake((56 - circleSize) / 2.0, 0, circleSize, circleSize);
        glass.layer.cornerRadius = circleSize / 2.0;
        glass.clipsToBounds = YES;
        if (@available(iOS 26.0, *)) {
            glass.layer.borderWidth = 0.0;
        } else {
            glass.layer.borderWidth = 0.45;
            glass.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.20].CGColor;
        }
        [container addSubview:glass];

        UIImageView *iv = [[UIImageView alloc] initWithFrame:glass.bounds];
        iv.contentMode = (kind == DKRadialTargetAvatar) ? UIViewContentModeScaleAspectFill : UIViewContentModeCenter;
        iv.layer.cornerRadius = (kind == DKRadialTargetAvatar) ? circleSize / 2.0 : 0.0;
        iv.clipsToBounds = (kind == DKRadialTargetAvatar);
        iv.tintColor = [UIColor whiteColor];
        UIImage *img = imgMap[@(kind)];
        if (img && kind == DKRadialTargetAvatar) {
            iv.image = img;
        } else if (img) {
            iv.frame = CGRectInset(glass.bounds, 10.0, 10.0);
            iv.contentMode = UIViewContentModeScaleAspectFit;
            iv.image = img;
        } else {
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
            iv.image = [UIImage systemImageNamed:spec[@"sym"] withConfiguration:cfg];
        }
        [glass.contentView addSubview:iv];

        NSString *cnt = countMap[@(kind)];
        if (cnt.length) {
            UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(0, circleSize + 2.0, 56, 16)];
            lbl.text = cnt;
            lbl.textColor = [UIColor whiteColor];
            lbl.textAlignment = NSTextAlignmentCenter;
            lbl.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
            lbl.layer.shadowColor = [UIColor blackColor].CGColor;
            lbl.layer.shadowOpacity = 0.5;
            lbl.layer.shadowRadius = 2.0;
            lbl.layer.shadowOffset = CGSizeZero;
            [container addSubview:lbl];
        }

        [self addSubview:container];

        DKRadialTargetProxy *proxy = [DKRadialTargetProxy new];
        proxy.kind = kind;
        proxy.nativeControl = nativeMap[@(kind)];
        proxy.proxyView = container;
        proxy.glassView = glass;
        proxy.iconView = iv;
        proxy.centerInOverlay = pos;
        [_targets addObject:proxy];
    }
}

- (void)buildOuterArcTargets {
    // 4 个外圈弧形玻璃按钮：自上而下依次为 保存、原声、文案、倍速，沿左侧半圆分布
    // UIKit 坐标（Y 向下）：pi = 正左，218°..246° 为左上方，114°..142° 为左下方
    CGFloat rMid = 148.0;
    CGFloat halfThickness = 20.0;

    NSArray<NSDictionary *> *arcs = @[
        @{@"kind": @(DKRadialTargetSave),     @"title": @"保存", @"sym": @"arrow.down.circle.fill", @"s": @(218.0), @"e": @(246.0)},
        @{@"kind": @(DKRadialTargetAudio),    @"title": @"原声", @"sym": @"music.note",             @"s": @(183.5), @"e": @(211.5)},
        @{@"kind": @(DKRadialTargetCopyText), @"title": @"文案", @"sym": @"doc.text.fill",          @"s": @(148.5), @"e": @(176.5)},
        @{@"kind": @(DKRadialTargetSpeed),    @"title": (fabs(gDKDiscSpeed - 1.0) > 0.05 ? [NSString stringWithFormat:@"%.2gx", gDKDiscSpeed] : @"倍速"),
          @"sym": @"speedometer", @"s": @(114.0), @"e": @(142.0)},
    ];

    for (NSDictionary *arc in arcs) {
        DKRadialTargetKind kind = (DKRadialTargetKind)[arc[@"kind"] integerValue];
        CGFloat startRad = [arc[@"s"] doubleValue] * M_PI / 180.0;
        CGFloat endRad = [arc[@"e"] doubleValue] * M_PI / 180.0;
        CGFloat midRad = (startRad + endRad) * 0.5;

        UIBezierPath *arcPath = DKAnnularArcPillPath(_discCenter, rMid, halfThickness, startRad, endRad);
        // 关键修复：iOS 26 上全屏 UIVisualEffectView(UIGlassEffect) + layer.mask 会整屏铺灰并盖住其它按钮；
        // 每片弧形按钮改用紧凑外接框 bbox + 遵循 layer.mask 的深色毛玻璃材质，彻底避免遮挡。
        CGRect bbox = CGRectInset(CGPathGetPathBoundingBox(arcPath.CGPath), -2.0, -2.0);
        UIBezierPath *localPath = [arcPath copy];
        [localPath applyTransform:CGAffineTransformMakeTranslation(-bbox.origin.x, -bbox.origin.y)];

        CAShapeLayer *maskLayer = [CAShapeLayer layer];
        maskLayer.path = localPath.CGPath;

        UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithFrame:bbox];
        glass.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        glass.layer.mask = maskLayer;
        glass.alpha = 0.0;
        [self addSubview:glass];

        CAShapeLayer *border = [CAShapeLayer layer];
        border.path = localPath.CGPath;
        border.fillColor = [UIColor colorWithWhite:0.0 alpha:0.24].CGColor;
        border.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
        border.lineWidth = 0.7;
        [glass.layer addSublayer:border];

        CGPoint contentCenter = CGPointMake(_discCenter.x + rMid * cos(midRad), _discCenter.y + rMid * sin(midRad));
        UIStackView *stack = [[UIStackView alloc] initWithFrame:CGRectMake(0, 0, 44, 34)];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.alignment = UIStackViewAlignmentCenter;
        stack.spacing = 2.0;
        stack.center = CGPointMake(contentCenter.x - bbox.origin.x, contentCenter.y - bbox.origin.y);

        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
        UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:arc[@"sym"] withConfiguration:cfg]];
        iv.tintColor = [UIColor whiteColor];
        [stack addArrangedSubview:iv];

        UILabel *lbl = [[UILabel alloc] init];
        lbl.text = arc[@"title"];
        lbl.font = [UIFont systemFontOfSize:9.5 weight:UIFontWeightMedium];
        lbl.textColor = [UIColor colorWithWhite:1.0 alpha:0.95];
        [stack addArrangedSubview:lbl];

        [glass.contentView addSubview:stack];

        DKRadialTargetProxy *proxy = [DKRadialTargetProxy new];
        proxy.kind = kind;
        proxy.proxyView = glass;
        proxy.glassView = glass;
        proxy.borderLayer = border;
        proxy.titleLabel = lbl;
        proxy.iconView = iv;
        proxy.centerInOverlay = contentCenter;
        proxy.startAngle = startRad;
        proxy.endAngle = endRad;
        proxy.innerRadius = rMid - halfThickness - 10.0;
        proxy.outerRadius = rMid + halfThickness + 12.0;
        [_targets addObject:proxy];
    }
}

- (void)presentAnimated {
    // 暂时隐藏真实右侧栈避免重影
    _rightStack.alpha = 0.0;
    [UIView animateWithDuration:0.22 animations:^{
        self->_dimView.alpha = 1.0;
    }];

    [UIView performWithoutAnimation:^{
        for (DKRadialTargetProxy *proxy in self->_targets) {
            proxy.proxyView.alpha = 1.0;
            proxy.proxyView.transform = CGAffineTransformIdentity;
            if (proxy.kind < DKRadialTargetSave) proxy.proxyView.center = proxy.centerInOverlay;
        }
    }];
}

- (DKRadialTargetProxy *)hitTestTargetForPoint:(CGPoint)pt {
    CGFloat dx = pt.x - _discCenter.x;
    CGFloat dy = pt.y - _discCenter.y;
    CGFloat dist = hypot(dx, dy);
    if (dist < 30.0) return nil;

    // 优先匹配外圈 4 个弧形玻璃块（按极坐标判定）
    CGFloat angle = atan2(dy, dx);
    if (angle < 0) angle += M_PI * 2.0;
    for (DKRadialTargetProxy *proxy in _targets) {
        if (proxy.kind < DKRadialTargetSave) continue;
        if (dist >= proxy.innerRadius && dist <= proxy.outerRadius &&
            angle >= proxy.startAngle - 0.06 && angle <= proxy.endAngle + 0.06) {
            return proxy;
        }
    }

    // 其次匹配内圈 5 个互动按钮
    DKRadialTargetProxy *best = nil;
    CGFloat bestDist = 40.0;
    for (DKRadialTargetProxy *proxy in _targets) {
        if (proxy.kind >= DKRadialTargetSave) continue;
        CGFloat d = hypot(pt.x - proxy.centerInOverlay.x, pt.y - proxy.centerInOverlay.y);
        if (d < bestDist) {
            bestDist = d;
            best = proxy;
        }
    }
    return best;
}

- (void)spawnSparkRingAt:(CGPoint)pt {
    CFTimeInterval now = CACurrentMediaTime();
    if (now - _lastRingPulseTime < 0.16) return;
    _lastRingPulseTime = now;

    CAShapeLayer *ring = [CAShapeLayer layer];
    ring.bounds = CGRectMake(0, 0, 20, 20);
    ring.position = pt;
    ring.path = [UIBezierPath bezierPathWithOvalInRect:ring.bounds].CGPath;
    ring.fillColor = UIColor.clearColor.CGColor;
    ring.strokeColor = [UIColor colorWithRed:0.45 green:0.96 blue:1.0 alpha:0.75].CGColor;
    ring.lineWidth = 1.5;
    ring.lineDashPattern = @[@2, @3];
    [self.layer addSublayer:ring];

    CABasicAnimation *scale = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    scale.fromValue = @0.5;
    scale.toValue = @2.4;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0.85;
    fade.toValue = @0.0;
    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.animations = @[scale, fade];
    group.duration = 0.45;
    group.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    group.fillMode = kCAFillModeForwards;
    group.removedOnCompletion = NO;
    [ring addAnimation:group forKey:@"pulse"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.48 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [ring removeFromSuperlayer];
    });
}

- (void)updateTrailToPoint:(CGPoint)endPoint highlighted:(DKRadialTargetProxy *)hovered {
    DKDiscTrailStyle style = (DKDiscTrailStyle)DKPrefInteger(DKKeyDiscDragTrailStyle);
    CGFloat dist = hypot(endPoint.x - _discCenter.x, endPoint.y - _discCenter.y);
    if (dist < 14.0) {
        _trailBodyLayer.path = NULL;
        _trailGlowLayer.path = NULL;
        _smileyHeadView.hidden = YES;
        _dragSparkEmitter.birthRate = 0.0f;
        return;
    }

    // 构造从唱片中心到指尖/目标的微曲弹性贝塞尔曲线
    CGPoint mid = CGPointMake((_discCenter.x + endPoint.x) * 0.5, (_discCenter.y + endPoint.y) * 0.5);
    CGPoint ctrl = CGPointMake(mid.x - 16.0, mid.y);
    UIBezierPath *curve = [UIBezierPath bezierPath];
    [curve moveToPoint:_discCenter];
    [curve addQuadCurveToPoint:endPoint controlPoint:ctrl];

    if (style == DKDiscTrailWorm) {
        _trailGlowLayer.path = curve.CGPath;
        _trailGlowLayer.strokeColor = [UIColor colorWithRed:1.0 green:0.80 blue:0.22 alpha:0.38].CGColor;
        _trailGlowLayer.lineWidth = 24.0;

        _trailBodyLayer.path = curve.CGPath;
        _trailBodyLayer.strokeColor = [UIColor colorWithRed:0.98 green:0.78 blue:0.26 alpha:0.94].CGColor;
        _trailBodyLayer.lineWidth = 15.0;
        _trailBodyLayer.lineDashPattern = nil;

        _smileyHeadView.hidden = NO;
        _smileyHeadView.center = endPoint;
        _smileyHeadView.transform = hovered ? CGAffineTransformMakeScale(1.16, 1.16) : CGAffineTransformIdentity;
        _dragSparkEmitter.birthRate = 0.6f;
    } else if (style == DKDiscTrailStardust) {
        // 闪烁星尘流光 + 扩散星环拖尾
        _trailGlowLayer.path = curve.CGPath;
        _trailGlowLayer.strokeColor = [UIColor colorWithRed:0.36 green:0.92 blue:1.0 alpha:0.24].CGColor;
        _trailGlowLayer.lineWidth = 12.0;

        _trailBodyLayer.path = curve.CGPath;
        _trailBodyLayer.strokeColor = [UIColor colorWithRed:0.86 green:0.98 blue:1.0 alpha:0.75].CGColor;
        _trailBodyLayer.lineWidth = 2.5;
        _trailBodyLayer.lineDashPattern = @[@2, @5];

        _smileyHeadView.hidden = YES;
        _dragSparkEmitter.birthRate = 1.4f;
        [self spawnSparkRingAt:endPoint];
    } else if (style == DKDiscTrailBeam) {
        _trailGlowLayer.path = curve.CGPath;
        _trailGlowLayer.strokeColor = [UIColor colorWithRed:0.42 green:0.85 blue:1.0 alpha:0.32].CGColor;
        _trailGlowLayer.lineWidth = 18.0;

        _trailBodyLayer.path = curve.CGPath;
        _trailBodyLayer.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.72].CGColor;
        _trailBodyLayer.lineWidth = 5.0;
        _trailBodyLayer.lineDashPattern = nil;

        _smileyHeadView.hidden = YES;
        _dragSparkEmitter.birthRate = 0.5f;
    } else {
        _trailGlowLayer.path = NULL;
        _trailBodyLayer.path = curve.CGPath;
        _trailBodyLayer.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;
        _trailBodyLayer.lineWidth = 2.0;
        _trailBodyLayer.lineDashPattern = @[@3, @4];
        _smileyHeadView.hidden = YES;
        _dragSparkEmitter.birthRate = 0.0f;
    }

    if (_dragSparkEmitter) {
        _dragSparkEmitter.emitterPosition = endPoint;
    }
}

- (void)updateDragPoint:(CGPoint)pointInWindow {
    _currentFingerPoint = [self convertPoint:pointInWindow fromView:nil];
    DKRadialTargetProxy *hovered = [self hitTestTargetForPoint:_currentFingerPoint];
    DKRadialTargetKind newKind = hovered ? hovered.kind : DKRadialTargetNone;

    if (newKind != _activeTarget) {
        DKRadialTargetKind previousKind = _activeTarget;
        _activeTarget = newKind;
        if (newKind != DKRadialTargetNone) {
            [_selectionHaptic selectionChanged];
        }
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        for (DKRadialTargetProxy *proxy in _targets) {
            if (proxy.kind != previousKind && proxy.kind != newKind) continue;
            BOOL isHot = (proxy == hovered);
            if (proxy.kind >= DKRadialTargetSave) {
                proxy.glassView.effect = [UIBlurEffect effectWithStyle:(isHot ? UIBlurEffectStyleSystemMaterialDark : UIBlurEffectStyleSystemUltraThinMaterialDark)];
                proxy.borderLayer.fillColor = isHot
                    ? [UIColor colorWithRed:1.0 green:0.82 blue:0.28 alpha:0.34].CGColor
                    : [UIColor colorWithWhite:0.0 alpha:0.24].CGColor;
                proxy.borderLayer.strokeColor = isHot
                    ? [UIColor colorWithRed:1.0 green:0.88 blue:0.42 alpha:0.95].CGColor
                    : [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
                proxy.borderLayer.lineWidth = isHot ? 1.4 : 0.7;
            } else {
                proxy.glassView.effect = DKRadialGlassEffect(NO, isHot);
            }
        }
        [CATransaction commit];
    }

    CGPoint anchorEnd = hovered ? hovered.centerInOverlay : _currentFingerPoint;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self updateTrailToPoint:anchorEnd highlighted:hovered];
    [CATransaction commit];
}

- (void)executeTarget:(DKRadialTargetProxy *)proxy {
    if (!proxy) return;
    UIWindowScene *scene = DKPromptSceneForResponder(_interactionVC ?: self);
    id aweme = DKSafeKVC(_interactionVC, @"model") ?: DKSafeKVC(_interactionVC, @"awemeModel");

    switch (proxy.kind) {
        case DKRadialTargetSave: {
            NSDictionary *dict = DKResolveAweme(aweme);
            NSArray<DKMediaSaveItem *> *items = DKSelectAwemeIsAlbum(dict)
                ? DKSelectAlbumItems(dict, YES)
                : (DKSelectAwemeMain(dict) ? @[DKSelectAwemeMain(dict)] : @[]);
            if (items.count) {
                DKMediaLibrarySetPendingAlbumDescription(DKMediaBuildAlbumDescription(aweme));
                DKMediaSaveRun(items, @"唱片弧形菜单·保存", scene);
            } else {
                DKPromptContent *c = [DKPromptContent new];
                c.title = @"未解析到可保存媒体";
                c.tone = DKPromptToneWarning;
                DKPromptPostResult(c, scene, @"disc_menu");
            }
            break;
        }
        case DKRadialTargetAudio: {
            DKMediaSaveItem *music = DKSelectAwemeMusic(DKResolveAweme(aweme));
            if (music) {
                DKMediaSaveRun(@[music], @"唱片弧形菜单·原声", scene);
            } else {
                DKPromptContent *c = [DKPromptContent new];
                c.title = @"当前作品无可用原声";
                c.tone = DKPromptToneWarning;
                DKPromptPostResult(c, scene, @"disc_menu");
            }
            break;
        }
        case DKRadialTargetCopyText: {
            NSString *desc = [aweme respondsToSelector:@selector(descriptionString)] ? [(AWEAwemeModel *)aweme descriptionString] : nil;
            if (!desc.length) desc = DKSafeKVC(aweme, @"itemTitle");
            if (desc.length) {
                UIPasteboard.generalPasteboard.string = desc;
                DKPromptContent *c = [DKPromptContent new];
                c.icon = [UIImage systemImageNamed:@"doc.on.doc"];
                c.title = @"已复制作品文案";
                c.subtitle = desc;
                c.tone = DKPromptToneSuccess;
                DKPromptPostResult(c, scene, @"disc_menu");
            } else {
                DKPromptContent *c = [DKPromptContent new];
                c.title = @"该作品暂无文案";
                c.tone = DKPromptToneInformation;
                DKPromptPostResult(c, scene, @"disc_menu");
            }
            break;
        }
        case DKRadialTargetSpeed: {
            double newSpeed = DKMusicDiscCyclePlaybackSpeed(_interactionVC);
            DKPromptContent *c = [DKPromptContent new];
            c.icon = [UIImage systemImageNamed:@"speedometer"];
            c.title = [NSString stringWithFormat:@"播放倍速 %.2gx", newSpeed];
            c.tone = DKPromptToneInformation;
            DKPromptPostResult(c, scene, @"disc_menu");
            break;
        }
        case DKRadialTargetComment: {
            if (_interactionVC && [_interactionVC respondsToSelector:@selector(performCommentAction)]) {
                [(AWEPlayInteractionViewController *)_interactionVC performCommentAction];
            } else if ([proxy.nativeControl isKindOfClass:UIControl.class]) {
                [(UIControl *)proxy.nativeControl sendActionsForControlEvents:UIControlEventTouchUpInside];
            }
            break;
        }
        case DKRadialTargetShare:
            DKDiscActivateShareButton((UIControl *)proxy.nativeControl);
            break;
        case DKRadialTargetLike:
        case DKRadialTargetFavorite:
        case DKRadialTargetAvatar: {
            UIView *ctrl = proxy.nativeControl;
            void (^block)(void) = DKSafeKVC(ctrl, @"touchUpInsideBlock");
            if (block) {
                block();
            } else if ([ctrl isKindOfClass:UIControl.class]) {
                [(UIControl *)ctrl sendActionsForControlEvents:UIControlEventTouchUpInside];
            } else {
                // 对头像容器内的可点击按钮尝试触发
                NSMutableArray<UIButton *> *btns = [NSMutableArray array];
                DKCollectViewsOfClass(ctrl, UIButton.class, btns);
                if (btns.firstObject) {
                    [btns.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
                }
            }
            break;
        }
        default: break;
    }
}

- (void)restorePausedScrollViews {
    NSUInteger count = MIN(_pausedScrollViews.count, _pausedScrollStates.count);
    for (NSUInteger i = 0; i < count; i++) {
        _pausedScrollViews[i].scrollEnabled = _pausedScrollStates[i].boolValue;
    }
    [_pausedScrollViews removeAllObjects];
    [_pausedScrollStates removeAllObjects];
}

- (void)dealloc {
    [self restorePausedScrollViews];
}

- (void)finishDragAtPoint:(CGPoint)pointInWindow {
    CGPoint pt = [self convertPoint:pointInWindow fromView:nil];
    DKRadialTargetProxy *target = [self hitTestTargetForPoint:pt];
    [self restorePausedScrollViews];

    if (target) {
        [self executeTarget:target];
    }

    [UIView animateWithDuration:0.24 animations:^{
        self.alpha = 0.0;
        self->_rightStack.alpha = 1.0;
    } completion:^(__unused BOOL finished) {
        if (self.startedFromCleanMode) {
            BOOL stayNormal = (target && (target.kind == DKRadialTargetComment || target.kind == DKRadialTargetShare || target.kind == DKRadialTargetAvatar));
            if (stayNormal) {
                DKDiscSetCleanMode(NO, self.interactionVC, self.sourceMusicButton);
            } else {
                DKApplyCleanChromeForVC(self.interactionVC, YES, NO);
            }
        }
        [self removeFromSuperview];
    }];
}

@end

#pragma mark - 唱片交互控制中心

@interface DKMusicDiscGestureHandler : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, strong) DKArcMenuOverlay *activeOverlay;
+ (instancetype)shared;
- (void)attachToMusicButton:(AWEMusicCoverButton *)button stack:(AWEElementStackView *)stack;
@end

@implementation DKMusicDiscGestureHandler

+ (instancetype)shared {
    static DKMusicDiscGestureHandler *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [DKMusicDiscGestureHandler new]; });
    return inst;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return NO;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    if (!other || !gestureRecognizer.view) return NO;
    // 仅屏蔽同一唱片视图或其祖先链上的宿主手势，避免单双击暂停/原生长按菜单抢占唱片交互。
    BOOL isSameOrAncestor = (other.view == gestureRecognizer.view) || [gestureRecognizer.view isDescendantOfView:other.view];
    if (!isSameOrAncestor) return NO;

    if ([gestureRecognizer isKindOfClass:UITapGestureRecognizer.class] && DKDiscTapCleanEnabled()) {
        if ([other isKindOfClass:UITapGestureRecognizer.class]) {
            return YES;
        }
    }
    if ([gestureRecognizer isKindOfClass:UILongPressGestureRecognizer.class] && DKDiscMenuEnabled()) {
        if ([other isKindOfClass:UILongPressGestureRecognizer.class]) {
            return YES;
        }
    }
    return NO;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if ([gestureRecognizer isKindOfClass:UITapGestureRecognizer.class]) {
        return DKDiscTapCleanEnabled();
    }
    if ([gestureRecognizer isKindOfClass:UILongPressGestureRecognizer.class]) {
        return DKDiscMenuEnabled();
    }
    return YES;
}

- (void)handleDiscTap:(UITapGestureRecognizer *)tap {
    if (tap.state != UIGestureRecognizerStateEnded) return;
    if (!DKDiscTapCleanEnabled()) return;
    AWEMusicCoverButton *button = (AWEMusicCoverButton *)tap.view;
    UIViewController *vc = DKPlayInteractionControllerForView(button);
    if (!vc || !button.window) {
        DKRuntimeLogEventThrottled(@"disc_clear", @"missing_active_controller", @{}, 5.0);
        return;
    }
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    DKDiscSetCleanMode(!gDKDiscCleanMode, vc, button);
}

- (void)handleDiscLongPress:(UILongPressGestureRecognizer *)press {
    AWEMusicCoverButton *button = (AWEMusicCoverButton *)press.view;
    UIWindow *window = button.window;
    if (!window) return;

    if (press.state == UIGestureRecognizerStateBegan) {
        if (!DKDiscMenuEnabled()) return;
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];

        UIViewController *vc = DKPlayInteractionControllerForView(button);
        AWEElementStackView *rightStack = nil;
        for (UIView *p = button.superview; p; p = p.superview) {
            if ([p isKindOfClass:NSClassFromString(@"AWEElementStackView")]) {
                rightStack = (AWEElementStackView *)p;
                break;
            }
        }
        BOOL wasClean = gDKDiscCleanMode;
        if (wasClean) {
            DKApplyCleanChromeForVC(vc, NO, YES);
        }

        CGPoint center = [button convertPoint:CGPointMake(CGRectGetMidX(button.bounds), CGRectGetMidY(button.bounds)) toView:window];
        DKArcMenuOverlay *overlay = [[DKArcMenuOverlay alloc] initWithFrame:window.bounds
                                                              interactionVC:vc
                                                                 rightStack:rightStack
                                                                musicButton:button
                                                                 discCenter:center];
        overlay.startedFromCleanMode = wasClean;
        overlay.pausedScrollViews = [NSMutableArray array];
        overlay.pausedScrollStates = [NSMutableArray array];
        for (UIView *p = (rightStack ? rightStack.superview : button.superview); p; p = p.superview) {
            if ([p isKindOfClass:UIScrollView.class]) {
                UIScrollView *sv = (UIScrollView *)p;
                [overlay.pausedScrollViews addObject:sv];
                [overlay.pausedScrollStates addObject:@(sv.scrollEnabled)];
                sv.scrollEnabled = NO;
            }
        }

        [_activeOverlay removeFromSuperview];
        _activeOverlay = overlay;
        [window addSubview:overlay];
        [overlay presentAnimated];
    } else if (press.state == UIGestureRecognizerStateChanged) {
        [_activeOverlay updateDragPoint:[press locationInView:window]];
    } else if (press.state == UIGestureRecognizerStateEnded ||
               press.state == UIGestureRecognizerStateCancelled ||
               press.state == UIGestureRecognizerStateFailed) {
        DKArcMenuOverlay *overlay = _activeOverlay;
        _activeOverlay = nil;
        [overlay finishDragAtPoint:[press locationInView:window]];
    }
}

- (void)attachToMusicButton:(AWEMusicCoverButton *)button stack:(AWEElementStackView *)stack {
    if (!button) return;
    if (!gDKDiscButtons) gDKDiscButtons = [NSHashTable weakObjectsHashTable];
    [gDKDiscButtons addObject:button];

    BOOL wantTap = DKDiscTapCleanEnabled();
    BOOL wantMenu = DKDiscMenuEnabled();
    if ((wantTap || wantMenu) && !button.userInteractionEnabled) {
        button.userInteractionEnabled = YES;
    }

    UITapGestureRecognizer *tap = objc_getAssociatedObject(button, &kDKDiscTapGestureKey);
    UILongPressGestureRecognizer *press = objc_getAssociatedObject(button, &kDKDiscPressGestureKey);
    if (!wantTap && !wantMenu && !tap && !press) return;
    BOOL needsFailureRule = !tap || !press;
    if (!tap) {
        tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleDiscTap:)];
        tap.cancelsTouchesInView = YES;
        tap.delegate = self;
        [button addGestureRecognizer:tap];
        objc_setAssociatedObject(button, &kDKDiscTapGestureKey, tap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (tap.enabled != wantTap) tap.enabled = wantTap;

    if (!press) {
        press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleDiscLongPress:)];
        press.minimumPressDuration = 0.20;
        press.allowableMovement = 2500.0;
        press.cancelsTouchesInView = YES;
        press.delegate = self;
        [button addGestureRecognizer:press];
        objc_setAssociatedObject(button, &kDKDiscPressGestureKey, press, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (press.enabled != wantMenu) press.enabled = wantMenu;

    if (needsFailureRule) [tap requireGestureRecognizerToFail:press];
}

@end

#pragma mark - 外部入口

void DKMusicDiscAttachButton(AWEMusicCoverButton *button) {
    if (!button || !DKPlayInteractionControllerForView(button)) return;
    AWEElementStackView *stack = nil;
    Class stackCls = NSClassFromString(@"AWEElementStackView");
    for (UIView *p = button.superview; p; p = p.superview) {
        if (stackCls && [p isKindOfClass:stackCls]) {
            stack = (AWEElementStackView *)p;
            break;
        }
    }
    [[DKMusicDiscGestureHandler shared] attachToMusicButton:button stack:stack];
}

void DKMusicDiscRadialApplyStack(AWEElementStackView *stack) {
    if (!DKDiscMenuEnabled() && !DKDiscTapCleanEnabled() && !gDKDiscCleanMode) return;
    UIViewController *vc = DKPlayInteractionControllerForView(stack);
    if (!vc) return;
    AWEMusicCoverButton *musicButton = DKFindMusicButton(stack, NSClassFromString(@"AWEMusicCoverButton"));
    if (!DKIsRightStack(stack, musicButton)) return;
    if (!gDKDiscStacks) gDKDiscStacks = [NSHashTable weakObjectsHashTable];
    [gDKDiscStacks addObject:stack];

    if (!gDKDiscControllers) gDKDiscControllers = [NSHashTable weakObjectsHashTable];
    [gDKDiscControllers addObject:vc];

    if (musicButton) {
        [[DKMusicDiscGestureHandler shared] attachToMusicButton:musicButton stack:stack];
    }
    if (DKMusicDiscIsCleanMode()) {
        DKDiscApplyStackRows(stack, musicButton, YES, NO);
    }
}

UIView *DKMusicDiscStackHitTest(AWEElementStackView *stack, CGPoint point, UIEvent *event) {
    if (!DKMusicDiscIsCleanMode() || !DKPlayInteractionControllerForView(stack)) return nil;
    AWEMusicCoverButton *musicButton = DKFindMusicButton(stack, NSClassFromString(@"AWEMusicCoverButton"));
    if (!musicButton || musicButton.hidden || musicButton.alpha < 0.01) return nil;
    CGPoint ptInMusic = [musicButton convertPoint:point fromView:stack];
    if (CGRectContainsPoint(CGRectInset(musicButton.bounds, -10.0, -10.0), ptInMusic)) {
        return musicButton;
    }
    return nil;
}

void DKMusicDiscSyncInteractionController(UIViewController *controller, BOOL appearing) {
    if (!controller) return;
    if (appearing) {
        if (!gDKDiscControllers) gDKDiscControllers = [NSHashTable weakObjectsHashTable];
        [gDKDiscControllers addObject:controller];
    }
    if (DKMusicDiscIsCleanMode()) {
        DKApplyCleanChromeForVC(controller, YES, NO);
    }
    if (appearing && fabs(gDKDiscSpeed - 1.0) > 0.05) {
        DKMusicDiscApplyPlaybackSpeed(controller, gDKDiscSpeed);
    }
}

void DKMusicDiscRadialRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKMusicDiscRadialRefresh(); });
        return;
    }
    if (!DKDiscTapCleanEnabled() && gDKDiscCleanMode) {
        DKDiscSetCleanMode(NO, nil, nil);
    }
    for (AWEElementStackView *stack in gDKDiscStacks.allObjects) {
        DKMusicDiscRadialApplyStack(stack);
    }
    for (AWEMusicCoverButton *button in gDKDiscButtons.allObjects) {
        DKMusicDiscAttachButton(button);
    }
}

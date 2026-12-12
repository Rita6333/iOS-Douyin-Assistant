#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
// DKCommentGlass.xm — 评论面板与输入区的液态玻璃材质替换，主面板与输入区玻璃上下拼接让位。

#import "DouyinHeaders.h"
#import "DKCommentGlass.h"
#import "DKCommentPadBackdrop.h"
#import "DKGlassFlexView.h"
#import "DKGlassGuard.h"
#import "DKKeys.h"
#import "DKRuntimeLog.h"
#import "DKRuntimeConfig.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKDySkinTheme.h"
#import "DKViewAdjust.h"

#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <objc/runtime.h>

static NSString *const kDKInnerControllerClass =
    @"AWECommentPanelContainerSwiftImpl.CommentContainerInnerViewController";
static NSString *const kDKInputContainerClass =
    @"AWECommentInputViewSwiftImpl.CommentInputContainerView";
static NSString *const kDKFoldDisplayClass =
    @"AWECommentPanelListSwiftImpl.CommentFoldDisplayView";

@interface DKCommentGlassInner : UIViewController
@end

static const CGFloat kDKSlotSizeTolerance = 0.5;
// 槽位无圆角时的顶部半径下限，避免有效圆角为 0 失去折射高光。
static const CGFloat kDKTopRadiusFloor = 8.0;
static const NSTimeInterval kDKGlassAnimationDuration = 0.25;
// 满幅底色清扫深度上限：主面板需覆盖至 Cell 内，输入栏容器仅到表情面板 tab 条。
static const NSUInteger kDKPanelCoverWalkDepth = 14;
static const NSUInteger kDKInputCoverWalkDepth = 8;
static const CGFloat kDKCoverMinHeight = 8.0;

#pragma mark - 状态（全部挂在被改动的视图上，多个评论面板并存也互不干扰）

static char kSlotOriginalColorKey;     // 槽位：抖音写的底色
static char kSlotGlassKey;             // 槽位：我们插的玻璃层
static char kCoverOriginalColorKey;    // 遮盖层：抖音写的底色
static char kCoverOriginalOpaqueKey;   // 遮盖层：抖音写的不透明绘制标记
static char kNativeBackdropEffectKey;  // 原生背景材质：由下方液态玻璃接替
static char kGlassClearModeKey;         // 玻璃：当前 effect 是否按 Clear 构造
static char kGlassMaterializingKey;     // 玻璃：已排入 materialize，防止重复排队
static char kFoldMaskedHiddenKey;       // 被折叠条盖住的兄弟：抖音原本的 hidden
static char kCoverSweepKey;
static char kCoverSweepOwnerKey;
static char kGlassShapeKey;
static char kGlassRadiusKey;
static char kGlassReadabilitySurfaceKey;
static char kPanelHostStateKey;
static char kPanelBindingKey;
static NSUInteger gCoverSweepGeneration = 1;

@interface DKCommentCoverSweep : NSObject
@property (nonatomic) NSUInteger generation;
@property (nonatomic) CGSize size;
@property (nonatomic) NSUInteger childCount;
@property (nonatomic, weak) UIView *owner;
@property (nonatomic, weak) UIView *field;
@property (nonatomic, weak) UIView *input;
@property (nonatomic) NSUInteger inputSearchGeneration;
@property (nonatomic) NSUInteger inputSearchChildCount;
@property (nonatomic, weak) UIView *root;
@property (nonatomic) NSUInteger maxDepth;
@property (nonatomic) BOOL tracksHeight;
@property (nonatomic) BOOL queued;
@property (nonatomic, strong) NSHashTable<UIView *> *foldRows;
@end
@implementation DKCommentCoverSweep
@end

@interface DKCommentPanelHostState : NSObject
@property (nonatomic, weak) UIView *panel;
@property (nonatomic, weak) UIView *glass;
@property (nonatomic, weak) UIView *host;
@property (nonatomic, weak) UIView *input;
@end
@implementation DKCommentPanelHostState
@end

static DKCommentCoverSweep *DKCoverSweep(UIView *view) {
    DKCommentCoverSweep *state = objc_getAssociatedObject(view, &kCoverSweepKey);
    if (!state) {
        state = [DKCommentCoverSweep new];
        objc_setAssociatedObject(view, &kCoverSweepKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

// 会话内是否接管过槽位，用于未开启时跳过查找与还原。
static BOOL gEverAttached = NO;
static NSHashTable *gGlassCarriers = nil;
static NSHashTable<UIView *> *gGlassSlots = nil;
static NSHashTable<UIView *> *gPanelHosts = nil;
static NSHashTable *gClearedCovers = nil;
static NSHashTable<UIVisualEffectView *> *gNativeBackdrops = nil;
static BOOL gWritingNativeBackdrop = NO;
static BOOL gWritingCoverState = NO;
static NSHashTable *gFoldMaskedViews = nil;
static __weak UIWindowScene *gObservedScene = nil;
static NSUInteger gRenderOptimizeBlocks = 0;
static __weak UIView *gLastPanelSlot = nil;
static __weak UIView *gLastFieldSlot = nil;
// 最近接管的输入栏容器，用作主面板让位与小表情栏清色的覆盖基准。
static __weak UIView *gLastInputContainer = nil;
// 在场的输入区附件栏（小表情栏 / 发布引导栏），同步时按输入区玻璃覆盖范围清底色。
static NSHashTable<UIView *> *gEmoticonBars = nil;
// 最近同步的评论控制器，供附件栏路径触发补同步。
static __weak UIViewController *gLastController = nil;
// 保存当前出现过的评论控制器，设置变更时立即同步仍在屏上的面板。
static NSHashTable<UIViewController *> *gCommentControllers = nil;
static NSUInteger gSuppressedBackdropWrites = 0;
static NSUInteger gTransparentBaselineWrites = 0;

static NSArray<NSNumber *> *DKCommentRectFields(CGRect rect) {
    return @[@(rect.origin.x), @(rect.origin.y), @(rect.size.width), @(rect.size.height)];
}

static void DKCommentLogBackdropWrite(UIView *view, BOOL suppressed) {
    if (!DKRuntimeLogEnabled()) return;
    if (suppressed) gSuppressedBackdropWrites++;
    else gTransparentBaselineWrites++;
    DKRuntimeLogEventThrottled(@"comment_glass", @"backdrop_writes", @{
        @"suppressed_total": @(gSuppressedBackdropWrites),
        @"transparent_baseline_total": @(gTransparentBaselineWrites),
        @"view_class": NSStringFromClass(view.class)
    }, 10.0);
}

static void DKCommentLogPanel(UIViewController *controller, UIView *panel, UIView *input, UIView *glass) {
    if (!DKRuntimeLogEnabled()) return;
    UIView *root = controller.viewIfLoaded;
    NSUInteger listCount = 0;
    NSMutableArray<UIView *> *pending = [root.subviews mutableCopy];
    for (NSUInteger index = 0; index < pending.count && index < 256; index++) {
        UIView *view = pending[index];
        if ([view isKindOfClass:UICollectionView.class]) { listCount++; continue; }
        if ([view isKindOfClass:UIVisualEffectView.class] || [view isKindOfClass:UIImageView.class]
            || [view isKindOfClass:UILabel.class]) continue;
        for (UIView *child in view.subviews) {
            if (pending.count >= 256) break;
            [pending addObject:child];
        }
    }
    DKRuntimeLogEvent(@"comment_glass", @"panel_bound", @{
        @"controller_class": NSStringFromClass(controller.class),
        @"panel_class": NSStringFromClass(panel.class),
        @"root_bounds": DKCommentRectFields(root.bounds),
        @"panel_frame": DKCommentRectFields([panel convertRect:panel.bounds toView:root]),
        @"glass_frame": DKCommentRectFields(glass.frame),
        @"input_found": @(input != nil),
        @"input_class": input ? NSStringFromClass(input.class) : @"",
        @"list_count": @(listCount)
    });
    // 只记录宿主以上的现状，不修改视频页或其他外层容器的背景。
    UIView *ancestor = root.superview;
    for (NSUInteger level = 0; ancestor && level < 6; level++, ancestor = ancestor.superview) {
        DKRuntimeLogEvent(@"comment_glass", @"ancestor_structure", @{
            @"level": @(level), @"class": NSStringFromClass(ancestor.class),
            @"background_alpha": @(ancestor.backgroundColor ? CGColorGetAlpha(ancestor.backgroundColor.CGColor) : 0.0),
            @"opaque": @(ancestor.opaque), @"frame": DKCommentRectFields(ancestor.frame),
            @"bounds": DKCommentRectFields(ancestor.bounds), @"hidden": @(ancestor.hidden), @"alpha": @(ancestor.alpha)
        });
        if ([ancestor isKindOfClass:UIWindow.class]) break;
    }
}

UIView *DKCommentGlassCurrentSlot(void) {
    return gLastPanelSlot;
}

UIVisualEffectView *DKCommentGlassCurrentPanelGlass(void) {
    return objc_getAssociatedObject(gLastPanelSlot, &kSlotGlassKey);
}

UIView *DKCommentGlassCurrentField(void) {
    return gLastFieldSlot;
}

UIView *DKCommentGlassCurrentInputContainer(void) {
    return gLastInputContainer;
}

NSArray<UIView *> *DKCommentGlassCurrentEmoticonBars(void) {
    return gEmoticonBars.allObjects ?: @[];
}

NSUInteger DKCommentGlassRenderOptimizeBlocks(void) {
    return gRenderOptimizeBlocks;
}

#pragma mark - 小工具

static BOOL DKColorIsOpaque(UIColor *color) {
    return color && CGColorGetAlpha(color.CGColor) >= 0.99;
}

static BOOL DKViewIsVisible(UIView *view) {
    return view && !view.hidden && view.alpha >= 0.01;
}

// 输入栏隐藏使用透明 mask 保留点击；其后代玻璃也不再提供可见覆盖。
static BOOL DKViewChainVisible(UIView *view) {
    for (UIView *node = view; node; node = node.superview) {
        if (!DKViewIsVisible(node) || DKAdjustFadeFactor(node) < 0.01) return NO;
    }
    return YES;
}

#pragma mark - 材质与外观

// 抖音的 window override 恒为浅色，真实系统外观从 UIWindowScene 取。
static UIUserInterfaceStyle gGlassStyle = UIUserInterfaceStyleUnspecified;
static BOOL gAppliedGlassStyle = NO;
static UIUserInterfaceStyle gAppliedGlassInterfaceStyle = UIUserInterfaceStyleUnspecified;
static BOOL gAppliedGlassClear = NO;
static BOOL gAppliedDySkin = NO;

static BOOL DKColorsEqual(UIColor *lhs, UIColor *rhs) {
    return lhs == rhs || [lhs isEqual:rhs];
}

static UIUserInterfaceStyle DKGlassStyleForView(UIView *view) {
    UIUserInterfaceStyle style = view.window.windowScene.traitCollection.userInterfaceStyle;
    if (style == UIUserInterfaceStyleUnspecified) style = gGlassStyle;
    if (style == UIUserInterfaceStyleUnspecified) style = view.traitCollection.userInterfaceStyle;
    return style == UIUserInterfaceStyleUnspecified ? UIUserInterfaceStyleLight : style;
}

static BOOL DKCommentGlassEnabled(void) {
    return DKGlassOSAvailable() && DKPrefBool(DKKeyCommentGlass);
}

static BOOL DKCommentGlassUsesClearMaterial(void) {
    return DKGlassOSAvailable() && DKPrefBool(DKKeyCommentGlassClear);
}

static UIUserInterfaceStyle DKGlassOverrideStyle(BOOL clear, UIUserInterfaceStyle style) {
    return clear ? UIUserInterfaceStyleUnspecified : style;
}

static UIColor *DKCommentGlassTint(BOOL clear, UIUserInterfaceStyle style) {
    return clear ? DKGlassTintForStyle(style) : nil;
}

// Keep text legible over bright video while retaining a lighter Clear material.
// The surface belongs to our glass shell, so detaching it restores the host unchanged.
static void DKSyncGlassReadability(UIVisualEffectView *glass, BOOL clear, UIUserInterfaceStyle style);

static UIGlassEffect *DKMakeCommentGlassEffect(BOOL clear, UIUserInterfaceStyle style)
    API_AVAILABLE(ios(26.0)) {
    UIGlassEffect *effect = [UIGlassEffect effectWithStyle:
        clear ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
    effect.tintColor = DKCommentGlassTint(clear, style);
    effect.interactive = YES;
    return effect;
}

static void DKRunGlassAnimation(UIViewController *controller, BOOL animated, void (^changes)(void)) {
    if (!changes) return;
    if (!animated || UIAccessibilityIsReduceMotionEnabled()) {
        [UIView performWithoutAnimation:changes];
        return;
    }

    id<UIViewControllerTransitionCoordinator> coordinator = controller.transitionCoordinator;
    if (coordinator && coordinator.isAnimated) {
        BOOL accepted = [coordinator
            animateAlongsideTransition:^(__unused id<UIViewControllerTransitionCoordinatorContext> context) {
                changes();
            }
            completion:nil];
        if (accepted) return;
    }

    [UIView animateWithDuration:kDKGlassAnimationDuration
                          delay:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState
                              | UIViewAnimationOptionAllowUserInteraction
                              | UIViewAnimationOptionCurveEaseInOut
                     animations:changes
                     completion:nil];
}

static void DKInstallGlassEffect(UIVisualEffectView *glass, UIGlassEffect *effect, BOOL clear)
    API_AVAILABLE(ios(26.0)) {
    glass.effect = effect;
    objc_setAssociatedObject(glass, &kGlassClearModeKey, @(clear), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 仅当 Regular/Clear 档位、tint 或 interactive 变化时重建 effect；深浅外观通过 overrideUserInterfaceStyle 更新。
static BOOL DKGlassNeedsAppearance(UIVisualEffectView *glass, BOOL clear, UIUserInterfaceStyle style)
    API_AVAILABLE(ios(26.0)) {
    UIGlassEffect *current = [glass.effect isKindOfClass:UIGlassEffect.class]
        ? (UIGlassEffect *)glass.effect : nil;
    if (!current) return glass.effect != nil;

    NSNumber *installedClear = objc_getAssociatedObject(glass, &kGlassClearModeKey);
    if (!installedClear || installedClear.boolValue != clear) return YES;
    if (!current.interactive) return YES;
    return !DKColorsEqual(current.tintColor, DKCommentGlassTint(clear, style));
}

static void DKApplyGlassStyle(UIUserInterfaceStyle style, BOOL animated) API_AVAILABLE(ios(26.0)) {
    if (style == UIUserInterfaceStyleUnspecified) return;
    BOOL clear = DKCommentGlassUsesClearMaterial();
    BOOL dySkin = DKDySkinEnabled();
    if (gAppliedGlassStyle && gAppliedGlassInterfaceStyle == style && gAppliedGlassClear == clear && gAppliedDySkin == dySkin) return;
    gAppliedDySkin = dySkin;
    gGlassStyle = style;
    gAppliedGlassInterfaceStyle = style;
    gAppliedGlassStyle = YES;
    gAppliedGlassClear = clear;
    NSArray<UIVisualEffectView *> *carriers = gGlassCarriers.allObjects;
    UIUserInterfaceStyle override = DKGlassOverrideStyle(clear, style);

    NSMutableArray<UIVisualEffectView *> *restyle = [NSMutableArray array];
    for (UIVisualEffectView *glass in carriers) {
        DKSyncGlassReadability(glass, clear, style);
        if (glass.overrideUserInterfaceStyle != override) {
            glass.overrideUserInterfaceStyle = override;
        }
        if (glass.effect && DKGlassNeedsAppearance(glass, clear, style)) [restyle addObject:glass];
    }
    if (restyle.count == 0) return;

    DKRunGlassAnimation(nil, animated, ^{
        for (UIVisualEffectView *glass in restyle) {
            DKInstallGlassEffect(glass, DKMakeCommentGlassEffect(clear, style), clear);
        }
    });
}

// 挂在场景上监听深浅色：系统一切换就重配，否则只能等抖音下一次布局才更新。
static void DKObserveGlassStyle(UIView *host) API_AVAILABLE(ios(26.0)) {
    UIWindowScene *scene = host.window.windowScene;
    if (!scene || scene == gObservedScene) return;
    gObservedScene = scene;
    [scene registerForTraitChanges:@[ UITraitUserInterfaceStyle.class ]
                       withHandler:^(UIWindowScene *changed, __unused UITraitCollection *previous) {
        DKApplyGlassStyle(changed.traitCollection.userInterfaceStyle, YES);
    }];
}

#pragma mark - 槽位

// 槽位候选：当前带不透明底色，或底色已被我们清掉但记忆还在。
static BOOL DKIsSlotCandidate(UIView *view) {
    return objc_getAssociatedObject(view, &kSlotOriginalColorKey) != nil
        || DKColorIsOpaque(view.backgroundColor);
}

// 跳过 UIVisualEffectView 子树，避免扫入玻璃内部视图或其他插件的 effect 层。
static void DKCollectSlotCandidates(UIView *view, NSUInteger depth, NSMutableArray<UIView *> *candidates) {
    if (depth > 4) return;
    for (UIView *subview in view.subviews) {
        if ([subview isKindOfClass:UIVisualEffectView.class]) continue;
        if (DKIsSlotCandidate(subview)) [candidates addObject:subview];
        DKCollectSlotCandidates(subview, depth + 1, candidates);
    }
}

static UIView *DKPanelSlot(UIViewController *controller) {
    Class innerClass = NSClassFromString(kDKInnerControllerClass);
    if (innerClass && [controller isKindOfClass:innerClass]) return controller.viewIfLoaded;
    UIViewController *inner = DKChildControllerNamed(controller, kDKInnerControllerClass);
    return inner.isViewLoaded ? inner.view : nil;
}

// 同一个 Swift 面板的父子回调统一落到外层宿主；独立呈现的 inner 自身也能接管。
static UIViewController *DKCommentSyncController(UIViewController *controller) {
    Class outerClass = NSClassFromString(@"AWECommentContainerViewController");
    for (UIViewController *node = controller; node; node = node.parentViewController) {
        if (outerClass && [node isKindOfClass:outerClass]) return node;
    }
    return controller;
}

static void DKCommentLogPanelSeen(UIViewController *sourceController, UIViewController *controller,
                                  NSString *source, BOOL enabled) {
    if (!DKRuntimeLogEnabled()) return;
    static NSMutableDictionary<NSString *, NSNumber *> *seenTimes;
    if (!seenTimes) seenTimes = [NSMutableDictionary dictionary];
    BOOL clear = DKCommentGlassUsesClearMaterial();
    NSString *sourceClass = NSStringFromClass(sourceController.class) ?: @"";
    NSString *syncClass = NSStringFromClass(controller.class) ?: @"";
    NSString *key = [NSString stringWithFormat:@"%@|%@|%@|%d|%d", source, sourceClass, syncClass, enabled, clear];
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    NSNumber *previous = seenTimes[key];
    if (previous && now - previous.doubleValue < 10.0) return;
    if (seenTimes.count >= 64) [seenTimes removeAllObjects];
    seenTimes[key] = @(now);
    DKRuntimeLogEvent(@"comment_glass", @"panel_seen", @{
        @"source": source ?: @"", @"source_controller_class": sourceClass, @"sync_controller_class": syncClass,
        @"enabled": @(enabled), @"clear": @(clear), @"os_available": @(DKGlassOSAvailable()),
        @"reduce_transparency": @(UIAccessibilityIsReduceTransparencyEnabled()),
        @"reduce_motion": @(UIAccessibilityIsReduceMotionEnabled()),
        @"root_loaded": @(controller.isViewLoaded), @"root_in_window": @(controller.viewIfLoaded.window != nil)
    });
}

static UIView *DKInputContainer(UIViewController *controller) {
    Class containerClass = NSClassFromString(kDKInputContainerClass);
    if (!containerClass || !controller.isViewLoaded) return nil;
    UIView *root = controller.view;
    DKCommentCoverSweep *state = DKCoverSweep(root);
    if (state.input && [state.input isDescendantOfView:root]) return state.input;
    if (!state.input && state.inputSearchGeneration == gCoverSweepGeneration
        && state.inputSearchChildCount == root.subviews.count) return nil;
    state.input = nil;
    NSMutableArray<UIView *> *pending = [root.subviews mutableCopy];
    for (NSUInteger index = 0; index < pending.count && index < 128; index++) {
        UIView *view = pending[index];
        if ([view isKindOfClass:containerClass]) {
            state.input = view;
            return view;
        }
        if ([view isKindOfClass:UIVisualEffectView.class]) {
            if (![gGlassCarriers containsObject:view] && pending.count < 128) {
                [pending addObject:((UIVisualEffectView *)view).contentView];
            }
            continue;
        }
        if ([view isKindOfClass:UIImageView.class] || [view isKindOfClass:UILabel.class]) continue;
        for (UIView *child in view.subviews) {
            if (pending.count >= 128) break;
            [pending addObject:child];
        }
    }
    state.inputSearchGeneration = gCoverSweepGeneration;
    state.inputSearchChildCount = root.subviews.count;
    return nil;
}

// 仅解析输入框圆角胶囊槽位；输入区整体底色由容器玻璃统一覆盖。
static UIView *DKInputFieldSlot(UIView *container) {
    if (!container) return nil;

    DKCommentCoverSweep *state = DKCoverSweep(container);
    UIView *cached = state.field;
    if (cached && DKViewIsVisible(cached) && [cached isDescendantOfView:container]) return cached;

    NSMutableArray<UIView *> *candidates = [NSMutableArray array];
    DKCollectSlotCandidates(container, 0, candidates);

    CGSize size = container.bounds.size;
    for (UIView *candidate in candidates) {
        // 跳过满宽底色槽与子面板，仅匹配非满宽胶囊。
        CGSize candidateSize = candidate.bounds.size;
        if (fabs(candidateSize.width - size.width) <= kDKSlotSizeTolerance) continue;
        // 排除圆角控件（如发送键），输入框胶囊本身不是 UIControl。
        if ([candidate isKindOfClass:UIControl.class]) continue;
        if (candidate.layer.cornerRadius > 0.0) {
            state.field = candidate;
            return candidate;
        }
    }
    return nil;
}

#pragma mark - 玻璃层

static void DKEnsureBackmost(UIView *slot, UIView *glass) {
    if (slot.subviews.firstObject == glass) return;
    [slot insertSubview:glass atIndex:0];
}

typedef NS_ENUM(NSUInteger, DKGlassShape) {
    // 上圆下方（主面板），顶部半径跟随槽位 cornerRadius。
    DKGlassShapeTopRounded = 0,
    // 输入框圆角，跟随槽位 cornerRadius。
    DKGlassShapeField,
    // 输入栏容器平角，与主面板上下拼接避免两角漏出视频。
    DKGlassShapeBarFlat,
    // 输入栏容器顶边超出主面板时改用上圆角。
    DKGlassShapeBarRounded,
};

static void DKSyncGlassReadability(UIVisualEffectView *glass, BOOL clear, UIUserInterfaceStyle style) {
    UIView *surface = objc_getAssociatedObject(glass, &kGlassReadabilitySurfaceKey);
    if (!surface) return;
    NSNumber *shape = objc_getAssociatedObject(glass, &kGlassShapeKey);
    NSNumber *radius = objc_getAssociatedObject(glass, &kGlassRadiusKey);
    BOOL field = shape.unsignedIntegerValue == DKGlassShapeField;
    CGFloat alpha = field ? (clear ? 0.18 : 0.26) :
        DKRuntimeConfigNumber(clear ? @"comment.surface_clear" : @"comment.surface_regular", clear ? 0.68 : 0.80);
    // Keep the configured panel opacity and avoid adding a border across the
    // seam where the keyboard/input bar meets the rest of the sheet.
    BOOL dySkin = DKDySkinEnabled(), dark = style == UIUserInterfaceStyleDark;
    UIColor *color = dySkin ? [DKDySkinFill(dark, clear) colorWithAlphaComponent:alpha]
                            : [UIColor colorWithWhite:dark ? 0.065 : 0.985 alpha:alpha];
    if (field) DKDySkinApplyRim(surface, dySkin, dark);
    if (!DKColorsEqual(surface.backgroundColor, color)) surface.backgroundColor = color;
    CGFloat corner = radius.doubleValue;
    if (field && corner <= 0.0) corner = MIN(CGRectGetWidth(glass.bounds), CGRectGetHeight(glass.bounds)) * 0.5;
    if (surface.layer.cornerRadius != corner) surface.layer.cornerRadius = corner;
    surface.layer.maskedCorners = field ? (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner |
        kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner) : (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner);
}

static BOOL DKGlassShapeIsBar(DKGlassShape shape) {
    return shape == DKGlassShapeBarFlat || shape == DKGlassShapeBarRounded;
}

static DKCommentPanelHostState *DKPanelBindingForView(UIView *view) {
    DKCommentPanelHostState *state = objc_getAssociatedObject(view, &kPanelBindingKey);
    if (state && state.host && objc_getAssociatedObject(state.host, &kPanelHostStateKey) == state) return state;
    return nil;
}

static void DKSyncPanelGlassHeight(DKCommentPanelHostState *binding);
static BOOL DKClearCoverLayersIfNeeded(UIView *slot, NSUInteger maxDepth, BOOL tracksHeight);
static void DKSyncCommentList(UICollectionView *list, UIView *owner);

// 输入栏容器尺寸变化时同步重算主面板让位高度（不改自身 frame），并补扫新出现的满幅底色。
@interface DKCommentBarGlassView : DKGlassFlexView {
    CGSize _dkSweptSize;   // 上次补扫时的容器尺寸，只在形态真的变了时再扫
}
@end

@implementation DKCommentBarGlassView

- (void)layoutSubviews {
    [super layoutSubviews];
    DKSyncPanelGlassHeight(DKPanelBindingForView(self));

    // 尺寸变化代表输入区形态切换（展开/收起艾特或表情面板），补扫容器内满幅不透明底色。
    CGSize size = self.bounds.size;
    if (CGSizeEqualToSize(size, _dkSweptSize)) return;
    _dkSweptSize = size;
    DKClearCoverLayersIfNeeded(self.superview, kDKInputCoverWalkDepth, YES);
}

@end

// 以 nil effect 挂载，几何就位后再 materialize；禁止用 alpha 淡入：alpha < 1 会让玻璃失真甚至不显示。
static UIVisualEffectView *DKMakeGlassShell(DKGlassShape shape) API_AVAILABLE(ios(26.0)) {
    Class shellClass = DKGlassShapeIsBar(shape) ? DKCommentBarGlassView.class : DKGlassFlexView.class;
    DKGlassFlexView *glass = [[shellClass alloc] initWithEffect:nil];
    glass.userInteractionEnabled = NO;
    glass.alpha = 1.0;
    glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    UIView *surface = [[UIView alloc] initWithFrame:glass.contentView.bounds];
    surface.userInteractionEnabled = NO;
    surface.accessibilityElementsHidden = YES;
    surface.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    surface.layer.cornerCurve = kCACornerCurveContinuous;
    surface.clipsToBounds = YES;
    [glass.contentView addSubview:surface];
    objc_setAssociatedObject(glass, &kGlassReadabilitySurfaceKey, surface, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return glass;
}

// 圆角必须写在玻璃自身的 cornerConfiguration 上：宿主 masksToBounds 只会硬裁，玻璃得不到折射与高光。
static void DKApplyGlassShape(UIVisualEffectView *glass, UIView *slot, DKGlassShape shape)
    API_AVAILABLE(ios(26.0)) {
    CGFloat radius = shape == DKGlassShapeBarFlat ? 0.0 : slot.layer.cornerRadius;
    if (shape != DKGlassShapeField && shape != DKGlassShapeBarFlat && radius <= 0.0) radius = kDKTopRadiusFloor;
    if (shape == DKGlassShapeTopRounded && DKDySkinEnabled()) radius = MAX(radius, DKDySkinRadius(slot.bounds.size, NO));
    NSNumber *installedShape = objc_getAssociatedObject(glass, &kGlassShapeKey);
    NSNumber *installedRadius = objc_getAssociatedObject(glass, &kGlassRadiusKey);
    BOOL unchanged = installedShape && installedShape.unsignedIntegerValue == shape
        && installedRadius && fabs(installedRadius.doubleValue - radius) < 0.01;
    objc_setAssociatedObject(glass, &kGlassShapeKey, @(shape), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(glass, &kGlassRadiusKey, @(radius), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DKSyncGlassReadability(glass, DKCommentGlassUsesClearMaterial(), DKGlassStyleForView(slot));
    if (unchanged) return;
    // BarFlat 与 BarRounded 间切换必须显式写回 0 半径，不能留着上一次的圆角。
    if (shape == DKGlassShapeBarFlat) {
        glass.cornerConfiguration =
            [UICornerConfiguration configurationWithUniformRadius:[UICornerRadius fixedRadius:0.0]];
        return;
    }
    // 输入框跟随槽位 cornerRadius 而非写死 capsule，避免多行/加图拉高后两端过圆切出兄弟文字与缩略图。
    if (shape == DKGlassShapeField) {
        glass.cornerConfiguration = radius > 0.0
            ? [UICornerConfiguration configurationWithUniformRadius:[UICornerRadius fixedRadius:radius]]
            : [UICornerConfiguration capsuleConfiguration];
        return;
    }

    UICornerRadius *top = [UICornerRadius containerConcentricRadiusWithMinimum:radius];
    glass.cornerConfiguration =
        [UICornerConfiguration configurationWithUniformTopRadius:top
                                                bottomLeftRadius:nil
                                               bottomRightRadius:nil];
}

static void DKMaterializeGlass(UIVisualEffectView *glass, UIViewController *controller)
    API_AVAILABLE(ios(26.0)) {
    if (!glass || glass.effect || [objc_getAssociatedObject(glass, &kGlassMaterializingKey) boolValue]) return;
    objc_setAssociatedObject(glass, &kGlassMaterializingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    DKRunGlassAnimation(controller, YES, ^{
        if (!glass.superview || !DKCommentGlassEnabled()) {
            objc_setAssociatedObject(glass, &kGlassMaterializingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return;
        }

        UIUserInterfaceStyle style = DKGlassStyleForView(glass);
        BOOL clear = DKCommentGlassUsesClearMaterial();
        glass.overrideUserInterfaceStyle = DKGlassOverrideStyle(clear, style);
        DKSyncGlassReadability(glass, clear, style);
        DKInstallGlassEffect(glass, DKMakeCommentGlassEffect(clear, style), clear);
        objc_setAssociatedObject(glass, &kGlassMaterializingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // effect 写入晚于布局，materialize 后补算主面板让位高度，避免双层玻璃重叠。
        DKSyncPanelGlassHeight(DKPanelBindingForView(glass));
    });
}

static BOOL DKClearSlotColor(UIView *slot) {
    if (objc_getAssociatedObject(slot, &kSlotOriginalColorKey)) {
        if (DKColorIsOpaque(slot.backgroundColor)) {
            BOOL previous = gWritingCoverState;
            gWritingCoverState = YES;
            slot.backgroundColor = UIColor.clearColor;
            gWritingCoverState = previous;
        }
        return YES;
    }
    UIColor *current = slot.backgroundColor;
    if (!DKColorIsOpaque(current)) return NO;
    objc_setAssociatedObject(slot, &kSlotOriginalColorKey, current, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL previous = gWritingCoverState;
    gWritingCoverState = YES;
    slot.backgroundColor = UIColor.clearColor;
    gWritingCoverState = previous;
    gEverAttached = YES;
    return YES;
}

// 折叠提示条视图类；Swift 实现的类名带点，首次取用时缓存。
static Class DKFoldDisplayClass(void) {
    static Class cls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(kDKFoldDisplayClass); });
    return cls;
}

static BOOL DKColorIsNeutralBackdrop(UIColor *color, UITraitCollection *traits);

static BOOL DKIsCoverCandidate(UIView *view, UIView *slot) {
    if (!view || view == slot) return NO;
    if (view.hidden || view.alpha < 0.01) return NO;
    if ([view isKindOfClass:UILabel.class]) {
        return NO;
    }
    if ([view isKindOfClass:UIImageView.class]) {
        UIImageView *image = (UIImageView *)view;
        if (image.image || image.highlightedImage || image.animationImages.count) return NO;
    }
    if ([view isKindOfClass:UIControl.class] && !DKColorIsNeutralBackdrop(view.backgroundColor, view.traitCollection)) return NO;
    if (!DKColorIsOpaque(view.backgroundColor)) return NO;
    if (fabs(CGRectGetWidth(view.bounds) - CGRectGetWidth(slot.bounds)) > 1.0) return NO;
    return CGRectGetHeight(view.bounds) >= kDKCoverMinHeight;
}

static BOOL DKColorIsNeutralBackdrop(UIColor *color, UITraitCollection *traits) {
    if (!color || CGColorGetAlpha(color.CGColor) < 0.01) return YES;
    if (!DKColorIsOpaque(color)) return NO;
    CGFloat red = 0.0, green = 0.0, blue = 0.0, alpha = 0.0;
    UIColor *resolved = [color resolvedColorWithTraitCollection:traits];
    if (![resolved getRed:&red green:&green blue:&blue alpha:&alpha]) return NO;
    return MAX(red, MAX(green, blue)) - MIN(red, MIN(green, blue)) <= 0.12;
}

static BOOL DKIsCommentTextView(UIView *view) {
    static Class labelClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ labelClass = NSClassFromString(@"YYLabel"); });
    return [view isKindOfClass:UILabel.class]
        || [view isKindOfClass:labelClass];
}

static void DKClearCoverOpaque(UIView *view) {
    if (!view) return;
    NSNumber *original = objc_getAssociatedObject(view, &kCoverOriginalOpaqueKey);
    if (original) return;
    original = @(view.opaque);
    if (view.opaque) view.opaque = NO;
    objc_setAssociatedObject(view, &kCoverOriginalOpaqueKey, original, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [gClearedCovers addObject:view];
}

static void DKClearCoverColor(UIView *view) {
    if (!DKColorIsOpaque(view.backgroundColor)) return;
    if (!objc_getAssociatedObject(view, &kCoverOriginalColorKey)) {
        objc_setAssociatedObject(view, &kCoverOriginalColorKey,
                                 view.backgroundColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    DKClearCoverOpaque(view);
    BOOL previous = gWritingCoverState;
    gWritingCoverState = YES;
    view.backgroundColor = UIColor.clearColor;
    gWritingCoverState = previous;
}

// 原生列表 wrapper 可带水平内缩；只在评论清扫范围内确认其公开内容层确实承载列表。
static BOOL DKBackdropContainsList(UIVisualEffectView *backdrop) {
    NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:backdrop.contentView];
    for (NSUInteger index = 0; index < pending.count && index < 128; index++) {
        UIView *node = pending[index];
        if ([node isKindOfClass:UICollectionView.class]) return YES;
        if ([node isKindOfClass:UILabel.class] || [node isKindOfClass:UIImageView.class]) continue;
        if ([node isKindOfClass:UIVisualEffectView.class]) {
            if (![gGlassCarriers containsObject:node] && pending.count < 128) {
                [pending addObject:((UIVisualEffectView *)node).contentView];
            }
            continue;
        }
        for (UIView *child in node.subviews) {
            if (pending.count >= 128) break;
            [pending addObject:child];
        }
    }
    return NO;
}

static BOOL DKClearNativeBackdrop(UIVisualEffectView *view, UIView *slot) {
    if ([gGlassCarriers containsObject:view]) return NO;
    BOOL managed = objc_getAssociatedObject(view, &kNativeBackdropEffectKey) != nil;
    BOOL solidView = DKColorIsOpaque(view.backgroundColor)
        && DKColorIsNeutralBackdrop(view.backgroundColor, view.traitCollection);
    BOOL solidContent = DKColorIsOpaque(view.contentView.backgroundColor)
        && DKColorIsNeutralBackdrop(view.contentView.backgroundColor, view.contentView.traitCollection);
    if (!managed && !view.effect && !solidView && !solidContent) return NO;
    CGRect rect = [view convertRect:view.bounds toView:slot];
    if (CGRectGetHeight(rect) < kDKCoverMinHeight || !CGRectIntersectsRect(rect, slot.bounds)) return NO;
    BOOL fullWidth = CGRectGetMinX(rect) <= CGRectGetMinX(slot.bounds) + 1.0
        && CGRectGetMaxX(rect) >= CGRectGetMaxX(slot.bounds) - 1.0;
    if (!fullWidth && !DKBackdropContainsList(view)) return NO;
    if (!objc_getAssociatedObject(view, &kNativeBackdropEffectKey)) {
        objc_setAssociatedObject(view, &kNativeBackdropEffectKey, view.effect ?: NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gNativeBackdrops addObject:view];
    }
    BOOL previous = gWritingNativeBackdrop;
    gWritingNativeBackdrop = YES;
    view.effect = nil;
    gWritingNativeBackdrop = previous;
    DKClearCoverColor(view);
    DKClearCoverOpaque(view);
    // 原生 effect 的 contentView 仍可能保留实心底色，置空 effect 本身不会清掉它。
    DKClearCoverColor(view.contentView);
    DKClearCoverOpaque(view.contentView);
    return YES;
}

// 清扫容器与原生文字绘制底色，保留彩色标签、控件和图片内容。
static void DKWalkClearCovers(UIView *view, UIView *slot, NSUInteger depth, NSUInteger maxDepth) {
    if (depth > maxDepth) return;
    DKCommentCoverSweep *sweep = DKCoverSweep(slot);
    if (objc_getAssociatedObject(view, &kCoverSweepOwnerKey) != sweep) {
        objc_setAssociatedObject(view, &kCoverSweepOwnerKey, sweep, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:UICollectionView.class]) {
            DKSyncCommentList((UICollectionView *)sub, slot);
            continue;
        }
        // 评论 cell 由可见列表单独同步，面板清扫不再重复走整张列表。
        if ([slot isKindOfClass:UICollectionView.class] && [sub isKindOfClass:UICollectionViewCell.class]) continue;
        if ([sub isKindOfClass:UIVisualEffectView.class]) {
            UIVisualEffectView *native = (UIVisualEffectView *)sub;
            if ([gGlassCarriers containsObject:native]) continue;
            DKClearNativeBackdrop(native, slot);
            // 内容可放在透明、窄于面板或 effect=nil 的原生 wrapper 中，均继续处理公开内容层。
            DKWalkClearCovers(native.contentView, slot, depth + 1, maxDepth);
            continue;
        }
        // 原生渲染优化会给正文、昵称和时间标签写入白/黑底。已有 cell 不会重新经过实验开关。
        if (DKIsCommentTextView(sub)) {
            if (DKColorIsNeutralBackdrop(sub.backgroundColor, sub.traitCollection)) {
                DKClearCoverColor(sub);
                DKClearCoverOpaque(sub);
            }
            continue;
        }
        if (DKIsCoverCandidate(sub, slot)) DKClearCoverColor(sub);
        if ([sub isKindOfClass:UIImageView.class]) continue;
        DKWalkClearCovers(sub, slot, depth + 1, maxDepth);
    }
}

static BOOL DKClearCoverLayersIfNeeded(UIView *slot, NSUInteger maxDepth, BOOL tracksHeight) {
    if (!slot) return NO;
    DKCommentCoverSweep *state = DKCoverSweep(slot);
    if (state.root != slot) state.root = slot;
    state.maxDepth = maxDepth;
    state.tracksHeight = tracksHeight;
    CGSize size = slot.bounds.size;
    NSUInteger childCount = slot.subviews.count;
    if (state.generation == gCoverSweepGeneration && state.childCount == childCount
        && fabs(state.size.width - size.width) < 0.5
        && (!tracksHeight || fabs(state.size.height - size.height) < 0.5)) return NO;
    // 先标记，再清扫，避免材质写入触发布局时重入同一轮。
    state.generation = gCoverSweepGeneration;
    state.size = size;
    state.childCount = childCount;
    state.foldRows = nil;
    DKWalkClearCovers(slot, slot, 0, maxDepth);
    return YES;
}

static void DKRestoreCoverColor(UIView *view) {
    id original = objc_getAssociatedObject(view, &kCoverOriginalColorKey);
    NSNumber *opaque = objc_getAssociatedObject(view, &kCoverOriginalOpaqueKey);
    if (!original && !opaque) return;
    objc_setAssociatedObject(view, &kCoverOriginalColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kCoverOriginalOpaqueKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL previous = gWritingCoverState;
    gWritingCoverState = YES;
    if (original) view.backgroundColor = original == NSNull.null ? nil : original;
    if (opaque) view.opaque = opaque.boolValue;
    gWritingCoverState = previous;
}

static void DKRestoreAllCovers(void) {
    gCoverSweepGeneration++;
    NSArray<UIView *> *views = gClearedCovers.allObjects;
    [gClearedCovers removeAllObjects];
    for (UIView *view in views) DKRestoreCoverColor(view);
    for (UIVisualEffectView *view in gNativeBackdrops.allObjects) {
        id effect = objc_getAssociatedObject(view, &kNativeBackdropEffectKey);
        objc_setAssociatedObject(view, &kNativeBackdropEffectKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.effect = effect == NSNull.null ? nil : effect;
    }
    [gNativeBackdrops removeAllObjects];
}

// requireOpaque 为 YES 时只有本来就带不透明底色的槽位才接管（输入框胶囊必须原有底色）；
// 主面板槽位按类名认定，原生底色透明也要挂。
static UIView *DKAttachGlass(UIView *slot, DKGlassShape shape, BOOL requireOpaque)
    API_AVAILABLE(ios(26.0)) {
    UIView *glass = objc_getAssociatedObject(slot, &kSlotGlassKey);
    BOOL fresh = glass == nil;

    BOOL cleared = DKClearSlotColor(slot);
    if (requireOpaque && !cleared) return nil;
    DKClearCoverOpaque(slot);

    if (!glass) {
        glass = DKMakeGlassShell(shape);
        objc_setAssociatedObject(slot, &kSlotGlassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gGlassCarriers addObject:glass];
        [gGlassSlots addObject:slot];
        gEverAttached = YES;
    }
    if (fresh) ((DKGlassFlexView *)glass).flexSourceView = slot;
    DKApplyGlassShape((UIVisualEffectView *)glass, slot, shape);
    return glass;
}

static void DKDetachGlass(UIView *slot) {
    UIView *glass = objc_getAssociatedObject(slot, &kSlotGlassKey);
    id original = objc_getAssociatedObject(slot, &kSlotOriginalColorKey);
    if (!glass && !original) return;

    UIView *host = glass.superview;
    DKCommentPanelHostState *hostState = objc_getAssociatedObject(host, &kPanelHostStateKey);
    if (hostState && (hostState.panel == slot || hostState.glass == glass)) {
        if (hostState.input) objc_setAssociatedObject(hostState.input, &kPanelBindingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(host, &kPanelHostStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gPanelHosts removeObject:host];
    }
    [glass removeFromSuperview];
    objc_setAssociatedObject(glass, &kPanelBindingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // 先解除接管标记，避免 UIView 底色钩子再次把还原色改成透明。
    objc_setAssociatedObject(slot, &kSlotOriginalColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(slot, &kSlotGlassKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [gGlassSlots removeObject:slot];
    if (glass) [gGlassCarriers removeObject:glass];
    if (original) {
        BOOL previous = gWritingCoverState;
        gWritingCoverState = YES;
        slot.backgroundColor = original == NSNull.null ? nil : original;
        gWritingCoverState = previous;
    }
}

static void DKDetachPanelHost(UIView *host) {
    DKCommentPanelHostState *state = objc_getAssociatedObject(host, &kPanelHostStateKey);
    UIView *glass = state.glass;
    if (state.input) objc_setAssociatedObject(state.input, &kPanelBindingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (state.panel) DKDetachGlass(state.panel);
    // inner panel 已被释放时，旧玻璃仍可能由外层 root 持有。
    [glass removeFromSuperview];
    if (glass) [gGlassCarriers removeObject:glass];
    objc_setAssociatedObject(host, &kPanelHostStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [gPanelHosts removeObject:host];
}

#pragma mark - 让位

// 仅当输入栏玻璃已完成 materialize 且可见链有效时，才计入覆盖。
static UIVisualEffectView *DKUsableInputGlass(UIView *input) {
    UIVisualEffectView *glass = objc_getAssociatedObject(input, &kSlotGlassKey);
    if (!glass || !glass.effect || !glass.window || !DKViewChainVisible(glass)) return nil;
    return glass;
}

static DKCommentPanelHostState *DKVisibleInputBinding(UIWindowScene *scene) {
    for (UIView *host in gPanelHosts.allObjects) {
        if (scene && host.window.windowScene != scene) continue;
        DKCommentPanelHostState *binding = objc_getAssociatedObject(host, &kPanelHostStateKey);
        if (binding.panel && DKViewChainVisible(binding.panel) && DKUsableInputGlass(binding.input)) return binding;
    }
    return nil;
}

// 校验输入栏玻璃同窗口、同控制器、满宽且贴底，成立时输出其顶边在槽位内的 y（可为负）。
static BOOL DKInputGlassCoverage(DKCommentPanelHostState *binding, CGFloat *coverTop) {
    UIView *slot = binding.panel;
    UIVisualEffectView *glass = DKUsableInputGlass(binding.input);
    if (!glass || !slot.window || glass.window != slot.window) return NO;
    UIView *host = binding.host;
    if (!host || ![binding.input isDescendantOfView:host]) return NO;

    CGRect cover = [glass convertRect:glass.bounds toView:slot];
    CGSize size = slot.bounds.size;
    if (CGRectGetMinX(cover) > 0.5 || CGRectGetMaxX(cover) < size.width - 0.5) return NO;
    if (CGRectGetMaxY(cover) < size.height - 0.5) return NO;

    *coverTop = CGRectGetMinY(cover);
    return YES;
}

// 主面板玻璃截断到输入栏玻璃顶边以避免双层叠加，判据不成立时回退满幅。
// DKCommentGlassSync 内禁用隐式动画；由输入栏 layoutSubviews 触发时继承键盘动画上下文。
static void DKSyncPanelGlassHeight(DKCommentPanelHostState *binding) {
    UIView *slot = binding.panel;
    UIVisualEffectView *glass = (UIVisualEffectView *)binding.glass;
    if (!glass || !binding.host || objc_getAssociatedObject(binding.host, &kPanelHostStateKey) != binding
        || !DKCommentGlassEnabled()) return;

    CGFloat coverTop = 0.0;
    BOOL covered = DKInputGlassCoverage(binding, &coverTop);
    // 整块被盖住时改用 hidden 而非高度置 0，避免零尺寸导致 UIGlassEffect 材质层失效。
    BOOL entirelyCovered = covered && coverTop <= 0.5;
    // 主玻璃已移到 root，显隐仍由原面板的可见链决定。
    BOOL hidden = entirelyCovered || !DKViewChainVisible(slot);
    if (glass.hidden != hidden) glass.hidden = hidden;
    if (hidden) return;

    UIView *host = glass.superview;
    if (!host) return;
    CGRect target = [slot convertRect:slot.bounds toView:host];
    // 列表和输入栏可能与 inner.view 平级。玻璃统一铺到评论控制器底边，覆盖完整面板。
    target.size.height = MAX(target.size.height, CGRectGetMaxY(host.bounds) - CGRectGetMinY(target));
    if (covered) {
        CGPoint inputTop = [slot convertPoint:CGPointMake(CGRectGetMinX(slot.bounds), coverTop) toView:host];
        target.size.height = MAX(0.0, inputTop.y - CGRectGetMinY(target));
    }
    if (!CGRectEqualToRect(glass.frame, target)) glass.frame = target;
}

void DKCommentGlassRefreshInputCoverage(UIView *container) {
    DKCommentPanelHostState *binding = DKPanelBindingForView(container);
    if (binding.input == container) DKSyncPanelGlassHeight(binding);
}

#pragma mark - 折叠提示条

// 评论折叠提示条预置于 Cell 内，折叠时靠不透明底色遮盖时间/回复 label；
// 清底色须同步隐藏被其完整包含的可见兄弟，取消折叠时按当前状态恢复。
static const NSUInteger kDKFoldWalkDepth = 3;

static BOOL DKFoldRowActive(UIView *fold) {
    if (!DKViewIsVisible(fold)) return NO;
    return DKColorIsOpaque(fold.backgroundColor)
        || objc_getAssociatedObject(fold, &kCoverOriginalColorKey) != nil;
}

static void DKUnmaskFoldSibling(UIView *view) {
    NSNumber *original = objc_getAssociatedObject(view, &kFoldMaskedHiddenKey);
    if (!original) return;
    objc_setAssociatedObject(view, &kFoldMaskedHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [gFoldMaskedViews removeObject:view];
    view.hidden = original.boolValue;
}

static void DKRestoreAllFoldMasks(void) {
    NSArray<UIView *> *views = gFoldMaskedViews.allObjects;
    for (UIView *view in views) DKUnmaskFoldSibling(view);
    [gFoldMaskedViews removeAllObjects];
}

// 仅隐藏被提示条 frame 完整包含的兄弟视图，避免误藏头像、正文与操作按钮。
static void DKSyncFoldRow(UIView *fold) {
    UIView *parent = fold.superview;
    if (!parent) return;

    if (!DKFoldRowActive(fold)) {
        // 取消折叠时只恢复兄弟视图，不写回提示条底色：alpha 动画期间 model 值已为 0，
        // 写回不透明色会在收起动画中闪白；关开关时由 DKRestoreAllCovers 统一还原。
        for (UIView *sibling in parent.subviews) DKUnmaskFoldSibling(sibling);
        return;
    }

    DKClearCoverColor(fold);
    CGRect covered = fold.frame;
    for (UIView *sibling in parent.subviews) {
        if (sibling == fold) continue;
        if (objc_getAssociatedObject(sibling, &kFoldMaskedHiddenKey)) continue;
        if (sibling.hidden || !CGRectContainsRect(covered, sibling.frame)) continue;
        objc_setAssociatedObject(sibling, &kFoldMaskedHiddenKey, @(sibling.hidden),
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gFoldMaskedViews addObject:sibling];
        sibling.hidden = YES;
    }
}

static void DKCollectFoldRowsIn(UIView *view, Class foldClass, NSUInteger depth, NSHashTable<UIView *> *rows) {
    if (depth > kDKFoldWalkDepth) return;
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:foldClass]) {
            [rows addObject:sub];
            continue;
        }
        if ([sub isKindOfClass:UILabel.class] || [sub isKindOfClass:UIImageView.class]) continue;
        DKCollectFoldRowsIn(sub, foldClass, depth + 1, rows);
    }
}

static void DKSyncCommentList(UICollectionView *list, UIView *owner) {
    DKCommentCoverSweep *state = DKCoverSweep(list);
    if (owner) state.owner = owner;
    if (!state.owner || ![list isDescendantOfView:state.owner]) return;
    if (DKColorIsNeutralBackdrop(list.backgroundColor, list.traitCollection)) {
        DKClearCoverColor(list);
        DKClearCoverOpaque(list);
    }
    UIView *background = list.backgroundView;
    if (background && DKColorIsNeutralBackdrop(background.backgroundColor, background.traitCollection)) {
        DKClearCoverColor(background);
        DKClearCoverOpaque(background);
        DKClearCoverLayersIfNeeded(background, kDKPanelCoverWalkDepth, YES);
    }
    DKClearCoverLayersIfNeeded(list, kDKPanelCoverWalkDepth, NO);
    Class foldClass = DKFoldDisplayClass();
    for (UICollectionViewCell *cell in list.visibleCells) {
        DKCommentCoverSweep *cellState = DKCoverSweep(cell.contentView);
        if (DKClearCoverLayersIfNeeded(cell.contentView, kDKPanelCoverWalkDepth, YES)) {
            if (DKColorIsNeutralBackdrop(cell.backgroundColor, cell.traitCollection)) {
                DKClearCoverColor(cell);
                DKClearCoverOpaque(cell);
            }
            if (DKColorIsNeutralBackdrop(cell.contentView.backgroundColor, cell.traitCollection)) {
                DKClearCoverColor(cell.contentView);
                DKClearCoverOpaque(cell.contentView);
            }
        }
        if (!cellState.foldRows) {
            cellState.foldRows = [NSHashTable weakObjectsHashTable];
            if (foldClass) DKCollectFoldRowsIn(cell.contentView, foldClass, 0, cellState.foldRows);
        }
        // 折叠显隐独立于背景扫描，固定缓存的几行逐次同步即可。
        for (UIView *fold in cellState.foldRows.allObjects) {
            if ([fold isDescendantOfView:cell.contentView]) DKSyncFoldRow(fold);
        }
    }
}

#pragma mark - 输入区小控件栏

// 小表情栏与发布引导栏位于 UITextEffectsWindow，其窗口坐标落在输入栏玻璃内时仅清不透明底色，
// 透出下层输入栏玻璃；无法确认被输入栏玻璃覆盖时保持原生。
static void DKApplyEmoticonBars(UIView *input) {
    if (!DKCommentGlassEnabled()) return;
    UIVisualEffectView *glass = DKUsableInputGlass(input);
    if (!glass) return;

    // 两个窗口都是满屏同原点，各自的窗口坐标可以直接比。
    CGRect glassRect = [glass convertRect:glass.bounds toView:nil];
    for (UIView *bar in gEmoticonBars.allObjects) {
        if (!bar.window) continue;
        CGRect barRect = [bar convertRect:bar.bounds toView:nil];
        if (!CGRectContainsRect(CGRectInset(glassRect, -0.5, -0.5), barRect)) continue;
        DKClearCoverColor(bar);
    }
}

#pragma mark - 同步

// 输入区玻璃挂在容器上统一覆盖底色槽、艾特与表情面板，容器内不透明底由满幅清扫清除。
// 输入栏被 DKCommentBottomBar 置透明时跳过；输入框胶囊独立挂玻璃，不嵌套 UIGlassContainerEffect。
static void DKSyncInputGlass(UIView *container, DKCommentPanelHostState *binding) API_AVAILABLE(ios(26.0)) {
    if (!DKViewIsVisible(container)) return;

    UIView *panel = binding.panel;
    BOOL freeTopEdge = panel.window == container.window
        && [container convertPoint:CGPointZero toView:panel].y < -0.5;
    DKGlassShape shape = freeTopEdge ? DKGlassShapeBarRounded : DKGlassShapeBarFlat;

    UIVisualEffectView *barGlass = (UIVisualEffectView *)DKAttachGlass(container, shape, NO);
    if (barGlass) {
        gLastInputContainer = container;
        objc_setAssociatedObject(barGlass, &kPanelBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!CGRectEqualToRect(barGlass.frame, container.bounds)) {
            barGlass.frame = container.bounds;
        }
        DKEnsureBackmost(container, barGlass);
        DKClearCoverLayersIfNeeded(container, kDKInputCoverWalkDepth, YES);
    }

    UIView *field = DKInputFieldSlot(container);
    if (!field) return;

    UIVisualEffectView *glass = (UIVisualEffectView *)DKAttachGlass(field, DKGlassShapeField, YES);
    if (!glass) return;
    gLastFieldSlot = field;
    objc_setAssociatedObject(glass, &kPanelBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!CGRectEqualToRect(glass.frame, field.bounds)) glass.frame = field.bounds;
    DKEnsureBackmost(field, glass);
    DKClearCoverLayersIfNeeded(field, kDKInputCoverWalkDepth, YES);
}

static void DKSyncSlotGlassAppearance(UIView *slot, UIUserInterfaceStyle style) API_AVAILABLE(ios(26.0)) {
    UIVisualEffectView *glass = objc_getAssociatedObject(slot, &kSlotGlassKey);
    if (!glass || !glass.effect) return;
    BOOL clear = DKCommentGlassUsesClearMaterial();
    DKSyncGlassReadability(glass, clear, style);
    UIUserInterfaceStyle override = DKGlassOverrideStyle(clear, style);
    if (glass.overrideUserInterfaceStyle != override) glass.overrideUserInterfaceStyle = override;
    if (DKGlassNeedsAppearance(glass, clear, style)) DKInstallGlassEffect(glass, DKMakeCommentGlassEffect(clear, style), clear);
}

static void DKMaterializeSlotGlass(UIView *slot, UIViewController *controller) API_AVAILABLE(ios(26.0)) {
    if (!slot) return;
    UIVisualEffectView *glass = objc_getAssociatedObject(slot, &kSlotGlassKey);
    if (glass) DKMaterializeGlass(glass, controller);
}

static void DKCommentGlassSync(UIViewController *sourceController, NSString *source) API_AVAILABLE(ios(26.0)) {
    UIViewController *controller = DKCommentSyncController(sourceController);
    BOOL enabled = DKCommentGlassEnabled();
    DKCommentLogPanelSeen(sourceController, controller, source, enabled);
    if (!controller) return;
    if (sourceController != controller) [gCommentControllers removeObject:sourceController];
    [gCommentControllers addObject:controller];
    if (!enabled && !gEverAttached) return;

    UIView *containerRoot = controller.viewIfLoaded;
    if (!containerRoot) return;
    UIView *panel = DKPanelSlot(controller);
    DKCommentPanelHostState *hostState = objc_getAssociatedObject(containerRoot, &kPanelHostStateKey);
    if (hostState && (!panel || hostState.panel != panel)) DKDetachPanelHost(containerRoot);
    if (!panel) {
        if (enabled && DKRuntimeLogEnabled()) DKRuntimeLogEventThrottled(@"comment_glass", @"panel_missing", @{
            @"controller_class": NSStringFromClass(controller.class),
            @"root_class": containerRoot ? NSStringFromClass(containerRoot.class) : @"",
            @"root_bounds": DKCommentRectFields(containerRoot.bounds),
            @"child_controller_count": @(controller.childViewControllers.count)
        }, 10.0);
        return;
    }

    UIView *inputContainer = DKInputContainer(controller);

    if (!enabled) {
        DKDetachGlass(panel);
        DKDetachGlass(inputContainer);
        DKDetachGlass(DKInputFieldSlot(inputContainer));
        DKRestoreAllCovers();
        DKRestoreAllFoldMasks();
        return;
    }

    DKObserveGlassStyle(panel);
    UIUserInterfaceStyle style = DKGlassStyleForView(panel);

    // 玻璃采样的是后方内容。内层透明后，承载它的中间容器也不能保留实心底色。
    if (panel != containerRoot && [panel isDescendantOfView:containerRoot]) {
        for (UIView *ancestor = panel.superview; ancestor; ancestor = ancestor.superview) {
            DKClearCoverColor(ancestor);
            DKClearCoverOpaque(ancestor);
            if (ancestor == containerRoot) break;
        }
    }

    // 禁用隐式动画同步几何，materialize 在事务外单独触发。
    UIVisualEffectView *panelGlass = nil;
    BOOL newBinding = !hostState || hostState.panel != panel || !hostState.glass;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    panelGlass = (UIVisualEffectView *)DKAttachGlass(panel, DKGlassShapeTopRounded, NO);
    if (panelGlass) {
        gLastPanelSlot = panel;
        gLastController = controller;
        gLastInputContainer = inputContainer;
        gLastFieldSlot = nil;
        DKCoverSweep(panel).owner = containerRoot;

        // 放在外层评论容器底部，避免 inner.view 的裁剪或兄弟列表遮断玻璃覆盖范围。
        UIView *previousHost = panelGlass.superview;
        DKCommentPanelHostState *previousBinding = objc_getAssociatedObject(previousHost, &kPanelHostStateKey);
        if (previousHost != containerRoot && previousBinding.glass == panelGlass) {
            if (previousBinding.input && previousBinding.input != inputContainer) {
                objc_setAssociatedObject(previousBinding.input, &kPanelBindingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                DKDetachGlass(DKInputFieldSlot(previousBinding.input));
                DKDetachGlass(previousBinding.input);
            }
            objc_setAssociatedObject(previousHost, &kPanelHostStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [gPanelHosts removeObject:previousHost];
        }
        DKEnsureBackmost(containerRoot, panelGlass);
        if (!hostState || hostState.panel != panel) {
            hostState = [DKCommentPanelHostState new];
            hostState.panel = panel;
            hostState.glass = panelGlass;
            hostState.host = containerRoot;
            objc_setAssociatedObject(containerRoot, &kPanelHostStateKey, hostState, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [gPanelHosts addObject:containerRoot];
        }
        if (hostState.input != inputContainer) {
            UIView *previousInput = hostState.input;
            if (previousInput) {
                objc_setAssociatedObject(previousInput, &kPanelBindingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                DKDetachGlass(DKInputFieldSlot(previousInput));
                DKDetachGlass(previousInput);
            }
            hostState.input = inputContainer;
        }
        objc_setAssociatedObject(panelGlass, &kPanelBindingKey, hostState, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(inputContainer, &kPanelBindingKey, hostState, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (((DKGlassFlexView *)panelGlass).flexSourceView != containerRoot) {
            ((DKGlassFlexView *)panelGlass).flexSourceView = containerRoot;
        }
        DKClearCoverLayersIfNeeded(containerRoot, kDKPanelCoverWalkDepth, NO);

        // 先摆输入栏，再按它实际盖住的那一段给主面板玻璃定高。
        DKSyncInputGlass(inputContainer, hostState);
        DKSyncPanelGlassHeight(hostState);
        if (newBinding) DKCommentLogPanel(controller, panel, inputContainer, panelGlass);
    }

    [CATransaction commit];

    if (panelGlass) {
        // 普通布局只检查当前三层材质。全局遍历保留给设置与场景外观变化。
        gGlassStyle = style;
        DKSyncSlotGlassAppearance(panel, style);
        DKSyncSlotGlassAppearance(inputContainer, style);
        DKSyncSlotGlassAppearance(gLastFieldSlot, style);
        DKMaterializeGlass(panelGlass, controller);
        if (DKViewIsVisible(inputContainer)) {
            DKMaterializeSlotGlass(inputContainer, controller);
            DKMaterializeSlotGlass(gLastFieldSlot, controller);
        }
        DKApplyEmoticonBars(inputContainer);
    }
}

static void DKCommentGlassRefreshAll(void) API_AVAILABLE(ios(26.0)) {
    gCoverSweepGeneration++;
    if (!DKCommentGlassEnabled()) {
        // 输入栏重建或控制器更换后，旧槽位可能已不在当前视图树内。
        for (UIView *slot in gGlassSlots.allObjects) DKDetachGlass(slot);
        for (UIView *host in gPanelHosts.allObjects) DKDetachPanelHost(host);
        DKRestoreAllCovers();
        DKRestoreAllFoldMasks();
        gLastPanelSlot = nil;
        gLastInputContainer = nil;
        gLastFieldSlot = nil;
        return;
    }
    NSArray<UIViewController *> *controllers = gCommentControllers.allObjects;
    for (UIViewController *controller in controllers) {
        if (controller.viewIfLoaded.window) DKCommentGlassSync(controller, @"settings_refresh");
    }
    if (gLastController.viewIfLoaded.window && ![controllers containsObject:gLastController]) {
        DKCommentGlassSync(gLastController, @"settings_last_controller");
    }
}

#pragma mark - Hook

%group DKCommentGlassHooks

%hook AWECommentContainerViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    DKCommentPadBackdropSync(self);
    if (@available(iOS 26.0, *)) DKCommentGlassSync(self, @"outer_will_appear");
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    DKCommentPadBackdropSync(self);
    if (@available(iOS 26.0, *)) DKCommentGlassSync(self, @"outer_did_appear");
}

- (void)viewDidLayoutSubviews {
    %orig;
    DKCommentPadBackdropSync(self);
    if (@available(iOS 26.0, *)) DKCommentGlassSync(self, @"outer_did_layout");
}

%end

%hook UIView

- (void)didAddSubview:(UIView *)subview {
    %orig;
    // 只标记已清扫过的评论容器，新增内容不触发全窗口或整张列表扫描。
    DKCommentCoverSweep *state = objc_getAssociatedObject(self, &kCoverSweepOwnerKey);
    if (!state || !state.root || [gGlassCarriers containsObject:subview]) return;
    state.generation = 0;
    state.inputSearchGeneration = 0;
    if (state.queued || !DKCommentGlassEnabled()) return;
    state.queued = YES;
    __weak UIView *weakRoot = state.root;
    dispatch_async(dispatch_get_main_queue(), ^{
        state.queued = NO;
        UIView *root = weakRoot;
        if (root.window && DKCommentGlassEnabled()) {
            DKClearCoverLayersIfNeeded(root, state.maxDepth, state.tracksHeight);
        }
    });
}

- (void)setBackgroundColor:(UIColor *)color {
    if (gWritingCoverState) { %orig; return; }
    BOOL cover = objc_getAssociatedObject(self, &kCoverOriginalColorKey) != nil;
    BOOL opaqueManaged = objc_getAssociatedObject(self, &kCoverOriginalOpaqueKey) != nil;
    BOOL slot = objc_getAssociatedObject(self, &kSlotOriginalColorKey) != nil;
    if (cover || opaqueManaged || slot) {
        // 原生后续的透明、nil、半透明写入同样是恢复基线，NSNull 区分 nil 与未接管。
        id baseline = color ?: NSNull.null;
        if (cover || opaqueManaged) objc_setAssociatedObject(self, &kCoverOriginalColorKey, baseline, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (slot) objc_setAssociatedObject(self, &kSlotOriginalColorKey, baseline, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (DKCommentGlassEnabled()) {
            BOOL suppress = DKColorIsOpaque(color)
                && (slot || DKColorIsNeutralBackdrop(color, self.traitCollection));
            if (suppress) {
                DKCommentLogBackdropWrite(self, YES);
                %orig(UIColor.clearColor);
            } else {
                if (!DKColorIsOpaque(color)) DKCommentLogBackdropWrite(self, NO);
                %orig;
            }
            return;
        }
    }
    %orig;
}

- (void)setOpaque:(BOOL)opaque {
    if (gWritingCoverState) { %orig; return; }
    if (objc_getAssociatedObject(self, &kCoverOriginalOpaqueKey)) {
        objc_setAssociatedObject(self, &kCoverOriginalOpaqueKey, @(opaque), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (DKCommentGlassEnabled()) {
            %orig(NO);
            return;
        }
    }
    %orig;
}

%end

%hook UIVisualEffectView

- (void)setEffect:(UIVisualEffect *)effect {
    if (!gWritingNativeBackdrop && objc_getAssociatedObject(self, &kNativeBackdropEffectKey) && DKCommentGlassEnabled()) {
        objc_setAssociatedObject(self, &kNativeBackdropEffectKey, effect ?: NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        %orig(nil);
        return;
    }
    %orig;
}

%end

%end

%group DKCommentGlassInnerHooks

%hook DKCommentGlassInner

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if (@available(iOS 26.0, *)) DKCommentGlassSync(self, @"inner_will_appear");
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (@available(iOS 26.0, *)) DKCommentGlassSync(self, @"inner_did_appear");
}

- (void)viewDidLayoutSubviews {
    %orig;
    if (@available(iOS 26.0, *)) DKCommentGlassSync(self, @"inner_did_layout");
}

%end

%end

// 键盘附件栏不在评论控制器视图树内，单独登记并在关闭还原时不重入同步。
// 只在功能开启时处理：关闭还原会把底色写回，引导栏的写入钩子不能在此再触发同步。
static void DKTrackEmoticonBar(UIView *bar) API_AVAILABLE(ios(26.0)) {
    if (!DKCommentGlassEnabled()) return;
    [gEmoticonBars addObject:bar];
    DKCommentPanelHostState *binding = DKVisibleInputBinding(bar.window.windowScene);
    DKApplyEmoticonBars(binding.input);
    // 常驻底栏被隐藏时回复态切出可能不触发容器布局，附件栏上屏且无输入栏玻璃时补同步一次。
    if (!binding) {
        for (UIViewController *controller in gCommentControllers.allObjects) {
            UIView *root = controller.viewIfLoaded;
            if (!root.window || root.window.windowScene != bar.window.windowScene || !DKViewChainVisible(root)) continue;
            DKCommentGlassSync(controller, @"emoticon_attachment");
        }
    }
}

%group DKCommentEmoticonHook

%hook AWECommentMiniEmoticonPanelView

- (void)layoutSubviews {
    %orig;
    if (@available(iOS 26.0, *)) DKTrackEmoticonBar(self);
}

%end

%end

// 发布引导栏在键盘弹出/收起时写入白底且晚于自身布局，在写入点登记并清底色。
%group DKCommentGuidanceHook

%hook AWECommentPublishGuidanceView

- (void)setBackgroundColor:(UIColor *)color {
    %orig;
    if (@available(iOS 26.0, *)) DKTrackEmoticonBar(self);
}

%end

%end

// 折叠会改变 Cell 高度并触发列表重排，在列表布局落定后幂等收敛折叠提示条。
%group DKCommentFoldHook

%hook UICollectionView

- (UICollectionViewCell *)dequeueReusableCellWithReuseIdentifier:(NSString *)identifier forIndexPath:(NSIndexPath *)indexPath {
    UICollectionViewCell *cell = %orig;
    // 复用后的内容在本轮布局落定后清扫一次。
    DKCommentCoverSweep *listState = objc_getAssociatedObject(self, &kCoverSweepKey);
    if (listState.owner) {
        DKCommentCoverSweep *state = objc_getAssociatedObject(cell.contentView, &kCoverSweepKey);
        if (state) state.generation = 0;
    }
    return cell;
}

- (void)layoutSubviews {
    %orig;
    // 列表复用、加载更多只布局 collection，不一定重新布局评论控制器。
    DKCommentCoverSweep *state = objc_getAssociatedObject(self, &kCoverSweepKey);
    UIView *managedSlot = state.owner;
    if (!managedSlot || !DKCommentGlassEnabled() || ![self isDescendantOfView:managedSlot]) return;
    DKSyncCommentList(self, managedSlot);
}

%end

%end

// 艾特面板全部子视图底色均取自 obtainPanelColor，从取色口返回透明即可覆盖所有子形态。
%group DKCommentSearchPanelHook

%hook AWECommentSearchViewController

- (id)obtainPanelColor {
    // 懒加载首次取色时视图尚未挂载到输入容器，按输入区玻璃在屏而非视图层级判定。
    return DKCommentGlassEnabled() && DKVisibleInputBinding(self.viewIfLoaded.window.windowScene) ? UIColor.clearColor : %orig;
}

%end

%end

// 关闭评论区不透明绘制优化实验，避免列表容器与文字视图被写入不透明底色遮挡玻璃。
%group DKCommentRenderOptimizeHook

%hook AWECommentABTestSettings

+ (BOOL)enableCommentRenderingOptimize:(id)context {
    if (DKCommentGlassEnabled()) {
        gRenderOptimizeBlocks++;
        return NO;
    }
    return %orig;
}

%end

%end

#pragma mark - 设置项注册

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    gGlassCarriers = [NSHashTable weakObjectsHashTable];
    gGlassSlots = [NSHashTable weakObjectsHashTable];
    gPanelHosts = [NSHashTable weakObjectsHashTable];
    gClearedCovers = [NSHashTable weakObjectsHashTable];
    gNativeBackdrops = [NSHashTable weakObjectsHashTable];
    gFoldMaskedViews = [NSHashTable weakObjectsHashTable];
    gEmoticonBars = [NSHashTable weakObjectsHashTable];
    gCommentControllers = [NSHashTable weakObjectsHashTable];

    DKSettingsRegister(DKKeyCommentGlass, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeGlassChoice(DKKeyCommentGlass, DKKeyCommentGlassClear, @"评论区液态玻璃", ^{
            void (^refresh)(void) = ^{
                DKCommentLogPanelSeen(nil, nil, @"settings_change", DKCommentGlassEnabled());
                DKCommentPadBackdropRefresh();
                if (@available(iOS 26.0, *)) {
                    DKCommentGlassRefreshAll();
                    UIView *slot = gLastPanelSlot;
                    UIUserInterfaceStyle current = gGlassStyle;
                    if (slot.window.windowScene) current = DKGlassStyleForView(slot);
                    else if (current == UIUserInterfaceStyleUnspecified && slot) current = DKGlassStyleForView(slot);
                    DKApplyGlassStyle(current, YES);
                }
            };
            if ([NSThread isMainThread]) refresh();
            else dispatch_async(dispatch_get_main_queue(), refresh);
        });
        return DKSettingsWithInfo(item,
            @"评论面板与输入框的材质：关闭时保持抖音原生样式；模糊玻璃使用系统 Regular；清透玻璃显示更多背后视频细节。");
    });

    if (DKGlassOSAvailable()) {
        %init(DKCommentGlassHooks);
        [NSNotificationCenter.defaultCenter addObserverForName:DKRuntimeConfigChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                if (@available(iOS 26.0, *)) DKCommentGlassRefreshAll();
            }];

        Class inner = NSClassFromString(kDKInnerControllerClass);
        if (inner && [inner isSubclassOfClass:UIViewController.class]) {
            %init(DKCommentGlassInnerHooks, DKCommentGlassInner=inner);
        }

        if (NSClassFromString(@"AWECommentMiniEmoticonPanelView")) {
            %init(DKCommentEmoticonHook);
        }

        // 引导栏无自有 setBackgroundColor:，须在 DKCommentGlassHooks 后初始化以转调已挂钩的 UIView 实现。
        if (NSClassFromString(@"AWECommentPublishGuidanceView")) {
            %init(DKCommentGuidanceHook);
        }

        %init(DKCommentFoldHook);

        Class searchPanel = NSClassFromString(@"AWECommentSearchViewController");
        if ([searchPanel instancesRespondToSelector:@selector(obtainPanelColor)]) {
            %init(DKCommentSearchPanelHook);
        }

        // 校验类与选择子存在再初始化，避免 internal generator 为缺失方法新增空转发实现。
        Class abTest = NSClassFromString(@"AWECommentABTestSettings");
        if ([abTest respondsToSelector:@selector(enableCommentRenderingOptimize:)]) {
            %init(DKCommentRenderOptimizeHook);
        }
    }
}

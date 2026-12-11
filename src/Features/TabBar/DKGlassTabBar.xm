#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
// DKGlassTabBar.xm — 悬浮玻璃底栏：自建 UITabBar 胶囊 + 独立拍摄圆键，镜像抖音底栏内容、选中态与角标。

#import "DKGlassTabBar.h"
#import "DKGlassPadElements.h"
#import "DKDoubleColumnFeed.h"
#import "DKPlaybackOverlay.h"
#import "DKAudioVisualizer.h"
#import "DKMusicDiscRadialMenu.h"
#import "DKPlusIcon.h"
#import "DKPrompt.h"
#import "DKRuntimeLog.h"
#import "DKRecentShareDiagnostics.h"
#import "DKQuickActionsMenu.h"
#import "DY778Avatar.h"
#import "DKTabBarAppearance.h"
#import "DKTabBarBackdrop.h"
#import "DKTabBarCollapse.h"
#import "DKTabBarCollapseGeometry.h"
#import "DKTabBarPageImmersion.h"
#import "DKTabBarIcons.h"
#import "DKTabBarRemoval.h"
#import "DouyinHeaders.h"
#import "DKAdjustRange.h"
#import "DKGlassGuard.h"
#import "DKImageOpaque.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"

#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <string.h>

static NSString *const kDKBadgeContainerClass = @"AWENormalModeTabBarBadgeContainerView";
static NSString *const kDKBadgeClass = @"DUXBadge";
// 悬浮胶囊底板：iOS 26 为该类本身，iOS 27 为其子类 _UITabBarItemPlatterView，isKindOfClass 均匹配。
static NSString *const kDKPlatterClass = @"UIKit._UITabBarPlatterView";
static NSString *const kDKTabButtonClass = @"_UITabButton";
static NSString *const kDKPlusClickSelector = @"plusTabBarButtonDidClick:";
static NSString *const kDKTabClickSelector = @"tabBarButtonDidTouchUpInside:gestureRecognizer:";

// 拍摄按钮的 type，不参与 selectedIndex。
static const long long kDKPlusButtonType = 2;
static const CGFloat kDKTitleFontSize = 15.0;
static const CGFloat kDKPlusKeyGap = 12.0;
static const CGFloat kDKPlusIconInset = 14.0;
static const CGFloat kDKPlusIconCustomInset = 7.0;
static const CGFloat kDKPlusIconCameraInset = 15.0;
static const CGFloat kDKItemIconSide = 26.0;
static const CGFloat kDKQuickPillWidthRatio = 1.72;
static const CGFloat kDKItemIconTextSide = 24.0;
// 收缩圆键未读红点直径（随宿主缩放）及相对图标边长的偏移比。
static const CGFloat kDKCollapseDotSide = 10.0;
static const CGPoint kDKCollapseDotIconOffsetRatio = {12.0 / 26.0, -11.0 / 26.0};
static const CGFloat kDKItemIconTextGap = 2.0;
static const CGFloat kDKItemCaptionFontSize = 10.0;
// 标题图最大宽度，超出时缩字以免压到邻项。
static const CGFloat kDKTitleMaxWidth = 64.0;
static const CGFloat kDKTitleMinFontSize = 11.0;
// platter 与 _UITabButton 测量就绪前的兜底几何。
static const CGFloat kDKPlatterFallbackHeight = 62.0;
static const CGFloat kDKPlatterFallbackInset = 21.0;
static const CGFloat kDKTabButtonFallbackWidth = 94.0;
static const CGFloat kDKTabButtonFallbackPad = 4.0;

#pragma mark - 状态

static UITabBar *gBar = nil;
static id gProxy = nil;
// 动态收缩开启时持有 gBar（仅挂载 view，不进入抖音控制器层级）；关闭时为 nil。
static UITabBarController *gBarHost = nil;
static DKTabBarCollapseSide gHostSide = DKTabBarCollapseSideOff;
static BOOL gCollapsed = NO;
static __weak UIView *gCollapsePlatter = nil;
static CGRect gCollapseFrame = {{0.0, 0.0}, {0.0, 0.0}};
static UIView *gCollapseDot = nil;
// UIKit 私有收缩入口未建立或签名变化时，使用同材质独立圆键。
static UIVisualEffectView *gFallbackCollapseKey = nil;
static UIImageView *gFallbackCollapseIcon = nil;
static UIButton *gFallbackCollapseHit = nil;
static UIView *gFallbackCollapseDot = nil;
static NSString *gFallbackCollapseIconSignature = nil;
static BOOL gUsingFallbackCollapse = NO;
static BOOL gFallbackCollapseTransitioning = NO;
static NSUInteger gCollapseTransitionGeneration = 0;
static UIViewPropertyAnimator *gFallbackCollapseAnimator = nil;
static UIView *gFallbackCollapseSnapshot = nil;
static CGSize gFallbackCollapseLayoutSize;
static NSArray<NSValue *> *gFallbackSideTransforms = nil;
static BOOL gCollapseSideAnimating = NO;
static void DKGlassStopFallbackAnimation(void);
static void DKGlassRestoreFallbackSides(void) API_AVAILABLE(ios(26.0));
// 以下三组与 gBar.items 同序等长：validIndex、对应抖音按钮、tabID（取不到为 NSNull）。
static NSArray<NSNumber *> *gItemKinds = nil;
static NSArray *gItemButtons = nil;
static NSArray *gItemTabIDs = nil;
static NSString *gSignature = nil;
static __weak AWENormalModeTabBar *gDouyinBar = nil;
static __weak UIWindowScene *gObservedScene = nil;

static UIVisualEffectView *gPlusKey = nil;
static UIImageView *gPlusIcon = nil;
// 新双色图标的青红层，垫在 gPlusIcon 下方。
static UIImageView *gPlusAccent = nil;
static DKPlusStyle gPlusStyleApplied = DKPlusStyleDefault;
static UIButton *gPlusHit = nil;
static __weak UIView *gPlusButton = nil;
static UIImage *gPlusSourceIcon = nil;

// 三段式的中段承载功能与分享，右段单列个人头像。
static UIVisualEffectView *gQuickPill = nil;
static UIButton *gQuickBoltBtn = nil;
static UIButton *gQuickPlaneBtn = nil;
static UIVisualEffectView *gProfileKey = nil;
static UIImageView *gProfileAvatar = nil;
static UIButton *gProfileHit = nil;
static __weak UIView *gProfileButton = nil;
static NSInteger gProfileKind = -1;
static BOOL gProfileAvatarLoaded = NO;
static BOOL gProfileSelected = NO;

UITabBar *DKGlassTabBarCurrent(void) {
    return gBar;
}

static UIView *DKGlassHostView(void) {
    return gBarHost ? gBarHost.view : gBar;
}

UIView *DKGlassBarHostCurrent(void) {
    return DKGlassHostView();
}

UIVisualEffectView *DKGlassPlusKeyCurrent(void) {
    return gPlusKey;
}

// 弱引用：UIKit 重建 platter 时自动置 nil。
static __weak UIView *gPlatter = nil;

UIView *DKGlassPlatterCurrent(void) {
    return gCollapsed ? nil : gPlatter;
}

#pragma mark - 小工具

static id DKGlassValue(id object, NSString *key) {
    if (!object || key.length == 0) return nil;
    @try {
        return [object valueForKey:key];
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static NSString *DKGlassButtonTitle(id button) {
    id inner = DKGlassValue(button, @"innerView");
    NSString *text = DKGlassValue(DKGlassValue(inner, @"label"), @"text");
    if (text.length > 0) return text;

    NSString *current = DKGlassValue(inner, @"currentTitleText");
    if (current.length > 0) return current;

    NSString *label = [button isKindOfClass:UIView.class] ? [(UIView *)button accessibilityLabel] : nil;
    return label.length > 0 ? label : nil;
}

static UITabBarController *DKGlassControllerForView(UIView *view) {
    for (UIResponder *responder = view.nextResponder; responder; responder = responder.nextResponder) {
        if ([responder isKindOfClass:UITabBarController.class]) return (UITabBarController *)responder;
    }
    return nil;
}

#pragma mark - 开关

static BOOL DKGlassTabBarEnabled(void) {
    return DKGlassOSAvailable() && DKPrefBool(DKKeyGlassTabBar);
}

static BOOL DKGlassTriPodEnabled(void) {
    return DKGlassTabBarEnabled() && DKPrefBool(DKKeyGlassTabBarTriPod);
}

BOOL DKGlassTabBarActive(void) {
    return DKGlassTabBarEnabled();
}

static BOOL DKGlassTabBarUsesClear(void) {
    return DKGlassOSAvailable() && DKPrefBool(DKKeyGlassTabBarClear);
}

// 缩放下限钳到 1%，避免 0 缩放产生不可逆变换。
static CGFloat DKGlassSizeFactor(NSString *key) {
    return MAX(DKAdjustValue(key), 1) / 100.0;
}

#pragma mark - 材质

// Clear 不响应 overrideUserInterfaceStyle，深色靠染色；Regular 靠 override，不叠加染色。
static UIGlassEffect *DKGlassMakeGlassEffect(UIUserInterfaceStyle style, BOOL interactive)
    API_AVAILABLE(ios(26.0)) {
    BOOL clear = DKGlassTabBarUsesClear();
    UIGlassEffect *effect = [UIGlassEffect effectWithStyle:
        clear ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
    if (clear) effect.tintColor = DKGlassTintForStyle(style);
    effect.interactive = interactive;
    return effect;
}

UIGlassEffect *DKGlassTabBarMakeEffect(UIUserInterfaceStyle style, BOOL interactive) {
    return DKGlassMakeGlassEffect(style, interactive);
}

// 悬浮胶囊材质由 platter.glassEffect 决定（UITabBarAppearance.backgroundEffect 不被悬浮布局读取）。
// glassEffect 为内部 copy 属性，首次探测失败即永久放弃；用关联对象缓存原厂材质与已装档位以便去重和还原。
static NSString *const kDKPlatterGlassKey = @"glassEffect";
static char kDKPlatterOriginalGlassKey;     // 首次接管前的原厂材质（可能 NSNull）
static char kDKPlatterAppliedStyleKey;      // 已装上的深浅档位；存在即本进程接管过这只 platter
static BOOL gPlatterGlassProbed = NO;
static BOOL gPlatterGlassSupported = NO;

static void DKGlassApplyPlatterGlass(UIView *platter, UIUserInterfaceStyle style)
    API_AVAILABLE(ios(26.0)) {
    if (!platter) return;
    NSNumber *applied = objc_getAssociatedObject(platter, &kDKPlatterAppliedStyleKey);

    if (!DKGlassTabBarUsesClear()) {
        if (!applied) return;                       // 没接管过，无需还原
        id original = objc_getAssociatedObject(platter, &kDKPlatterOriginalGlassKey);
        @try {
            [platter setValue:(original == NSNull.null ? nil : original)
                       forKey:kDKPlatterGlassKey];
        } @catch (__unused NSException *exception) {}
        objc_setAssociatedObject(platter, &kDKPlatterAppliedStyleKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(platter, &kDKPlatterOriginalGlassKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [platter setNeedsLayout];
        return;
    }

    // 同档跳过，避免重复触发系统重建材质。
    if (applied && applied.integerValue == (NSInteger)style) return;
    if (gPlatterGlassProbed && !gPlatterGlassSupported) return;

    id current = nil;
    @try {
        current = [platter valueForKey:kDKPlatterGlassKey];
    } @catch (__unused NSException *exception) {
        gPlatterGlassProbed = YES;      // 属性不在，永久放弃
        gPlatterGlassSupported = NO;
        return;
    }
    gPlatterGlassProbed = YES;
    gPlatterGlassSupported = YES;

    if (!objc_getAssociatedObject(platter, &kDKPlatterOriginalGlassKey)) {
        objc_setAssociatedObject(platter, &kDKPlatterOriginalGlassKey, current ?: NSNull.null,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    // 沿用原厂 interactive（默认 YES），保留胶囊按压与高亮动效。
    BOOL interactive = [current isKindOfClass:UIGlassEffect.class]
        ? ((UIGlassEffect *)current).interactive : YES;
    @try {
        [platter setValue:DKGlassMakeGlassEffect(style, interactive) forKey:kDKPlatterGlassKey];
    } @catch (__unused NSException *exception) {
        gPlatterGlassSupported = NO;
        return;
    }
    objc_setAssociatedObject(platter, &kDKPlatterAppliedStyleKey, @(style), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [platter setNeedsLayout];
}

NSString *DKGlassPlatterGlassStatus(void) {
    UIView *platter = gPlatter;
    if (!platter) return @"未尝试（platter 尚未建立）";
    if (gPlatterGlassProbed && !gPlatterGlassSupported) return @"属性不存在，已放弃——保持系统默认磨砂";
    NSNumber *applied = objc_getAssociatedObject(platter, &kDKPlatterAppliedStyleKey);
    if (!applied) {
        return DKGlassTabBarUsesClear() ? @"清透开关开启但尚未装上，下一次布局补"
                                        : @"清透开关关闭 · 系统默认磨砂";
    }
    UIUserInterfaceStyle style = (UIUserInterfaceStyle)applied.integerValue;
    UIColor *tint = DKGlassTintForStyle(style);
    return [NSString stringWithFormat:@"已改写 · Clear · %@档 · 染色 %@",
            style == UIUserInterfaceStyleDark ? @"深色" : @"浅色",
            tint ? tint.description : @"(nil，浅色档)"];
}

#pragma mark - 深浅色

// 抖音将 window.overrideUserInterfaceStyle 固定为浅色，系统深浅色真值须取自 UIWindowScene.traitCollection。
// override 驱动模板内容着色，Clear 玻璃明暗由染色决定。
static UIUserInterfaceStyle gGlassStyle = UIUserInterfaceStyleUnspecified;

static void DKGlassApplyStyle(UIUserInterfaceStyle style) API_AVAILABLE(ios(26.0)) {
    if (style == UIUserInterfaceStyleUnspecified || style == gGlassStyle) return;
    gGlassStyle = style;

    if (gBar) gBar.overrideUserInterfaceStyle = style;
    if (gPlusKey) {
        gPlusKey.overrideUserInterfaceStyle = style;
        gPlusKey.effect = DKGlassMakeGlassEffect(style, YES);
    }
    if (gQuickPill) {
        gQuickPill.overrideUserInterfaceStyle = style;
        gQuickPill.effect = DKGlassMakeGlassEffect(style, YES);
    }
    if (gProfileKey) {
        gProfileKey.overrideUserInterfaceStyle = style;
        gProfileKey.effect = DKGlassMakeGlassEffect(style, YES);
    }
    if (gFallbackCollapseKey) {
        gFallbackCollapseKey.overrideUserInterfaceStyle = style;
        if (gFallbackCollapseKey.effect) gFallbackCollapseKey.effect = DKGlassMakeGlassEffect(style, YES);
    }
    // trait 变化未必触发布局，主动触发 platter 材质重算。
    [gDouyinBar setNeedsLayout];
}

// 监听场景 trait 变化以即时切换深浅色。
static void DKGlassObserveStyle(UIView *host) API_AVAILABLE(ios(26.0)) {
    UIWindowScene *scene = host.window.windowScene;
    if (!scene || scene == gObservedScene) return;
    gObservedScene = scene;
    [scene registerForTraitChanges:@[ UITraitUserInterfaceStyle.class ]
                       withHandler:^(UIWindowScene *changed, __unused UITraitCollection *previous) {
        if (gBar) DKGlassApplyStyle(changed.traitCollection.userInterfaceStyle);
    }];
}

#pragma mark - 内容取色

// 内容黑白极性跟随页面底色（取自抖音选中按钮文字色），选中/未选中以浓度（100% / 60%）区分。
// 颜色直接渲染进 AlwaysOriginal 图，避免悬浮布局忽略 tint API 或继承宿主 tintColor。
static UIImage *DKGlassTitleImage(NSString *title, UIColor *color);

static UIUserInterfaceStyle gInkStyle = UIUserInterfaceStyleUnspecified;
// 宿主文字色指针缓存，避免逐帧重复解析。
static UIColor *gInkHostColor = nil;
static UIUserInterfaceStyle gInkHostStyle = UIUserInterfaceStyleUnspecified;
static BOOL gInkHostIsLight = NO;
// 诊断计数与取色来源，供状态接口输出。
static NSString *gInkSource = nil;
static NSUInteger gInkResolveCount = 0;    // 真正重新解析过宿主色的次数
static NSUInteger gInkApplyCount = 0;      // 档位真的变了、重渲染过标题图的次数
static NSUInteger gInkColorHits = 0;       // textColorChangedWithSelectedStatus: 命中次数
static NSUInteger gInkStatusHits = 0;      // tabbarStatusDidChanged:animated: 命中次数
// 已写入拍摄图标的极性档位，避免逐帧重写 tintColor。
static UIUserInterfaceStyle gPlusIconInkStyle = UIUserInterfaceStyleUnspecified;

// 未选中内容浓度（纯黑白 + 60% alpha，保证深浅底色下均有足够对比度）。
static const CGFloat kDKInkSecondaryAlpha = 0.60;

static UIColor *DKGlassInkColor(BOOL selected) {
    CGFloat white = (gInkStyle == UIUserInterfaceStyleDark) ? 1.0 : 0.0;
    return [UIColor colorWithWhite:white alpha:(selected ? 1.0 : kDKInkSecondaryAlpha)];
}

// 颜色改档与图标换样式共用；自定义图片保留原色。
static void DKGlassSyncPlusInk(void) {
    if (!gPlusIcon || gPlusIconInkStyle == gInkStyle || DKPlusCurrentStyle() == DKPlusStyleCustom) return;
    gPlusIconInkStyle = gInkStyle;
    gPlusIcon.tintColor = DKGlassInkColor(YES);
}

static UIImage *DKGlassItemImage(NSString *tabID, NSString *title, BOOL selected, UIColor *color);
static UIImage *DKGlassCircleImage(NSString *tabID);
static void DKGlassSyncFallbackCollapseIcon(void);

// 就地更新 image/selectedImage，避免重建 items 打断系统透镜动画。
static void DKGlassApplyItemImages(void) {
    if (!gBar) return;
    gFallbackCollapseIconSignature = nil;
    UIColor *selected = DKGlassInkColor(YES);
    UIColor *normal = DKGlassInkColor(NO);
    [gBar.items enumerateObjectsUsingBlock:^(UITabBarItem *item, NSUInteger index, __unused BOOL *stop) {
        NSString *title = item.accessibilityLabel;
        if (title.length == 0) return;
        id tabID = index < gItemTabIDs.count ? gItemTabIDs[index] : nil;
        if (![tabID isKindOfClass:NSString.class]) tabID = nil;
        // 收缩态圆键显示选中项图标，其余项保持原样。
        if (gCollapsed && !gUsingFallbackCollapse && item == gBar.selectedItem && (gProfileSelected || DKTabBarHasIcon(tabID))) {
            item.image = item.selectedImage = DKGlassCircleImage(gProfileSelected ? @"homepage_profile" : tabID);
            return;
        }
        item.image = DKGlassItemImage(tabID, title, NO, normal);
        item.selectedImage = gProfileSelected ? item.image
            : DKGlassItemImage(tabID, title, YES, selected);
    }];
    DKGlassSyncFallbackCollapseIcon();
}

// 读取抖音当前选中按钮文字色作为页面底色明暗判据（排除拍摄按钮，未选中按钮可能半透明）。
// 直接遍历按钮数组，以便在 DKGlassSyncItems 渲染标题图前先定极性。
static UIColor *DKGlassHostTitleColor(NSArray *buttons, NSInteger selectedIndex) {
    for (id button in buttons) {
        UIView *view = [button isKindOfClass:UIView.class] ? button : nil;
        if (!view || view.isHidden || !view.superview) continue;
        if ([DKGlassValue(button, @"type") longLongValue] == kDKPlusButtonType) continue;
        if ([DKGlassValue(button, @"validIndex") integerValue] != selectedIndex) continue;
        id inner = DKGlassValue(button, @"innerView");
        id color = DKGlassValue(DKGlassValue(inner, @"config"), @"textColor");
        if (![color isKindOfClass:UIColor.class]) color = DKGlassValue(DKGlassValue(inner, @"label"), @"textColor");
        return [color isKindOfClass:UIColor.class] ? color : nil;
    }
    return nil;
}

static UIUserInterfaceStyle DKGlassInkStyleFor(NSArray *buttons, NSInteger selectedIndex,
                                               UIUserInterfaceStyle fallback) {
    UIColor *host = DKGlassHostTitleColor(buttons, selectedIndex);
    if (!host) {
        gInkSource = @"宿主文字色取不到，回落场景 trait";
        return gInkStyle != UIUserInterfaceStyleUnspecified ? gInkStyle : fallback;
    }
    if (host == gInkHostColor && fallback == gInkHostStyle) {
        return gInkHostIsLight ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
    }

    // 宿主给的可能是动态色，按当前场景解析后才是真值。
    UIColor *resolved = [host resolvedColorWithTraitCollection:
        [UITraitCollection traitCollectionWithUserInterfaceStyle:fallback]];
    // 切页淡出过渡帧不作为极性样本。
    if (CGColorGetAlpha(resolved.CGColor) < 0.5) {
        gInkSource = [NSString stringWithFormat:@"样本 alpha 过低（%@），保持上次结论", resolved];
        return gInkStyle != UIUserInterfaceStyleUnspecified ? gInkStyle : fallback;
    }

    gInkHostColor = host;
    gInkHostStyle = fallback;
    gInkHostIsLight = DKGlassColorIsInk(resolved);
    gInkSource = [NSString stringWithFormat:@"宿主文字色 %@", resolved];
    gInkResolveCount++;
    return gInkHostIsLight ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
}

static void DKGlassApplyInk(UIUserInterfaceStyle style) {
    // 仅在 gBar 存在时记录档位，避免空写后下次同档跳过。
    if (style == UIUserInterfaceStyleUnspecified || !gBar || style == gInkStyle) return;
    gInkStyle = style;
    gInkApplyCount++;
    UIColor *ink = DKGlassInkColor(YES);
    gQuickBoltBtn.tintColor = ink;
    gQuickPlaneBtn.tintColor = ink;
    gProfileAvatar.tintColor = ink;
    gProfileAvatar.layer.borderColor = ink.CGColor;
    DKGlassApplyItemImages();
    DKGlassSyncPlusInk();
}

NSString *DKGlassInkStatus(void) {
    if (gInkStyle == UIUserInterfaceStyleUnspecified) return @"未判定（功能关闭或尚未布局）";
    return [NSString stringWithFormat:
            @"底色%@ · 选中 %@ · 未选中 %@\n"
            @"                       依据：%@\n"
            @"                       事件：写色 %lu · 状态变 %lu · 重新解析 %lu · 改档 %lu",
            gInkStyle == UIUserInterfaceStyleDark ? @"偏暗（内容用白）" : @"偏亮（内容用黑）",
            DKGlassInkColor(YES), DKGlassInkColor(NO), gInkSource ?: @"(无)",
            (unsigned long)gInkColorHits, (unsigned long)gInkStatusHits,
            (unsigned long)gInkResolveCount, (unsigned long)gInkApplyCount];
}

#pragma mark - 标题图

// 悬浮布局按「图标在上、标题在下」排版且忽略 titlePositionAdjustment 与 unselectedItemTintColor；
// 将标题烤色渲染为 AlwaysOriginal 图标（title 置空）以实现居中与双态浓度区分。
static UIImage *DKGlassTitleImage(NSString *title, UIColor *color) {
    UIFont *font = [UIFont systemFontOfSize:kDKTitleFontSize weight:UIFontWeightSemibold];
    CGFloat width = [title sizeWithAttributes:@{ NSFontAttributeName: font }].width;
    if (width > kDKTitleMaxWidth) {
        CGFloat fontSize = MAX(kDKTitleMinFontSize, floor(kDKTitleFontSize * kDKTitleMaxWidth / width));
        font = [UIFont systemFontOfSize:fontSize weight:UIFontWeightSemibold];
    }
    NSDictionary *attributes = @{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: color
    };
    CGSize size = [title sizeWithAttributes:attributes];
    size.width = ceil(size.width);
    size.height = ceil(size.height);

    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.preferredFormat;
    format.opaque = NO;
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format]
        imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
            [title drawAtPoint:CGPointZero withAttributes:attributes];
        }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

// 「图标+文字」：图标在上、10pt 文字在下合成一张图，交给系统当图标居中；文字宽度同样受邻项间距限制。
static UIImage *DKGlassIconCaptionImage(UIImage *icon, NSString *title, UIColor *color) {
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.alignment = NSTextAlignmentCenter;
    paragraph.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *attributes = @{
        NSFontAttributeName: [UIFont systemFontOfSize:kDKItemCaptionFontSize weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: color,
        NSParagraphStyleAttributeName: paragraph
    };
    CGSize textSize = [title sizeWithAttributes:attributes];
    CGFloat side = kDKItemIconTextSide;
    CGFloat width = ceil(MAX(side, MIN(textSize.width, kDKTitleMaxWidth)));
    CGFloat textHeight = ceil(textSize.height);
    CGSize size = CGSizeMake(width, side + kDKItemIconTextGap + textHeight);

    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.preferredFormat;
    format.opaque = NO;
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format]
        imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
            [icon drawInRect:CGRectMake((width - side) / 2.0, 0, side, side)];
            [title drawWithRect:CGRectMake(0, side + kDKItemIconTextGap, width, textHeight)
                        options:NSStringDrawingUsesLineFragmentOrigin attributes:attributes context:nil];
        }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

// 按底栏样式出一张 item 图，颜色烤进图里（悬浮 provider 不采纳 tint）。表外 tabID 回落标题图。
static UIImage *DKGlassCircleImage(NSString *tabID) {
    CGFloat side = DKTabBarCurrentStyle() == DKTabBarStyleIconText ? kDKItemIconTextSide : kDKItemIconSide;
    return [DKTabBarIconTemplate(tabID, YES, side)
        imageWithTintColor:DKGlassInkColor(YES) renderingMode:UIImageRenderingModeAlwaysOriginal];
}

static void DKGlassSyncFallbackCollapseIcon(void) {
    if (!gFallbackCollapseIcon) return;
    UITabBarItem *item = gBar.selectedItem;
    NSUInteger index = item ? [gBar.items indexOfObjectIdenticalTo:item] : NSNotFound;
    id tabID = index < gItemTabIDs.count ? gItemTabIDs[index] : nil;
    if (![tabID isKindOfClass:NSString.class]) tabID = nil;
    if (gProfileSelected) tabID = @"homepage_profile";
    NSString *title = gProfileSelected ? @"我" : item.accessibilityLabel;
    NSString *signature = [NSString stringWithFormat:@"%@|%@|%ld|%ld", tabID ?: @"", title ?: @"", (long)gInkStyle, (long)DKTabBarCurrentStyle()];
    if ([gFallbackCollapseIconSignature isEqualToString:signature]) return;
    gFallbackCollapseIconSignature = signature;
    UIImage *image = DKTabBarHasIcon(tabID) ? DKGlassCircleImage(tabID) : item.selectedImage ?: item.image;
    gFallbackCollapseIcon.image = image ?: [UIImage systemImageNamed:@"house.fill"];
    gFallbackCollapseIcon.tintColor = DKGlassInkColor(YES);
    gFallbackCollapseHit.accessibilityLabel = title.length
        ? [NSString stringWithFormat:@"展开底栏，当前%@", title] : @"展开底栏";
}

static UIImage *DKGlassItemImage(NSString *tabID, NSString *title, BOOL selected, UIColor *color) {
    if (DKGlassTriPodEnabled() && DKTabBarHasIcon(tabID)) {
        // 三段式底栏采用简洁单图标，首页选中时使用抖音标志红突出显示
        UIColor *tint = (selected && [tabID isEqualToString:@"homepage_home"])
            ? [UIColor colorWithRed:1.0 green:0.17 blue:0.33 alpha:1.0]
            : color;
        return [DKTabBarIconTemplate(tabID, selected, kDKItemIconSide)
            imageWithTintColor:tint renderingMode:UIImageRenderingModeAlwaysOriginal];
    }
    DKTabBarStyle style = DKTabBarCurrentStyle();
    if (style != DKTabBarStyleDefault && DKTabBarHasIcon(tabID)) {
        CGFloat side = style == DKTabBarStyleIcon ? kDKItemIconSide : kDKItemIconTextSide;
        UIImage *icon = [DKTabBarIconTemplate(tabID, selected, side)
            imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
        return style == DKTabBarStyleIcon ? icon : DKGlassIconCaptionImage(icon, title, color);
    }
    return DKGlassTitleImage(title, color);
}

#pragma mark - 拍摄图标

// 读取抖音拍摄按钮当前显示的源图标。
static UIImage *DKGlassPlusSourceIcon(UIView *button) {
    for (UIView *subview in button.subviews) {
        if (![subview isKindOfClass:UIImageView.class]) continue;
        UIImage *image = ((UIImageView *)subview).image;
        if (image) return image;
    }
    return nil;
}

// 裁掉源图四周透明留白，使字形在圆键内自适应居中。
static UIImage *DKGlassTrimTransparent(UIImage *image) {
    CGRect opaque = DKImageOpaquePixelRect(image);
    if (CGRectIsNull(opaque)) return image;   // 无位图或整张全透明，原样返回

    CGImageRef cropped = CGImageCreateWithImageInRect(image.CGImage, opaque);
    if (!cropped) return image;

    UIImage *result = [UIImage imageWithCGImage:cropped
                                          scale:image.scale
                                    orientation:image.imageOrientation];
    CGImageRelease(cropped);
    return result;
}

// 拍摄图标内缩按「拍摄键大小」等比缩放。
CGFloat DKGlassPlusIconInset(void) {
    CGFloat inset = kDKPlusIconInset;
    switch (DKPlusCurrentStyle()) {
        case DKPlusStyleCustom: inset = kDKPlusIconCustomInset; break;
        case DKPlusStyleCamera:
        case DKPlusStyleBrand: inset = kDKPlusIconCameraInset; break;
        case DKPlusStyleDefault: break;
    }
    return inset * DKGlassSizeFactor(DKKeyGlassTabBarPlusSize);
}

static void DKGlassSyncPlusIcon(UIView *button) {
    DKPlusStyle style = DKPlusCurrentStyle();
    if (style != gPlusStyleApplied) {
        gPlusStyleApplied = style;
        gPlusSourceIcon = nil;
        gPlusIconInkStyle = UIUserInterfaceStyleUnspecified;
    }
    BOOL brand = style == DKPlusStyleBrand;
    if (gPlusAccent.isHidden == brand) gPlusAccent.hidden = !brand;

    // 自定义圆形图保留原色与既有圆外留白，跳过模板化与裁边。
    if (style == DKPlusStyleCustom) {
        UIImage *custom = DKPlusIconCustom();
        if (custom == gPlusSourceIcon) return;
        gPlusSourceIcon = custom;
        gPlusIcon.image = custom;
        return;
    }

    DKGlassSyncPlusInk();

    if (style == DKPlusStyleCamera || brand) {
        CGFloat side = CGRectGetWidth(gPlusIcon.bounds);
        UIImage *body = DKTabBarCameraTemplate(side);
        if (gPlusIcon.image != body) gPlusIcon.image = body;
        UIImage *accent = brand ? DKTabBarCameraAccent(side) : nil;
        if (gPlusAccent.image != accent) gPlusAccent.image = accent;
        gPlusSourceIcon = nil;
        return;
    }

    UIImage *source = DKGlassPlusSourceIcon(button);
    if (!source || source == gPlusSourceIcon) return;
    gPlusSourceIcon = source;
    gPlusIcon.image = [DKGlassTrimTransparent(source)
        imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

#pragma mark - 点击转发

@interface DKGlassTabBarProxy : NSObject <UITabBarDelegate, UITabBarControllerDelegate>
- (void)plusKeyDidTap;
- (void)openSettings;
- (void)profileDidLongPress:(UILongPressGestureRecognizer *)gesture;
- (void)quickBoltDidTap;
- (void)quickBoltDidDoubleTap:(UITapGestureRecognizer *)gesture;
- (BOOL)quickBoltCaptureAccessibilityAction:(UIAccessibilityCustomAction *)action;
- (void)quickBoltDidLongPress:(UILongPressGestureRecognizer *)gesture;
- (void)quickPlaneDidTap;
- (void)profileKeyDidTap;
- (void)expandCollapsedBar;
@end

@interface DKGlassQuickButton : UIButton
@property (nonatomic, weak) DKGlassTabBarProxy *activationTarget;
@end

@implementation DKGlassQuickButton
- (BOOL)accessibilityActivate {
    DKGlassTabBarProxy *target = self.activationTarget;
    if (!target) return NO;
    [target quickBoltDidTap];
    return YES;
}
@end

@implementation DKGlassTabBarProxy

- (void)expandCollapsedBar { DKGlassTabBarSetCollapsed(NO); }

// 拍摄不是页面，走抖音自己的拍摄回调，传它自己的按钮。
- (void)plusKeyDidTap {
    UITabBarController *controller = gDouyinBar ? DKGlassControllerForView(gDouyinBar) : DKGlassControllerForView(gPlusKey);
    UIView *button = gPlusButton;
    // 视觉上移除拍摄键时，仍可用原生按钮作为拍摄回调的参数。
    if (!button || (gDouyinBar && ![button isDescendantOfView:gDouyinBar])) {
        button = nil;
        for (id candidate in DKGlassValue(gDouyinBar, @"tabBarButtons")) {
            if (![candidate isKindOfClass:UIView.class] || ![candidate superview]) continue;
            if ([DKGlassValue(candidate, @"type") longLongValue] == kDKPlusButtonType) {
                button = candidate;
                break;
            }
        }
    }
    SEL selector = NSSelectorFromString(kDKPlusClickSelector);
    if (controller && button && [controller respondsToSelector:selector]) {
        DKRuntimeLogEvent(@"tab_bar", @"capture_open", @{@"controller_class": NSStringFromClass(controller.class), @"button_hidden": @(button.hidden)});
        ((void (*)(id, SEL, id))objc_msgSend)(controller, selector, button);
        return;
    }
    DKPromptContent *content = [DKPromptContent new];
    content.title = @"当前页面无法打开拍摄，请返回首页重试";
    DKRuntimeLogEvent(@"tab_bar", @"capture_unavailable", @{@"controller_found": @(controller != nil), @"button_found": @(button != nil), @"selector_available": @([controller respondsToSelector:selector])});
    content.tone = DKPromptToneInformation;
    DKPromptPostResult(content, DKPromptSceneForResponder(gDouyinBar), @"tripod_capture");
}

- (void)openSettings {
    UITabBarController *controller = gDouyinBar ? DKGlassControllerForView(gDouyinBar) : nil;
    if (controller) DKSettingsOpenMain(controller);
}

- (void)quickBoltDidTap {
    UITabBarController *controller = gDouyinBar ? DKGlassControllerForView(gDouyinBar) : nil;
    __weak DKGlassTabBarProxy *weakSelf = self;
    DKQuickActionsMenuPresent(gQuickBoltBtn, controller, ^{ [weakSelf openSettings]; }, ^{ [weakSelf plusKeyDidTap]; });
}

- (void)quickBoltDidDoubleTap:(UITapGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateRecognized) [self plusKeyDidTap];
}

- (BOOL)quickBoltCaptureAccessibilityAction:(UIAccessibilityCustomAction *)action {
    [self plusKeyDidTap];
    return YES;
}

- (void)quickBoltDidLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    double speed = DKMusicDiscCyclePlaybackSpeed(nil);
    UIWindowScene *scene = DKPromptSceneForResponder(gDouyinBar);
    DKPromptContent *c = [DKPromptContent new];
    c.icon = [UIImage systemImageNamed:@"bolt.fill"];
    c.title = [NSString stringWithFormat:@"播放倍速 %.2gx", speed];
    c.tone = DKPromptToneInformation;
    DKPromptPostResult(c, scene, @"tripod_speed");
}

- (void)quickPlaneDidTap {
    UIWindowScene *scene = DKPromptSceneForResponder(gDouyinBar);
    DKRecentShareCaptureDiagnostics();
    DKRuntimeLogEvent(@"tab_bar", @"recent_share_not_ready", @{});
    DKPromptContent *content = [DKPromptContent new];
    content.title = @"暂时无法获取最近分享对象";
    content.subtitle = @"正常使用原生入口分享一次视频后，再导出诊断日志。";
    content.tone = DKPromptToneInformation;
    DKPromptPostResult(content, scene, @"tripod_recent_share");
}

- (void)profileDidLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) [self openSettings];
}

- (void)profileKeyDidTap {
    UITabBarController *controller = gDouyinBar ? DKGlassControllerForView(gDouyinBar) : nil;
    if (!controller || !gProfileButton) return;
    SEL selector = NSSelectorFromString(kDKTabClickSelector);
    if ([controller respondsToSelector:selector]) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(controller, selector, gProfileButton,
                                                  DKGlassValue(gProfileButton, @"singleTapGes"));
    }
}

- (void)tabBar:(UITabBar *)tabBar didSelectItem:(UITabBarItem *)item {
    [self forwardSelectionAtIndex:[tabBar.items indexOfObjectIdenticalTo:item]];
}

- (void)tabBarController:(UITabBarController *)tabBarController
 didSelectViewController:(UIViewController *)viewController {
    [self forwardSelectionAtIndex:[tabBarController.viewControllers indexOfObjectIdenticalTo:viewController]];
}

// 从抖音底栏取控制器：玻璃底栏向上会先遇到 gBarHost。
- (void)forwardSelectionAtIndex:(NSUInteger)index {
    UITabBarController *controller = gDouyinBar ? DKGlassControllerForView(gDouyinBar) : nil;
    if (!controller || index == NSNotFound || index >= gItemButtons.count) return;

    id button = gItemButtons[index];
    // 必须走抖音按钮点击回调并回传原手势，直接改 selectedIndex 不会切页。
    SEL selector = NSSelectorFromString(kDKTabClickSelector);
    if ([controller respondsToSelector:selector]) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(controller, selector, button,
                                                  DKGlassValue(button, @"singleTapGes"));
    }
}

@end

#pragma mark - 未读角标镜像

// 读抖音按钮当前的角标。走子视图扫描而不是 badge / badgeContainerView 属性：那两个 getter
// 可能懒建对象，而这里是逐帧路径，只读不建才安全。
static NSString *DKGlassBadgeValue(id button) {
    if (![button isKindOfClass:UIView.class]) return nil;

    UIView *badge = nil;
    for (UIView *container in ((UIView *)button).subviews) {
        if (![NSStringFromClass(container.class) isEqualToString:kDKBadgeContainerClass]
            || container.isHidden || container.alpha < 0.01) {
            continue;
        }
        for (UIView *candidate in container.subviews) {
            // 尺寸也要判：抖音会把角标留在树里收成零尺寸，那不算「有角标」。
            if ([NSStringFromClass(candidate.class) isEqualToString:kDKBadgeClass]
                && !candidate.isHidden && candidate.alpha >= 0.01
                && !CGRectIsEmpty(candidate.bounds)) {
                badge = candidate;
                break;
            }
        }
        if (badge) break;
    }
    if (!badge) return nil;

    NSString *text = DKGlassValue(badge, @"badgeText");
    if (text.length > 0) return text;                      // 抖音自己给的文案，如 "99+"
    unsigned long long count = [DKGlassValue(badge, @"badgeNumber") unsignedLongLongValue];
    if (count > 0) return @(count).stringValue;
    return @"";                                            // 有角标但无数字 → 纯红点
}

// badgeValue 交给系统渲染即得 iOS 26 悬浮胶囊里的原生红点，badgeColor 留 nil 用系统默认色。
// 圆键上的系统角标始终隐藏（见 DKGlassPlaceCollapsePlatter），未读红点按设置显示。
static void DKGlassSyncBadges(void) {
    NSUInteger count = MIN(gItemButtons.count, gBar.items.count);
    BOOL unread = NO;
    for (NSUInteger i = 0; i < count; i++) {
        UITabBarItem *item = gBar.items[i];
        NSString *value = DKGlassBadgeValue(gItemButtons[i]);
        unread = unread || value != nil;
        NSString *current = item.badgeValue;
        if (current != value && ![current isEqualToString:value]) item.badgeValue = value;
    }
    BOOL hideDot = !unread || DKPrefBool(DKKeyGlassTabBarCollapseHideDot);
    if (gCollapseDot.hidden != hideDot) gCollapseDot.hidden = hideDot;
    if (gFallbackCollapseDot.hidden != hideDot) gFallbackCollapseDot.hidden = hideDot;
}

#pragma mark - 内容镜像

// 控制器管理的 UITabBar 不允许直接写 items，走占位页面；占位页不显示内容、不接收触摸。
static void DKGlassInstallItems(NSArray<UITabBarItem *> *items) {
    if (!gBarHost) {
        gBar.items = items;
        return;
    }
    NSMutableArray<UIViewController *> *pages = [NSMutableArray arrayWithCapacity:items.count];
    for (UITabBarItem *item in items) {
        UIViewController *page = [[UIViewController alloc] init];
        page.tabBarItem = item;
        page.view.userInteractionEnabled = NO;
        [pages addObject:page];
    }
    gBarHost.viewControllers = pages;
}

// 抖音的按钮数组就是视觉顺序：拍摄入口按 type 单独交给圆键，其余按 validIndex 映射到 tab。
// 先算内容签名，没变就不碰 items——渲染标题图不便宜，而本函数每次底栏布局都跑。
// 返回值表示 items 是否真的重建过。
static BOOL DKGlassSyncItems(UITabBarController *controller, NSArray *buttons) {
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    NSMutableArray<NSNumber *> *kinds = [NSMutableArray array];
    NSMutableArray *mirrored = [NSMutableArray array];
    NSMutableArray *tabIDs = [NSMutableArray array];
    // 底栏样式与三段式开关进签名：换样式即重建 items、重新出图。
    BOOL triPod = DKGlassTriPodEnabled();
    NSMutableString *signature = [NSMutableString stringWithFormat:@"style%ld|tri%d|", (long)DKTabBarCurrentStyle(), triPod];
    UIView *plus = nil;
    UIView *profileBtn = nil;
    NSInteger profileKind = -1;

    for (id button in buttons) {
        UIView *view = [button isKindOfClass:UIView.class] ? button : nil;
        // 源按钮的 opacity 会被本功能置零，不能作为存在性信号；显隐与父视图关系保留原始语义。
        if (!view || view.isHidden || !view.superview) continue;

        if ([DKGlassValue(button, @"type") longLongValue] == kDKPlusButtonType) {
            plus = view;
            continue;                  // 拍摄不进胶囊，见 DKGlassMakePlusKey
        }

        NSString *title = DKGlassButtonTitle(button);
        if (title.length == 0) continue;

        NSInteger kind = [DKGlassValue(button, @"validIndex") integerValue];
        NSString *tabID = DKTabBarButtonTabID(button);
        if (triPod && [tabID isEqualToString:@"homepage_profile"]) {
            profileBtn = view;
            profileKind = kind;
            continue;                  // 三段式底栏将「我」独立到最右侧头像圆钮
        }
        [titles addObject:title];
        [kinds addObject:@(kind)];
        [mirrored addObject:button];
        [tabIDs addObject:tabID ?: (id)NSNull.null];
        // tabID 取没取到也进签名：映射表晚于首轮布局就绪时，取到后要补出图标。
        [signature appendFormat:@"%@:%ld:%@|", title, (long)kind, tabID ?: @"-"];
    }

    gPlusButton = plus;
    gProfileButton = profileBtn;
    gProfileKind = profileKind;
    BOOL profileSelected = triPod && profileBtn && (NSInteger)controller.selectedIndex == profileKind;
    BOOL profileChanged = gProfileSelected != profileSelected;
    gProfileSelected = profileSelected;
    if (profileChanged) gProfileAvatar.layer.borderWidth = profileSelected ? 1.8 : 0.0;

    if (mirrored.count == 0) return NO;
    // 按钮引用每次都刷新：抖音可能重建出标题相同的新按钮，签名察觉不到，
    // 拿着旧对象转发点击就会落空。items 与它同序等长，只在签名变化时才重建。
    gItemButtons = mirrored;

    BOOL rebuilt = ![signature isEqualToString:gSignature];
    if (rebuilt) {
        NSMutableArray<UITabBarItem *> *items = [NSMutableArray arrayWithCapacity:titles.count];
        [titles enumerateObjectsUsingBlock:^(NSString *title, NSUInteger index, __unused BOOL *stop) {
            // 标题走 image 槽（见 DKGlassTitleImage），title 置空，否则系统还会再排一行标签。
            // 图交给 DKGlassApplyItemImages 按极性统一渲染，选中与未选中各一张。
            UITabBarItem *item = [[UITabBarItem alloc] initWithTitle:nil image:nil
                                                                 tag:(NSInteger)index];
            item.accessibilityLabel = title;   // 标题不再是文字，旁白与探针都靠它认人
            [items addObject:item];
        }];
        DKGlassInstallItems(items);
        gItemKinds = kinds;
        gItemTabIDs = tabIDs;
        gSignature = [signature copy];
        DKGlassApplyItemImages();
    } else if (profileChanged) {
        DKGlassApplyItemImages();
    }

    NSUInteger current = [gItemKinds indexOfObject:@((NSInteger)controller.selectedIndex)];
    if (current != NSNotFound && current < gBar.items.count) {
        if (gBarHost) {
            if (gBarHost.selectedIndex != current) {
                gBarHost.selectedIndex = current;
                if (gCollapsed) DKGlassApplyItemImages();
            }
        } else {
            UITabBarItem *item = gBar.items[current];
            if (gBar.selectedItem != item) gBar.selectedItem = item;
        }
    } else if (!gBarHost && gBar.selectedItem) {
        gBar.selectedItem = nil;
    }

    DKGlassSyncBadges();
    DKGlassSyncFallbackCollapseIcon();
    return rebuilt;
}

// 外部写标题、隐红点发生在按钮的子视图里，而 UIKit 布局遍历父先子后，底栏那一轮读到的必是
// 改写前的旧值；改标题本身不触发重排，不补读就会一直停在旧内容。延到主队列、等整轮布局
// 结束再读，避免依赖外部 hook 的加载顺序；gPendingMirror 让一轮布局最多排一次。
static BOOL gPendingMirror = NO;

static void DKGlassScheduleMirror(void) {
    if (gPendingMirror || !gBar) return;
    gPendingMirror = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        gPendingMirror = NO;
        AWENormalModeTabBar *bar = gDouyinBar;
        UITabBarController *controller = bar ? DKGlassControllerForView(bar) : nil;
        if (!gBar || !controller) return;
        // 内容没变时纯空转；变了才重建 items，并要求底栏重排一次几何——胶囊宽度归 UIKit 算，
        // 圆键位置得跟着它走。签名收敛后不再标脏，不会形成布局环。
        // 取色排在同步之前：标题图要按极性渲染，极性得先定下来。
        NSArray *buttons = DKGlassValue(bar, @"tabBarButtons");
        DKGlassApplyInk(DKGlassInkStyleFor(buttons, (NSInteger)controller.selectedIndex,
                                           gGlassStyle));
        if (DKGlassSyncItems(controller, buttons)) [bar setNeedsLayout];
    });
}

#pragma mark - 拍摄圆键

// 与底栏图标共用 26 pt 画布，按不透明边界统一 SF Symbol 的可视高度。
static UIImage *DKGlassQuickIcon(NSString *name) {
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration
        configurationWithPointSize:kDKItemIconSide weight:UIImageSymbolWeightSemibold];
    UIImage *symbol = [UIImage systemImageNamed:name withConfiguration:configuration];
    if (!symbol) return nil;
    if (!symbol.CGImage) {
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:symbol.size];
        UIImage *source = symbol;
        symbol = [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
            [source drawInRect:(CGRect){CGPointZero, source.size}];
        }];
    }
    CGRect pixels = DKImageOpaquePixelRect(symbol);
    if (!symbol.CGImage || CGRectIsNull(pixels) || CGRectIsEmpty(pixels)) return symbol;
    CGImageRef cropped = CGImageCreateWithImageInRect(symbol.CGImage, pixels);
    if (!cropped) return symbol;
    UIImage *body = [UIImage imageWithCGImage:cropped scale:symbol.scale orientation:UIImageOrientationUp];
    CGImageRelease(cropped);
    CGFloat visibleSide = kDKItemIconSide * 0.8;
    CGFloat factor = visibleSide / MAX(body.size.width, body.size.height);
    CGSize size = CGSizeMake(body.size.width * factor, body.size.height * factor);
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.preferredFormat;
    format.opaque = NO;
    UIImage *image = [[[UIGraphicsImageRenderer alloc]
        initWithSize:CGSizeMake(kDKItemIconSide, kDKItemIconSide) format:format]
        imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
            [body drawInRect:CGRectMake((kDKItemIconSide - size.width) * 0.5,
                                       (kDKItemIconSide - size.height) * 0.5, size.width, size.height)];
        }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

// interactive 是玻璃自带的按压反馈，无需自绘；capsuleConfiguration 作用在正方形 frame 上即为正圆。
// 触发用铺满的透明 UIButton：touchUpInside 同时满足轻点触发与长按后松手仍触发。
// 材质必须与胶囊同档，否则会出现胶囊清透、圆键磨砂的割裂。
static UIVisualEffectView *DKGlassMakePlusKey(id target) API_AVAILABLE(ios(26.0)) {
    UIVisualEffectView *key =
        [[UIVisualEffectView alloc] initWithEffect:DKGlassMakeGlassEffect(gGlassStyle, YES)];
    key.cornerConfiguration = [UICornerConfiguration capsuleConfiguration];

    gPlusAccent = [[UIImageView alloc] init];
    gPlusAccent.contentMode = UIViewContentModeScaleAspectFit;
    gPlusAccent.hidden = YES;
    [key.contentView addSubview:gPlusAccent];

    gPlusIcon = [[UIImageView alloc] init];
    gPlusIcon.contentMode = UIViewContentModeScaleAspectFit;
    [key.contentView addSubview:gPlusIcon];

    gPlusHit = [UIButton buttonWithType:UIButtonTypeCustom];
    [gPlusHit addTarget:target action:@selector(plusKeyDidTap)
       forControlEvents:UIControlEventTouchUpInside];
    [key.contentView addSubview:gPlusHit];
    return key;
}

static UIVisualEffectView *DKGlassMakeQuickPill(id target) API_AVAILABLE(ios(26.0)) {
    UIVisualEffectView *pill =
        [[UIVisualEffectView alloc] initWithEffect:DKGlassMakeGlassEffect(gGlassStyle, YES)];
    pill.cornerConfiguration = [UICornerConfiguration capsuleConfiguration];

    DKGlassQuickButton *bolt = [[DKGlassQuickButton alloc] initWithFrame:CGRectZero];
    bolt.activationTarget = target;
    gQuickBoltBtn = bolt;
    [gQuickBoltBtn setImage:DKGlassQuickIcon(@"bolt.fill") forState:UIControlStateNormal];
    gQuickBoltBtn.tintColor = DKGlassInkColor(YES);
    gQuickBoltBtn.accessibilityLabel = @"作品工具";
    gQuickBoltBtn.accessibilityHint = @"激活打开液态玻璃菜单，可下载视频和音频、复制文案、进入设置或拍摄";
    gQuickBoltBtn.accessibilityCustomActions = @[
        [[UIAccessibilityCustomAction alloc] initWithName:@"打开拍摄" target:target
                                                selector:@selector(quickBoltCaptureAccessibilityAction:)]
    ];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:target action:@selector(quickBoltDidTap)];
    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:target action:@selector(quickBoltDidDoubleTap:)];
    doubleTap.numberOfTapsRequired = 2;
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(quickBoltDidLongPress:)];
    lp.minimumPressDuration = 0.35;
    // 等待双击/长按判定，避免第一次轻点先打开菜单，或长按松手再触发菜单。
    [tap requireGestureRecognizerToFail:doubleTap];
    [tap requireGestureRecognizerToFail:lp];
    [doubleTap requireGestureRecognizerToFail:lp];
    [gQuickBoltBtn addGestureRecognizer:tap];
    [gQuickBoltBtn addGestureRecognizer:doubleTap];
    [gQuickBoltBtn addGestureRecognizer:lp];
    [pill.contentView addSubview:gQuickBoltBtn];

    gQuickPlaneBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    [gQuickPlaneBtn setImage:DKGlassQuickIcon(@"paperplane.fill") forState:UIControlStateNormal];
    gQuickPlaneBtn.tintColor = DKGlassInkColor(YES);
    gQuickPlaneBtn.accessibilityLabel = @"最近分享";
    [gQuickPlaneBtn addTarget:target action:@selector(quickPlaneDidTap) forControlEvents:UIControlEventTouchUpInside];
    [pill.contentView addSubview:gQuickPlaneBtn];

    return pill;
}

static UIVisualEffectView *DKGlassMakeFallbackCollapseKey(id target) API_AVAILABLE(ios(26.0)) {
    UIVisualEffectView *key = [[UIVisualEffectView alloc] initWithEffect:nil];
    key.cornerConfiguration = [UICornerConfiguration capsuleConfiguration];
    key.contentView.clipsToBounds = YES;
    key.hidden = YES;
    gFallbackCollapseIcon = [UIImageView new];
    gFallbackCollapseIcon.contentMode = UIViewContentModeScaleAspectFit;
    [key.contentView addSubview:gFallbackCollapseIcon];
    gFallbackCollapseDot = [UIView new];
    gFallbackCollapseDot.backgroundColor = UIColor.systemRedColor;
    gFallbackCollapseDot.hidden = YES;
    gFallbackCollapseDot.userInteractionEnabled = NO;
    [key.contentView addSubview:gFallbackCollapseDot];
    gFallbackCollapseHit = [UIButton buttonWithType:UIButtonTypeCustom];
    gFallbackCollapseHit.accessibilityLabel = @"展开底栏";
    [gFallbackCollapseHit addTarget:target action:@selector(expandCollapsedBar) forControlEvents:UIControlEventTouchUpInside];
    [key.contentView addSubview:gFallbackCollapseHit];
    return key;
}

static UIVisualEffectView *DKGlassMakeProfileKey(id target) API_AVAILABLE(ios(26.0)) {
    UIVisualEffectView *key =
        [[UIVisualEffectView alloc] initWithEffect:DKGlassMakeGlassEffect(gGlassStyle, YES)];
    key.cornerConfiguration = [UICornerConfiguration capsuleConfiguration];

    gProfileAvatar = [[UIImageView alloc] init];
    gProfileAvatar.contentMode = UIViewContentModeScaleAspectFill;
    gProfileAvatar.clipsToBounds = YES;
    gProfileAvatar.tintColor = DKGlassInkColor(YES);
    gProfileAvatar.image = [UIImage systemImageNamed:@"person.crop.circle.fill"];
    [key.contentView addSubview:gProfileAvatar];

    gProfileHit = [UIButton buttonWithType:UIButtonTypeCustom];
    gProfileHit.accessibilityLabel = @"我";
    [gProfileHit addTarget:target action:@selector(profileKeyDidTap) forControlEvents:UIControlEventTouchUpInside];
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(profileDidLongPress:)];
    lp.minimumPressDuration = 0.45;
    [gProfileHit addGestureRecognizer:lp];
    [key.contentView addSubview:gProfileHit];

    gProfileAvatarLoaded = NO;
    return key;
}

static UIView *DKGlassFindKind(UIView *root, Class cls) {
    for (UIView *subview in root.subviews) {
        if ([subview isKindOfClass:cls]) return subview;
        UIView *found = DKGlassFindKind(subview, cls);
        if (found) return found;
    }
    return nil;
}

static Class DKGlassPlatterClass(void) {
    static Class platterClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ platterClass = NSClassFromString(kDKPlatterClass); });
    return platterClass;
}

// 控制器管理的 UITabBar 有胶囊与收缩两块底板，都是底板类。收缩底板恒为正方形；
// 胶囊在控制器还没有页面时宽度为 0，不能按宽度区分。
static BOOL DKGlassIsCollapseShape(UIView *platter) {
    CGSize size = platter.bounds.size;
    return size.width > 1.0 && size.height > 1.0 && fabs(size.width - size.height) <= 1.0;
}

static UIView *DKGlassFindPlatter(UIView *root) {
    Class platterClass = DKGlassPlatterClass();
    if (!platterClass) return nil;
    UIView *first = DKGlassFindKind(root, platterClass);
    for (UIView *sibling in first.superview.subviews) {
        if ([sibling isKindOfClass:platterClass] && !DKGlassIsCollapseShape(sibling)) return sibling;
    }
    return first;
}

static UIView *DKGlassFindCollapsePlatter(void) {
    if (gCollapsePlatter) return gCollapsePlatter;
    Class platterClass = DKGlassPlatterClass();
    if (!platterClass || !gBarHost || !gPlatter) return nil;
    for (UIView *sibling in gPlatter.superview.subviews) {
        if (sibling != gPlatter && [sibling isKindOfClass:platterClass] && DKGlassIsCollapseShape(sibling)) {
            return sibling;
        }
    }
    return nil;
}

#pragma mark - 几何

// 悬浮胶囊几何：胶囊宽 = min(自然宽, UITabBar 宽 − 2×内缩)，在 UITabBar 内居中；内缩是 UIKit 内部常量，无 API 可取。
// 每颗 _UITabButton 宽 b、首颗距胶囊左缘 pad，自然排布时相邻间距为 b − 2·pad，压缩时线性收窄。
// 这些量从实际布局测量，测量就绪前用兜底值。
typedef struct {
    CGFloat buttonWidth;   // b
    CGFloat buttonPad;     // pad
    CGFloat height;        // 胶囊高（缩放前），即圆键的默认直径
    CGFloat top;           // 胶囊在 UITabBar 内的 y
    CGFloat inset;         // UITabBar 左右到胶囊的内缩
} DKGlassMetrics;

static const DKGlassMetrics kDKGlassFallbackMetrics = {
    kDKTabButtonFallbackWidth, kDKTabButtonFallbackPad, kDKPlatterFallbackHeight, 0.0, kDKPlatterFallbackInset
};
static DKGlassMetrics gMetrics = kDKGlassFallbackMetrics;
// 量这些值时抖音底栏的宽度；宽度变了全部作废，重新量。
static CGFloat gMetricsBarWidth = 0.0;
// 最近一次布局的读数，只给探针看。
static NSUInteger gGeometryCount = 0;
static NSUInteger gGeometryReference = 0;
static CGFloat gGeometryTarget = 0.0;
static CGFloat gGeometryMeasured = 0.0;
static BOOL gInsetMeasured = NO;
static CGRect gMeasuredPlatterFrame = {{0.0, 0.0}, {0.0, 0.0}};

static void DKGlassCollectTabButtons(UIView *root, NSMutableArray<UIView *> *result) {
    for (UIView *subview in root.subviews) {
        if ([NSStringFromClass(subview.class) isEqualToString:kDKTabButtonClass]) [result addObject:subview];
        else DKGlassCollectTabButtons(subview, result);
    }
}

static BOOL DKGlassMetricChanged(CGFloat a, CGFloat b) {
    return fabs(a - b) > 0.5;
}

// 从 platter 实物量出各项；返回 YES 表示有量变了，需要按新值重算一轮。
// 胶囊里每颗按钮画两份（选中 / 未选中），frame 相同，取 minX 最小与次小的两个不同值即可。
// 内缩只在压缩态量：此时胶囊两侧各让出一个内缩；自然态胶囊比可用宽度窄，读数偏大不可信。
static BOOL DKGlassMeasure(UIView *platter, NSUInteger count) {
    if (!platter || CGRectGetHeight(platter.bounds) <= 0.0) return NO;
    CGRect frame = [platter convertRect:platter.bounds toView:gBar];
    DKGlassMetrics metrics = gMetrics;
    metrics.height = CGRectGetHeight(frame);
    metrics.top = CGRectGetMinY(frame);

    NSMutableArray<UIView *> *buttons = [NSMutableArray array];
    DKGlassCollectTabButtons(platter, buttons);
    CGFloat first = CGFLOAT_MAX, second = CGFLOAT_MAX, width = 0.0;
    for (UIView *button in buttons) {
        CGRect rect = [button convertRect:button.bounds toView:platter];
        CGFloat x = CGRectGetMinX(rect);
        if (x < first - 0.5) {
            if (first < CGFLOAT_MAX) second = first;
            first = x;
            width = CGRectGetWidth(rect);
        } else if (x > first + 0.5 && x < second - 0.5) {
            second = x;
        }
    }
    // 胶囊长度低于 100% 时 UIKit 会压缩按钮，读数不是自然宽度，沿用已有值。
    if (first < CGFLOAT_MAX && width > 0.0 && DKGlassSizeFactor(DKKeyGlassTabBarCapsuleLength) >= 1.0) {
        metrics.buttonPad = first;
        metrics.buttonWidth = width;
    }
    CGFloat naturalPitch = metrics.buttonWidth - 2.0 * metrics.buttonPad;
    if (count >= 2 && second < CGFLOAT_MAX && second - first < naturalPitch - 0.5) {
        metrics.inset = (CGRectGetWidth(gBar.bounds) - CGRectGetWidth(frame)) / 2.0;
        gInsetMeasured = YES;
    }

    BOOL changed = DKGlassMetricChanged(metrics.buttonWidth, gMetrics.buttonWidth) ||
                   DKGlassMetricChanged(metrics.buttonPad, gMetrics.buttonPad) ||
                   DKGlassMetricChanged(metrics.height, gMetrics.height) ||
                   DKGlassMetricChanged(metrics.inset, gMetrics.inset);
    gMetrics = metrics;
    return changed;
}

// 胶囊宽度跟着 4+1 参考态走：参考态是 reference 个项目、右侧有拍摄圆键、整组占满两侧内缩之间。
// 由参考态得出相邻间距，少几项就少几个间距，每项大小与位置间隔都不变、不拉长。
// 「胶囊长度」按比例缩放参考态宽度，间距等比变化由 UIKit 等距排布；放大到自然宽后不再变长。
static CGFloat DKGlassCapsuleWidth(NSUInteger count, NSUInteger reference, CGFloat barWidth, CGFloat length) {
    CGFloat single = gMetrics.buttonWidth + 2.0 * gMetrics.buttonPad;
    CGFloat naturalPitch = MAX(gMetrics.buttonWidth - 2.0 * gMetrics.buttonPad, 0.0);
    reference = MAX(reference, count);
    if (count <= 1 || reference <= 1) return single;

    CGFloat available = barWidth - gMetrics.height - kDKPlusKeyGap - 2.0 * gMetrics.inset;
    CGFloat referenceWidth = MIN(available, single + (reference - 1) * naturalPitch) * length;
    CGFloat pitch = MIN(MAX((referenceWidth - single) / (reference - 1), 0.0), naturalPitch);
    return single + (count - 1) * pitch;
}

NSString *DKGlassGeometryStatus(void) {
    if (!gBar) return @"未建立（功能关闭或尚未布局）";
    return [NSString stringWithFormat:
            @"项目 %lu / 参考 %lu · 胶囊目标 %.1f 实测 %.1f · 按钮宽 %.1f 首距 %.1f 高 %.1f · 内缩 %.1f（%@）"
            @" · 尺寸 高 %ld%% 长 %ld%% 拍摄 %ld%% · 胶囊显示 %@ 圆键 %@ · 动态收缩 档位 %ld 状态 %@ 路径 %@"
            @" · 过渡 %@ 减弱动态 %@ 动画许可 %@",
            (unsigned long)gGeometryCount, (unsigned long)gGeometryReference, gGeometryTarget, gGeometryMeasured,
            gMetrics.buttonWidth, gMetrics.buttonPad, gMetrics.height, gMetrics.inset,
            gInsetMeasured ? @"实测" : @"兜底",
            (long)DKAdjustValue(DKKeyGlassTabBarCapsuleHeight), (long)DKAdjustValue(DKKeyGlassTabBarCapsuleLength),
            (long)DKAdjustValue(DKKeyGlassTabBarPlusSize),
            gPlatter ? NSStringFromCGRect([gPlatter convertRect:gPlatter.bounds toView:gBar.superview]) : @"-",
            gPlusKey.isHidden ? @"隐藏" : NSStringFromCGRect(gPlusKey.frame),
            (long)gHostSide, gCollapsed ? @"收缩" : @"展开", gUsingFallbackCollapse ? @"独立玻璃圆键" : @"系统",
            gFallbackCollapseTransitioning ? @"形变中" : gCollapseSideAnimating ? @"侧键过渡中" : @"静止",
            UIAccessibilityIsReduceMotionEnabled() ? @"开启" : @"关闭", UIView.areAnimationsEnabled ? @"开启" : @"关闭"];
}

// 圆键内容与角标是底板的嵌套类，按类名后缀区分。系统角标隐藏，未读由内容层里的红点表示：
// 它随底板进入形变，直径由宿主变换带上底栏缩放。
static void DKGlassPrepareCollapseContent(UIView *collapse) {
    UIView *content = nil;
    for (UIView *subview in collapse.subviews) {
        NSString *name = NSStringFromClass(subview.class);
        if ([name hasSuffix:@"BadgeContainerView"]) {
            if (!subview.isHidden) subview.hidden = YES;
        } else if ([name hasSuffix:@"ContentView"]) {
            content = subview;
        }
    }
    if (!content) return;
    if (gCollapseDot.superview != content) [content addSubview:gCollapseDot];

    CGRect iconFrame = CGRectZero;
    for (UIView *button in content.subviews) {
        if (![NSStringFromClass(button.class) isEqualToString:kDKTabButtonClass]) continue;
        for (UIView *icon in button.subviews) {
            if (![icon isKindOfClass:UIImageView.class] || CGRectIsEmpty(icon.bounds)) continue;
            iconFrame = [icon convertRect:icon.bounds toView:content];
            break;
        }
        if (!CGRectIsEmpty(iconFrame)) break;
    }
    if (CGRectIsEmpty(iconFrame)) {
        CGRect circle = [collapse convertRect:collapse.bounds toView:content];
        iconFrame = CGRectMake(CGRectGetMidX(circle) - kDKItemIconSide / 2.0,
                               CGRectGetMidY(circle) - kDKItemIconSide / 2.0,
                               kDKItemIconSide, kDKItemIconSide);
    }
    CGFloat iconSide = CGRectGetWidth(iconFrame);
    CGRect dotFrame = CGRectMake(CGRectGetMidX(iconFrame) + kDKCollapseDotIconOffsetRatio.x * iconSide - kDKCollapseDotSide / 2.0,
                                 CGRectGetMidY(iconFrame) + kDKCollapseDotIconOffsetRatio.y * iconSide - kDKCollapseDotSide / 2.0,
                                 kDKCollapseDotSide, kDKCollapseDotSide);
    if (!CGRectEqualToRect(gCollapseDot.frame, dotFrame)) gCollapseDot.frame = dotFrame;
}

// 圆键直径等于胶囊高度。先在抖音底栏排好位置，再转到原生圆底的真实父视图坐标。
static void DKGlassPlaceCollapsePlatter(UIView *collapse, CGFloat barWidth, CGFloat scale) {
    CGFloat side = gMetrics.height;
    CGFloat diameter = side * scale;
    CGRect target = DKTabBarCollapseCircleFrame(CGRectMake(0.0, 0.0, barWidth, gDouyinBar.bounds.size.height),
        gMetrics.inset, gMetrics.top + gMetrics.height, diameter, (int)gHostSide);
    if (gFallbackCollapseKey) {
        if (!CGRectEqualToRect(gFallbackCollapseKey.frame, target)) gFallbackCollapseKey.frame = target;
        CGFloat iconSide = MIN(kDKItemIconSide * scale, target.size.width * 0.6);
        CGRect icon = CGRectMake((target.size.width - iconSide) / 2.0,
                                 (target.size.height - iconSide) / 2.0, iconSide, iconSide);
        if (!CGRectEqualToRect(gFallbackCollapseIcon.frame, icon)) gFallbackCollapseIcon.frame = icon;
        if (!CGRectEqualToRect(gFallbackCollapseHit.frame, gFallbackCollapseKey.bounds)) {
            gFallbackCollapseHit.frame = gFallbackCollapseKey.bounds;
        }
        CGFloat dotSide = MIN(kDKCollapseDotSide * scale, target.size.width * 0.2);
        CGRect dot = CGRectMake(CGRectGetMidX(icon) + kDKCollapseDotIconOffsetRatio.x * iconSide - dotSide / 2.0,
                                CGRectGetMidY(icon) + kDKCollapseDotIconOffsetRatio.y * iconSide - dotSide / 2.0,
                                dotSide, dotSide);
        gFallbackCollapseDot.layer.cornerRadius = dotSide / 2.0;
        if (!CGRectEqualToRect(gFallbackCollapseDot.frame, dot)) gFallbackCollapseDot.frame = dot;
    }
    if (!collapse || !collapse.superview) return;
    // 原生圆底的父视图不保证与 UITabBar 同原点，必须换算到它真正的 frame 坐标。
    gCollapseFrame = [gDouyinBar convertRect:target toView:collapse.superview];
    gCollapsePlatter = collapse;
    if (!CGRectEqualToRect(collapse.frame, gCollapseFrame)) collapse.frame = gCollapseFrame;
    DKGlassPrepareCollapseContent(collapse);
}

// 胶囊与圆键作为一组水平居中，项目少了只缩短胶囊。UITabBar 宽度按目标胶囊宽 + 两侧内缩写入后立即布局再量。
// 胶囊高由 UIKit 决定（改 platter 或 frame 都会被写回），只能对整个 UITabBar 等比缩放；圆键是自建视图直接改直径；两者都以默认几何底边为锚。
// 带变换后 UITabBar 的 frame 无定义，宽度写 bounds、位置写 center；写入先比较，避免形成布局环。

static void DKGlassLayoutGlass(AWENormalModeTabBar *douyinBar, NSUInteger reference) API_AVAILABLE(ios(26.0)) {
    CGSize size = douyinBar.bounds.size;
    // Morph geometry belongs to the animator. Host layout runs during every video scroll.
    if (gFallbackCollapseTransitioning) {
        if (CGSizeEqualToSize(size, gFallbackCollapseLayoutSize)) return;
        DKGlassStopFallbackAnimation();
        DKGlassRestoreFallbackSides();
        gFallbackCollapseIcon.alpha = gFallbackCollapseDot.alpha = gCollapsed ? 1.0 : 0.0;
        gUsingFallbackCollapse = gCollapsed;
    }
    if (DKGlassMetricChanged(size.width, gMetricsBarWidth)) {
        gMetrics = kDKGlassFallbackMetrics;
        gMetricsBarWidth = size.width;
        gInsetMeasured = NO;
    }

    BOOL available = gPlusButton != nil;
    BOOL triPod = DKGlassTriPodEnabled();
    BOOL showProfile = triPod && gProfileButton != nil;
    BOOL fallbackVisible = gUsingFallbackCollapse && (gCollapsed || gFallbackCollapseTransitioning);
    UIView *host = DKGlassHostView();
    if (host.isHidden != fallbackVisible) host.hidden = fallbackVisible;
    host.accessibilityElementsHidden = fallbackVisible;
    if (gFallbackCollapseKey && gFallbackCollapseKey.hidden == fallbackVisible) gFallbackCollapseKey.hidden = !fallbackVisible;
    gFallbackCollapseKey.userInteractionEnabled = fallbackVisible;
    gFallbackCollapseKey.accessibilityElementsHidden = !fallbackVisible;
    gFallbackCollapseHit.enabled = fallbackVisible;
    BOOL hidePlusKey = triPod || !available;
    hidePlusKey = hidePlusKey || fallbackVisible;
    if (gPlusKey.isHidden != hidePlusKey) gPlusKey.hidden = hidePlusKey;
    BOOL hideQuick = !triPod || fallbackVisible;
    BOOL hideProfile = !showProfile || fallbackVisible;
    if (gQuickPill.isHidden != hideQuick) gQuickPill.hidden = hideQuick;
    if (gProfileKey.isHidden != hideProfile) gProfileKey.hidden = hideProfile;
    gPlusKey.userInteractionEnabled = gQuickPill.userInteractionEnabled = gProfileKey.userInteractionEnabled = !gCollapsed && !gFallbackCollapseTransitioning;
    gPlusKey.accessibilityElementsHidden = gQuickPill.accessibilityElementsHidden = gProfileKey.accessibilityElementsHidden = gCollapsed || gFallbackCollapseTransitioning;

    CGFloat capsuleScale = DKGlassSizeFactor(DKKeyGlassTabBarCapsuleHeight);
    CGFloat length = DKGlassSizeFactor(DKKeyGlassTabBarCapsuleLength);
    NSUInteger count = gBar.items.count;
    UIView *platterView = nil;
    for (NSUInteger pass = 0; pass < 2; pass++) {
        gGeometryTarget = DKGlassCapsuleWidth(count, reference, size.width, length);
        CGFloat barWidth = gGeometryTarget + 2.0 * gMetrics.inset;
        CGRect barBounds = host.bounds;
        BOOL resized = fabs(CGRectGetWidth(barBounds) - barWidth) > 0.01 || CGRectGetHeight(barBounds) != size.height;
        if (resized) {
            host.bounds = CGRectMake(0.0, 0.0, barWidth, size.height);
        }
        BOOL needsLayout = resized || !gPlatter || host.layer.needsLayout || gBar.layer.needsLayout;
        if (needsLayout) [host layoutIfNeeded];
        platterView = gPlatter;
        if (![platterView isDescendantOfView:gBar] || DKGlassIsCollapseShape(platterView)) {
            platterView = DKGlassFindPlatter(gBar);
        }
        CGRect frame = platterView ? [platterView convertRect:platterView.bounds toView:gBar] : CGRectZero;
        if (!needsLayout && platterView == gPlatter && count == gGeometryCount &&
            reference == gGeometryReference && CGRectEqualToRect(frame, gMeasuredPlatterFrame)) break;
        gMeasuredPlatterFrame = frame;
        if (!DKGlassMeasure(platterView, count)) break;
    }
    gGeometryCount = count;
    gGeometryReference = reference;
    gPlatter = platterView;
    // 找到 platter 就顺手把它的玻璃换成 Clear。放在所有提前 return 之前：
    // 拍摄按钮被移除时下面会早退，但胶囊材质照样要生效。
    DKGlassApplyPlatterGlass(platterView, gGlassStyle);
    UIView *collapsePlatter = DKGlassFindCollapsePlatter();
    DKGlassApplyPlatterGlass(collapsePlatter, gGlassStyle);

    // 实测量都在 UITabBar 自身坐标里，不受它的缩放影响。
    CGRect platter = platterView ? [platterView convertRect:platterView.bounds toView:gBar] : CGRectZero;
    BOOL measured = CGRectGetWidth(platter) > 0.0;
    CGFloat capsule = measured ? CGRectGetWidth(platter) : gGeometryTarget;
    CGFloat capsuleX = measured ? CGRectGetMinX(platter) : gMetrics.inset;
    // 默认几何下胶囊的底边；UITabBar 不缩放时 y 为 0，两套坐标同值。
    CGFloat bottom = gMetrics.top + gMetrics.height;
    CGFloat capsuleWidth = capsule * capsuleScale;
    CGFloat diameter = gMetrics.height * DKGlassSizeFactor(DKKeyGlassTabBarPlusSize);
    gGeometryMeasured = capsule;

    if (triPod) {
        CGFloat gap = 8.0;
        CGFloat quickWidth = gMetrics.height * kDKQuickPillWidthRatio;
        CGFloat naturalGroupWidth = capsule + quickWidth + (showProfile ? gMetrics.height : 0.0);
        CGFloat gaps = gap * (showProfile ? 2 : 1);
        CGFloat availableWidth = MAX(1.0, size.width - 24.0 - gaps);
        CGFloat effectiveScale = MIN(capsuleScale, availableWidth / MAX(naturalGroupWidth, 1.0));
        CGFloat actualCapsuleW = capsule * effectiveScale;
        CGFloat podH = gMetrics.height * effectiveScale;
        CGFloat profileD = podH;
        CGFloat quickW = quickWidth * effectiveScale;
        CGFloat totalGroup = actualCapsuleW + gaps + quickW + (showProfile ? profileD : 0.0);
        CGRect groupFrame = CGRectMake((size.width - totalGroup) / 2.0, gMetrics.top, totalGroup, gMetrics.height);
        groupFrame.origin.x = DKGlassPadGroupLeft(douyinBar, groupFrame);
        CGFloat left = CGRectGetMinX(groupFrame);

        CGRect barBounds = host.bounds;
        CGPoint center = CGPointMake(left - effectiveScale * (capsuleX - CGRectGetMidX(barBounds)),
                                     bottom - effectiveScale * (bottom - CGRectGetMidY(barBounds)));
        if (!CGPointEqualToPoint(host.center, center)) host.center = center;
        CGAffineTransform transform = CGAffineTransformMakeScale(effectiveScale, effectiveScale);
        if (!CGAffineTransformEqualToTransform(host.transform, transform)) host.transform = transform;
        DKGlassPlaceCollapsePlatter(collapsePlatter, size.width, effectiveScale);
        DKGlassPadElementsLayout(douyinBar, groupFrame);

        CGFloat podAlpha = gCollapsed ? 0.0 : 1.0;
        if (!gCollapseSideAnimating && gQuickPill.alpha != podAlpha) gQuickPill.alpha = podAlpha;
        if (!gCollapseSideAnimating && gProfileKey.alpha != podAlpha) gProfileKey.alpha = podAlpha;

        // 快捷键与头像在原始尺寸中布局，再和主胶囊一起等比缩放。
        CGSize quickSize = CGSizeMake(quickWidth, gMetrics.height);
        CGRect quickBounds = (CGRect){CGPointZero, quickSize};
        if (!CGRectEqualToRect(gQuickPill.bounds, quickBounds)) gQuickPill.bounds = quickBounds;
        CGPoint quickCenter = CGPointMake(left + actualCapsuleW + gap + quickW * 0.5, bottom - podH * 0.5);
        if (!CGPointEqualToPoint(gQuickPill.center, quickCenter)) gQuickPill.center = quickCenter;
        if (!CGAffineTransformEqualToTransform(gQuickPill.transform, transform)) gQuickPill.transform = transform;
        CGFloat slotWidth = quickWidth * 0.5;
        CGRect boltFrame = CGRectMake(0.0, 0.0, slotWidth, quickSize.height);
        CGRect planeFrame = CGRectOffset(boltFrame, slotWidth, 0.0);
        if (!CGRectEqualToRect(gQuickBoltBtn.frame, boltFrame)) gQuickBoltBtn.frame = boltFrame;
        if (!CGRectEqualToRect(gQuickPlaneBtn.frame, planeFrame)) gQuickPlaneBtn.frame = planeFrame;

        if (!showProfile) return;
        CGRect profileBounds = CGRectMake(0.0, 0.0, gMetrics.height, gMetrics.height);
        if (!CGRectEqualToRect(gProfileKey.bounds, profileBounds)) gProfileKey.bounds = profileBounds;
        CGPoint profileCenter = CGPointMake(left + actualCapsuleW + gap + quickW + gap + profileD * 0.5,
                                            bottom - profileD * 0.5);
        if (!CGPointEqualToPoint(gProfileKey.center, profileCenter)) gProfileKey.center = profileCenter;
        if (!CGAffineTransformEqualToTransform(gProfileKey.transform, transform)) gProfileKey.transform = transform;
        CGRect avFrame = CGRectInset(gProfileKey.bounds, 4.5, 4.5);
        if (!CGRectEqualToRect(gProfileAvatar.frame, avFrame)) {
            gProfileAvatar.frame = avFrame;
            gProfileAvatar.layer.cornerRadius = CGRectGetWidth(avFrame) * 0.5;
        }
        if (!CGRectEqualToRect(gProfileHit.frame, gProfileKey.bounds)) gProfileHit.frame = gProfileKey.bounds;

        if (!gProfileAvatarLoaded) {
            gProfileAvatarLoaded = YES;
            DY778LoadCurrentAccountAvatar(gProfileAvatar);
        }
        return;
    }

    // 纵向取默认胶囊带：iPad 两侧元素按钮按它排高度，不随尺寸设置变化。
    CGFloat group = capsuleWidth + (available ? kDKPlusKeyGap + diameter : 0.0);
    CGRect groupFrame = CGRectMake((size.width - group) / 2.0, gMetrics.top, group, gMetrics.height);
    // iPad 可把玻璃组靠到左端 / 右端，两侧元素按钮随之重排（见 DKGlassPadElements.xm）。
    groupFrame.origin.x = DKGlassPadGroupLeft(douyinBar, groupFrame);
    CGFloat left = CGRectGetMinX(groupFrame);
    // 以胶囊左下角为锚，缩放后落在 (left, bottom)。
    CGRect barBounds = host.bounds;
    CGPoint center = CGPointMake(left - capsuleScale * (capsuleX - CGRectGetMidX(barBounds)),
                                 bottom - capsuleScale * (bottom - CGRectGetMidY(barBounds)));
    if (!CGPointEqualToPoint(host.center, center)) host.center = center;
    CGAffineTransform transform = CGAffineTransformMakeScale(capsuleScale, capsuleScale);
    if (!CGAffineTransformEqualToTransform(host.transform, transform)) host.transform = transform;
    DKGlassPlaceCollapsePlatter(collapsePlatter, size.width, capsuleScale);
    DKGlassPadElementsLayout(douyinBar, groupFrame);
    if (!available) return;

    CGFloat plusAlpha = gCollapsed ? 0.0 : 1.0;
    if (!gCollapseSideAnimating && gPlusKey.alpha != plusAlpha) gPlusKey.alpha = plusAlpha;

    CGRect keyFrame = CGRectMake(left + capsuleWidth + kDKPlusKeyGap, bottom - diameter, diameter, diameter);
    if (!CGRectEqualToRect(gPlusKey.frame, keyFrame)) gPlusKey.frame = keyFrame;

    CGRect bounds = gPlusKey.bounds;
    CGFloat iconInset = DKGlassPlusIconInset();
    CGRect iconFrame = CGRectInset(bounds, iconInset, iconInset);
    if (!CGRectEqualToRect(gPlusIcon.frame, iconFrame)) gPlusIcon.frame = iconFrame;
    if (!CGRectEqualToRect(gPlusAccent.frame, iconFrame)) gPlusAccent.frame = iconFrame;
    if (!CGRectEqualToRect(gPlusHit.frame, bounds)) gPlusHit.frame = bounds;

    DKGlassSyncPlusIcon(gPlusButton);
}

// 隐去抖音自绘底栏的内容（背景层与按钮不可见、不接收触摸），交互交给覆盖其上的玻璃底栏。
// 只动内容，不动底栏自身的 hidden/alpha——那是抖音的显隐状态，玻璃底栏靠继承跟随。
// 本函数每帧由底栏 layoutSubviews 驱动，写入必须先比较：值没变照写会反复重排，冲掉选中态与长按拖动。
static void DKGlassSetDouyinContentVisible(AWENormalModeTabBar *douyinBar, NSArray *buttons, BOOL visible) {
    float opacity = visible ? 1.0f : 0.0f;
    NSArray *backdrops = @[ DKGlassValue(douyinBar, @"backgroundView") ?: NSNull.null,
                            DKGlassValue(douyinBar, @"awe_blurView") ?: NSNull.null,
                            DKGlassValue(douyinBar, @"separatorLine") ?: NSNull.null,
                            DKGlassValue(douyinBar, @"skinContainerView") ?: NSNull.null ];
    for (id backdrop in backdrops) {
        if (![backdrop isKindOfClass:UIView.class]) continue;
        CALayer *layer = ((UIView *)backdrop).layer;
        if (layer.opacity != opacity) layer.opacity = opacity;
    }
    // iPad 紧凑底板沿用可复位遮罩，保留宿主的透明度与取色更新。
    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        UIView *compactBackground = DKGlassValue(douyinBar, @"compactModeBackgroundView");
        DKAdjustFade(compactBackground, visible ? 1.0 : 0.0, compactBackground.bounds.size);
    }
    for (id button in buttons) {
        if (![button isKindOfClass:UIView.class]) continue;
        UIView *view = button;
        if (view.layer.opacity != opacity) view.layer.opacity = opacity;
        // 抖音切换首页键内容时对整颗按钮做 alpha 0→1 动画（fillMode both），写回 model 值盖不住
        // presentation；全透明 mask 不随动画变化。宿主自带 mask 时 DKAdjustFade 不覆盖。
        if (DKAdjustFadeFactor(view) != opacity) DKAdjustFade(view, opacity, CGSizeZero);
        if (view.userInteractionEnabled != visible) view.userInteractionEnabled = visible;
    }
}

// 4+1 参考态里胶囊的项目数：当前在镜像的项目，加上被「移除底栏项目」隐藏的。
// 抖音或其他插件自己藏起的按钮不算，那不是参考态的一部分。
static NSUInteger DKGlassReferenceCount(NSArray *buttons) {
    NSUInteger count = 0;
    for (id button in buttons) {
        UIView *view = [button isKindOfClass:UIView.class] ? button : nil;
        if (!view.superview) continue;
        if ([DKGlassValue(button, @"type") longLongValue] == kDKPlusButtonType) continue;
        if (!view.isHidden || DKTabBarRemovalHides(view)) count++;
    }
    return count;
}

#pragma mark - 挂载与拆除

static void DKGlassTeardown(AWENormalModeTabBar *douyinBar, NSArray *buttons) {
    DKQuickActionsMenuDismiss();
    DKGlassSetDouyinContentVisible(douyinBar, buttons, YES);
    DKTabBarCollapseDetach();
    DKGlassStopFallbackAnimation();
    gCollapseSideAnimating = NO;
    gFallbackSideTransforms = nil;
    [DKGlassHostView() removeFromSuperview];
    [gPlusKey removeFromSuperview];
    [gQuickPill removeFromSuperview];
    [gProfileKey removeFromSuperview];
    [gFallbackCollapseKey.layer removeAllAnimations];
    [gFallbackCollapseKey removeFromSuperview];
    gCollapseTransitionGeneration++;
    gFallbackCollapseKey = nil;
    gFallbackCollapseIcon = nil;
    gFallbackCollapseHit = nil;
    gFallbackCollapseDot = nil;
    gFallbackCollapseIconSignature = nil;
    gUsingFallbackCollapse = NO;
    gFallbackCollapseTransitioning = NO;
    gBarHost.delegate = nil;
    gBarHost = nil;
    gHostSide = DKTabBarCollapseSideOff;
    gCollapsed = NO;
    gCollapsePlatter = nil;
    gCollapseDot = nil;
    gBar = nil;
    gPlatter = nil;
    gPlusKey = nil;
    gPlusIcon = nil;
    gPlusAccent = nil;
    gPlusStyleApplied = DKPlusStyleDefault;
    gPlusHit = nil;
    gPlusButton = nil;
    gPlusSourceIcon = nil;
    gQuickPill = nil;
    gQuickBoltBtn = nil;
    gQuickPlaneBtn = nil;
    gProfileKey = nil;
    gProfileAvatar = nil;
    gProfileHit = nil;
    gProfileButton = nil;
    gProfileKind = -1;
    gProfileAvatarLoaded = NO;
    gProfileSelected = NO;
    gProxy = nil;
    gItemKinds = nil;
    gItemButtons = nil;
    gItemTabIDs = nil;
    gSignature = nil;
    // 重新开启时材质要能重新装上；platter 玻璃的记录挂在 platter 上，随新底栏一起重建。
    // 探测结果不复位，那是设备能力，一次为准。
    gGlassStyle = UIUserInterfaceStyleUnspecified;
    gInkStyle = UIUserInterfaceStyleUnspecified;
    gInkHostColor = nil;
    gInkHostStyle = UIUserInterfaceStyleUnspecified;
    gPlusIconInkStyle = UIUserInterfaceStyleUnspecified;
    // 玻璃底栏是可视化的落位基准，它一撤可视化必须跟着撤，否则会留下一层孤儿视图。
    DKAudioVisualizerLayout(douyinBar);
    DKGlassPadElementsLayout(douyinBar, CGRectNull);
}

// 不写 UITabBar 的 delegate / items：控制器管理的底栏写入会抛异常。
static void DKGlassMakeBar(DKTabBarCollapseSide side, CGRect frame) API_AVAILABLE(ios(26.0)) {
    gHostSide = side;
    if (side == DKTabBarCollapseSideOff) {
        gBar = [[UITabBar alloc] initWithFrame:frame];
        gBar.delegate = gProxy;
        return;
    }
    gBarHost = [[UITabBarController alloc] init];
    gBarHost.delegate = gProxy;
    // 由我们的手势统一驱动，避免系统自行收起而三段侧键仍停在展开态。
    gBarHost.tabBarMinimizeBehavior = UITabBarMinimizeBehaviorNever;
    gBarHost.view.backgroundColor = UIColor.clearColor;
    gBarHost.view.frame = frame;
    gBar = gBarHost.tabBar;
    gCollapseDot = [[UIView alloc] init];
    gCollapseDot.layer.cornerRadius = kDKCollapseDotSide / 2.0;
    gCollapseDot.backgroundColor = UIColor.systemRedColor;
    gCollapseDot.userInteractionEnabled = NO;
    gCollapseDot.hidden = YES;
}

// 整个功能只在 iOS 26 及以上成立——低版本没有 UIGlassEffect，装上去只是一条没有玻璃的
// UITabBar 盖住抖音底栏，比原生还差。故在此一处挡住，各 helper 用 API_AVAILABLE 标注。
static void DKGlassUpdate(AWENormalModeTabBar *douyinBar) API_AVAILABLE(ios(26.0)) {
    // 抖音换过底栏实例时，先把旧那条的内容还原——玻璃底栏只会跟着新实例走，
    // 旧实例的按钮若停在 opacity=0，它再次出现时就是一条空底栏。
    AWENormalModeTabBar *previousBar = gDouyinBar;
    if (previousBar && previousBar != douyinBar && gBar) {
        DKGlassSetDouyinContentVisible(
            previousBar, DKGlassValue(previousBar, @"tabBarButtons"), YES);
        DKGlassPadElementsLayout(previousBar, CGRectNull);
    }
    gDouyinBar = douyinBar;

    NSArray *buttons = DKGlassValue(douyinBar, @"tabBarButtons");
    if (!DKGlassTabBarEnabled()) {
        if (!gBar) return;
        DKGlassTeardown(douyinBar, buttons);
        return;
    }
    // 动态收缩档位决定底栏由谁持有，档位变了拆掉重建。
    DKTabBarCollapseSide side = DKTabBarCollapseCurrentSide();
    if (gBar && side != gHostSide) DKGlassTeardown(douyinBar, buttons);
    // 场景监听不撤：handler 只在 gBar 存在时才动手，重新开启开关后照旧生效。

    UITabBarController *controller = DKGlassControllerForView(douyinBar);
    if (!controller) return;

    if (!gBar) {
        gProxy = [[DKGlassTabBarProxy alloc] init];
        // 不碰 appearance：实测出厂态与装了 Regular backgroundEffect 渲染逐像素相同，
        // 悬浮 provider 不读这个旧 API。材质统一由 DKGlassApplyPlatterGlass 决定。
        DKGlassMakeBar(side, douyinBar.bounds);
        gPlusKey = DKGlassMakePlusKey(gProxy);
        gQuickPill = DKGlassMakeQuickPill(gProxy);
        gProfileKey = DKGlassMakeProfileKey(gProxy);
        if (side != DKTabBarCollapseSideOff) gFallbackCollapseKey = DKGlassMakeFallbackCollapseKey(gProxy);
    }
    if (side != DKTabBarCollapseSideOff) DKTabBarCollapseAttach(controller.view);

    // 作为子视图挂在抖音底栏内：显隐/透明度/位置全部随父视图继承。
    UIView *host = DKGlassHostView();
    if (host.superview != douyinBar) [douyinBar addSubview:host];
    if (gPlusKey.superview != douyinBar) [douyinBar addSubview:gPlusKey];
    if (gQuickPill.superview != douyinBar) [douyinBar addSubview:gQuickPill];
    if (gProfileKey.superview != douyinBar) [douyinBar addSubview:gProfileKey];
    if (gFallbackCollapseKey && gFallbackCollapseKey.superview != douyinBar) [douyinBar addSubview:gFallbackCollapseKey];
    // 置顶兜底——其他插件遍历底栏子视图后可能改动层级。圆键在胶囊之上。
    if (douyinBar.subviews.lastObject != (gFallbackCollapseKey ?: gProfileKey)) {
        [douyinBar bringSubviewToFront:host];
        [douyinBar bringSubviewToFront:gPlusKey];
        [douyinBar bringSubviewToFront:gQuickPill];
        [douyinBar bringSubviewToFront:gProfileKey];
        if (gFallbackCollapseKey) [douyinBar bringSubviewToFront:gFallbackCollapseKey];
    }

    DKGlassObserveStyle(douyinBar);
    // 监听之外再逐帧比对一次：冷启动首帧与刚挂上时都没有 trait 变化事件可等。
    DKGlassApplyStyle(douyinBar.window.windowScene.traitCollection.userInterfaceStyle);
    // 取色排在最前：标题图按极性渲染，拍摄图标着色也要用这一步定下的极性。
    DKGlassApplyInk(DKGlassInkStyleFor(buttons, (NSInteger)controller.selectedIndex, gGlassStyle));
    DKGlassSyncItems(controller, buttons);
    DKGlassLayoutGlass(douyinBar, DKGlassReferenceCount(buttons));
    DKGlassSetDouyinContentVisible(douyinBar, buttons, NO);
    // 放在最后：可视化的环绕轮廓要用 DKGlassLayoutGlass 刚算完的胶囊与圆键几何。
    DKAudioVisualizerLayout(douyinBar);
}

void DKGlassTabBarRefresh(void) {
    AWENormalModeTabBar *bar = gDouyinBar;
    if (!bar) return;
    if (@available(iOS 26.0, *)) DKGlassUpdate(bar);
}

#pragma mark - 动态收缩

// 拍摄键与三段侧键跟随系统形变，收起后立即停用命中与无障碍入口。
static void DKGlassAnimatePlusKey(void) {
    BOOL enabled = !gCollapsed;
    BOOL collapsed = gCollapsed;
    NSUInteger generation = gCollapseTransitionGeneration;
    gCollapseSideAnimating = YES;
    gPlusKey.userInteractionEnabled = gQuickPill.userInteractionEnabled = gProfileKey.userInteractionEnabled = enabled;
    gPlusKey.accessibilityElementsHidden = gQuickPill.accessibilityElementsHidden = gProfileKey.accessibilityElementsHidden = !enabled;
    [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0.0 : 0.4 delay:0.0 usingSpringWithDamping:0.86 initialSpringVelocity:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        CGFloat alpha = collapsed ? 0.0 : 1.0;
        gPlusKey.alpha = alpha;
        gQuickPill.alpha = alpha;
        gProfileKey.alpha = alpha;
    } completion:^(__unused BOOL finished) {
        if (generation == gCollapseTransitionGeneration) gCollapseSideAnimating = NO;
    }];
    DKAudioVisualizerLayout(gDouyinBar);
}

// 只调用已确认 ABI 的私有入口；缺少入口或圆底时可使用公开 UIView/UIGlassEffect 圆键。
static id DKGlassNativeCollapseProvider(void) {
    if (!gBarHost || !gCollapsePlatter || ![gCollapsePlatter isDescendantOfView:gBar]) return nil;
    static Ivar providerIvar;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ providerIvar = class_getInstanceVariable(UITabBar.class, "_visualProvider"); });
    const char *type = providerIvar ? ivar_getTypeEncoding(providerIvar) : NULL;
    if (!type || type[0] != '@') return nil;
    id provider = object_getIvar(gBar, providerIvar);
    SEL selector = NSSelectorFromString(@"setMinimized:");
    Method method = provider ? class_getInstanceMethod(object_getClass(provider), selector) : NULL;
    NSMethodSignature *signature = method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
    if (signature.numberOfArguments != 3 || strcmp(signature.methodReturnType, "v") != 0
        || strcmp([signature getArgumentTypeAtIndex:2], @encode(BOOL)) != 0) return nil;
    return provider;
}

// Stop at the visible position so a quick reverse starts from the current shape.
static void DKGlassPauseFallbackAnimation(void) {
    ++gCollapseTransitionGeneration;
    UIViewPropertyAnimator *animator = gFallbackCollapseAnimator;
    gFallbackCollapseAnimator = nil;
    if (animator.state == UIViewAnimatingStateActive) {
        [animator stopAnimation:NO];
        [animator finishAnimationAtPosition:UIViewAnimatingPositionCurrent];
    }
}

static void DKGlassStopFallbackAnimation(void) {
    DKGlassPauseFallbackAnimation();
    gFallbackCollapseTransitioning = NO;
    [gFallbackCollapseSnapshot removeFromSuperview]; gFallbackCollapseSnapshot = nil;
}

static void DKGlassRestoreFallbackSides(void) API_AVAILABLE(ios(26.0)) {
    UIVisualEffectView *keys[] = {gPlusKey, gQuickPill, gProfileKey};
    for (NSUInteger index = 0; index < 3; index++) {
        UIVisualEffectView *key = keys[index];
        if (index < gFallbackSideTransforms.count) key.transform = gFallbackSideTransforms[index].CGAffineTransformValue;
        key.alpha = 1.0;
        key.contentView.alpha = 1.0;
        key.effect = DKGlassMakeGlassEffect(gGlassStyle, YES);
    }
    gFallbackSideTransforms = nil;
    gCollapseSideAnimating = NO;
}

// Snapshot only the tab content. The morphing background remains a live glass effect.
static UIView *DKGlassMakeExpandedSnapshot(CGRect frame) {
    UIView *snapshot = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, frame.size}];
    snapshot.userInteractionEnabled = NO;
    snapshot.accessibilityElementsHidden = YES;
    snapshot.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
        UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    NSMutableArray<UIView *> *buttons = [NSMutableArray array];
    DKGlassCollectTabButtons(gPlatter, buttons);
    for (UIView *button in buttons) {
        if (button.hidden || button.alpha <= 0.01 || CGRectIsEmpty(button.bounds)) continue;
        UIView *copy = [button snapshotViewAfterScreenUpdates:YES];
        if (!copy) continue;
        CGRect rect = [button convertRect:button.bounds toView:gDouyinBar];
        copy.frame = CGRectOffset(rect, -frame.origin.x, -frame.origin.y);
        [snapshot addSubview:copy];
    }
    return snapshot;
}

static void DKGlassSetFallbackCollapsed(BOOL collapsed) API_AVAILABLE(ios(26.0)) {
    if (!gFallbackCollapseKey) return;
    BOOL interrupted = gFallbackCollapseTransitioning;
    DKGlassPauseFallbackAnimation();
    if (gBarHost) {
        // 私有 provider 失效后不再依赖其隐藏状态，展开态退回公开 UITabBar。
        UITabBarController *oldHost = gBarHost;
        NSArray<UITabBarItem *> *items = gBar.items;
        UITabBarItem *selected = gBar.selectedItem;
        [oldHost.view removeFromSuperview];
        oldHost.delegate = nil;
        oldHost.viewControllers = @[];
        gBarHost = nil;
        gBar = [[UITabBar alloc] initWithFrame:gDouyinBar.bounds];
        gBar.delegate = gProxy;
        gBar.overrideUserInterfaceStyle = gGlassStyle;
        gBar.items = items;
        gBar.selectedItem = selected;
        gPlatter = nil;
        gCollapsePlatter = nil;
        gCollapseDot = nil;
        gMeasuredPlatterFrame = CGRectZero;
    }
    if (!interrupted) {
        // Lay out the expanded public bar once before hiding it for the morph.
        gUsingFallbackCollapse = NO;
        gCollapsed = NO;
        gCollapseSideAnimating = YES;
        DKGlassApplyItemImages();
        DKGlassTabBarRefresh();
        CGRect expanded = gPlatter ? [gPlatter convertRect:gPlatter.bounds toView:gDouyinBar] :
            [gBar convertRect:CGRectMake(gMetrics.inset, gMetrics.top, gGeometryTarget, gMetrics.height) toView:gDouyinBar];
        CGRect circle = gFallbackCollapseKey.frame;
        [gFallbackCollapseSnapshot removeFromSuperview];
        gFallbackCollapseKey.frame = expanded;
        gFallbackCollapseSnapshot = DKGlassMakeExpandedSnapshot(expanded);
        [gFallbackCollapseKey.contentView insertSubview:gFallbackCollapseSnapshot belowSubview:gFallbackCollapseIcon];
        gFallbackCollapseIcon.center = CGPointMake(CGRectGetMidX(gFallbackCollapseKey.bounds), CGRectGetMidY(gFallbackCollapseKey.bounds));
        gFallbackCollapseDot.center = CGPointMake(gFallbackCollapseIcon.center.x + kDKCollapseDotIconOffsetRatio.x * gFallbackCollapseIcon.bounds.size.width,
                                                 gFallbackCollapseIcon.center.y + kDKCollapseDotIconOffsetRatio.y * gFallbackCollapseIcon.bounds.size.width);
        gFallbackCollapseIcon.autoresizingMask = gFallbackCollapseDot.autoresizingMask =
            UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
            UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
        gFallbackCollapseHit.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        gFallbackCollapseHit.frame = gFallbackCollapseKey.bounds;
        if (!collapsed) gFallbackCollapseKey.frame = circle;
        gFallbackCollapseSnapshot.alpha = collapsed ? 1.0 : 0.0;
        gFallbackCollapseIcon.alpha = gFallbackCollapseDot.alpha = collapsed ? 0.0 : 1.0;
        gFallbackSideTransforms = @[[NSValue valueWithCGAffineTransform:gPlusKey.transform],
            [NSValue valueWithCGAffineTransform:gQuickPill.transform], [NSValue valueWithCGAffineTransform:gProfileKey.transform]];
    }
    gUsingFallbackCollapse = YES; gCollapsed = collapsed;
    gFallbackCollapseTransitioning = YES; gCollapseSideAnimating = YES;
    gFallbackCollapseLayoutSize = gDouyinBar.bounds.size;
    NSUInteger generation = ++gCollapseTransitionGeneration;
    // 原生失败时带来的 item 可能仍是圆键图；展开时恢复完整标题/图标样式。
    DKGlassApplyItemImages();
    DKGlassHostView().hidden = YES;
    DKGlassHostView().accessibilityElementsHidden = YES;
    gFallbackCollapseKey.hidden = NO;
    gFallbackCollapseKey.userInteractionEnabled = NO;
    gFallbackCollapseKey.accessibilityElementsHidden = YES;
    gFallbackCollapseHit.enabled = NO;
    if (!gFallbackCollapseKey.effect) gFallbackCollapseKey.effect = DKGlassMakeGlassEffect(gGlassStyle, YES);
    UIVisualEffectView *keys[] = {gPlusKey, gQuickPill, gProfileKey};
    for (NSUInteger index = 0; index < 3; index++) {
        keys[index].userInteractionEnabled = NO;
        keys[index].accessibilityElementsHidden = YES;
    }
    CGRect expanded = gPlatter ? [gPlatter convertRect:gPlatter.bounds toView:gDouyinBar] : gFallbackCollapseKey.frame;
    CGRect circle = DKTabBarCollapseCircleFrame(gDouyinBar.bounds, gMetrics.inset, gMetrics.top + gMetrics.height,
        CGRectGetHeight(expanded), (int)gHostSide);
    CGRect target = collapsed ? circle : expanded;
    if (!interrupted) {
        for (NSUInteger index = 0; index < 3; index++) {
            UIVisualEffectView *key = keys[index];
            CGAffineTransform base = gFallbackSideTransforms[index].CGAffineTransformValue;
            key.alpha = 1.0;
            if (!collapsed) {
                key.transform = DKTabBarCollapseSideTransform(base, key.center, circle);
                key.contentView.alpha = 0.0;
                key.effect = nil;
            }
        }
    }
    NSTimeInterval duration = UIAccessibilityIsReduceMotionEnabled() ? 0.0 : 0.4;
    void (^changes)(void) = ^{
        gFallbackCollapseKey.frame = target;
        gFallbackCollapseSnapshot.alpha = collapsed ? 0.0 : 1.0;
        gFallbackCollapseIcon.alpha = gFallbackCollapseDot.alpha = collapsed ? 1.0 : 0.0;
        UIVisualEffectView *sideKeys[] = {gPlusKey, gQuickPill, gProfileKey};
        for (NSUInteger index = 0; index < 3; index++) {
            UIVisualEffectView *key = sideKeys[index];
            CGAffineTransform base = gFallbackSideTransforms[index].CGAffineTransformValue;
            CGAffineTransform transform = DKTabBarCollapseSideTransform(base, key.center, circle);
            key.transform = collapsed ? transform : base;
            key.contentView.alpha = collapsed ? 0.0 : 1.0;
            key.effect = collapsed ? nil : DKGlassMakeGlassEffect(gGlassStyle, YES);
        }
        [gFallbackCollapseKey layoutIfNeeded];
    };
    void (^complete)(void) = ^{
        if (generation != gCollapseTransitionGeneration) return;
        gFallbackCollapseAnimator = nil; gFallbackCollapseTransitioning = NO;
        gPlusKey.hidden = gQuickPill.hidden = gProfileKey.hidden = YES;
        DKGlassRestoreFallbackSides();
        gFallbackCollapseKey.userInteractionEnabled = collapsed;
        gFallbackCollapseKey.accessibilityElementsHidden = !collapsed;
        gFallbackCollapseHit.enabled = collapsed;
        if (!collapsed) {
            gUsingFallbackCollapse = NO;
            gFallbackCollapseKey.hidden = YES;
            [gFallbackCollapseSnapshot removeFromSuperview]; gFallbackCollapseSnapshot = nil;
        }
        DKGlassTabBarRefresh();
    };
    if (duration == 0) { [UIView performWithoutAnimation:changes]; complete(); }
    else {
        gFallbackCollapseAnimator = [[UIViewPropertyAnimator alloc] initWithDuration:duration dampingRatio:0.86 animations:changes];
        [gFallbackCollapseAnimator addCompletion:^(__unused UIViewAnimatingPosition position) { complete(); }];
        [gFallbackCollapseAnimator startAnimation];
    }
    DKAudioVisualizerLayout(gDouyinBar);
    DKRuntimeLogEvent(@"tab_bar", @"collapse_changed", @{@"collapsed": @(collapsed), @"backend": @"glass_circle", @"side": @(gHostSide)});
}

void DKGlassTabBarSetCollapsed(BOOL collapsed) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKGlassTabBarSetCollapsed(collapsed); });
        return;
    }
    if (!gBar || gHostSide == DKTabBarCollapseSideOff || collapsed == gCollapsed) return;
    if (collapsed) DKQuickActionsMenuDismiss();
    if (gUsingFallbackCollapse) {
        if (@available(iOS 26.0, *)) DKGlassSetFallbackCollapsed(collapsed);
        return;
    }
    id provider = nil;
    @try { provider = DKGlassNativeCollapseProvider(); } @catch (__unused NSException *exception) {}
    if (!provider) {
        if (@available(iOS 26.0, *)) DKGlassSetFallbackCollapsed(collapsed);
        return;
    }

    // 图片先换好：圆键沿用选中项的图。
    gCollapsed = collapsed;
    gCollapseSideAnimating = YES;
    DKGlassApplyItemImages();
    NSUInteger generation = ++gCollapseTransitionGeneration;
    @try {
        [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0.0 : 0.4 delay:0.0
            usingSpringWithDamping:0.86 initialSpringVelocity:0.0
            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
            animations:^{
                ((void (*)(id, SEL, BOOL))objc_msgSend)(provider, NSSelectorFromString(@"setMinimized:"), collapsed);
                [gBarHost.view layoutIfNeeded];
            } completion:nil];
    } @catch (__unused NSException *exception) {
        if (@available(iOS 26.0, *)) DKGlassSetFallbackCollapsed(collapsed);
        return;
    }
    DKGlassAnimatePlusKey();
    DKRuntimeLogEvent(@"tab_bar", @"collapse_changed", @{@"collapsed": @(collapsed), @"backend": @"native", @"side": @(gHostSide)});
    if (collapsed) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation != gCollapseTransitionGeneration || !gCollapsed || gUsingFallbackCollapse) return;
        UIView *circle = gCollapsePlatter;
        BOOL displayed = circle.window != nil;
        if (displayed && !CGRectIntersectsRect([circle convertRect:circle.bounds toView:circle.window], circle.window.bounds)) displayed = NO;
        for (UIView *view = circle; view; view = view.superview) {
            if (view.hidden || view.alpha <= 0.01) { displayed = NO; break; }
        }
        if (displayed) return;
        // 有入口但当前系统未建立可见圆底时，恢复系统状态后转独立圆键。
        gUsingFallbackCollapse = YES;
        @try { ((void (*)(id, SEL, BOOL))objc_msgSend)(provider, NSSelectorFromString(@"setMinimized:"), NO); }
        @catch (__unused NSException *exception) {}
        if (@available(iOS 26.0, *)) DKGlassSetFallbackCollapsed(YES);
    });
}

// 点圆键由系统直接展开，胶囊一显示就同步状态，拍摄键与系统形变同时开始。
void DKGlassTabBarPlatterDidShow(UIView *platter) {
    if (gUsingFallbackCollapse || !gCollapsed || platter != gPlatter) return;
    gCollapsed = NO;
    gCollapseSideAnimating = YES;
    gCollapseTransitionGeneration++;
    DKGlassApplyItemImages();
    DKGlassAnimatePlusKey();
}

UIView *DKGlassTabBarCollapsePlatter(void) {
    return gUsingFallbackCollapse ? gFallbackCollapseKey : gCollapsePlatter;
}

CGRect DKGlassTabBarCollapseFrame(void) {
    return gUsingFallbackCollapse ? gFallbackCollapseKey.frame : gCollapseFrame;
}

UIView *DKGlassTabBarCollapsedHitView(void) {
    if (gUsingFallbackCollapse && (gCollapsed || gFallbackCollapseTransitioning)) return gFallbackCollapseKey;
    return gCollapsed ? gCollapsePlatter : nil;
}

#pragma mark - Hook

%group DKGlassTabBarHooks

%hook AWENormalModeTabBar

- (void)layoutSubviews {
    %orig;
    if (@available(iOS 26.0, *)) DKGlassUpdate(self);
}

%end

// 角标变化不一定伴随底栏重新布局（收到推送时就不会），故在抖音写入角标的两个入口上
// 立即重跑一次同步。逐帧同步只兜稳态。
%hook AWENormalModeTabBarGeneralButton

- (id)p_showBadgeWithStyle:(unsigned long long)style count:(long long)count text:(id)text config:(id)config {
    id result = %orig;
    if (gBar) DKGlassSyncBadges();
    return result;
}

- (void)hideBadge {
    %orig;
    if (gBar) DKGlassSyncBadges();
}

%end

// 这两个子视图是外部改写底栏内容的落点：TextView 里写 label.text 改标题，
// BadgeContainerView 里隐掉 DUXBadge；改动后都需 DKGlassScheduleMirror 补读一次。
%hook AWENormalModeTabBarTextView

- (void)layoutSubviews {
    %orig;
    DKGlassScheduleMirror();
}

// 抖音写文字色的两个入口；AWENormalModeTabBarFeedView 继承本类且不重写这两个方法，故一处覆盖四颗。
// 布局时读到的是写入前的旧值（写色不触发布局），%orig 之后补读一次，合并调度保证一轮最多一趟。
// 两处各自记数：某个长期为 0 说明该入口多余。
- (void)textColorChangedWithSelectedStatus:(BOOL)selected {
    %orig;
    gInkColorHits++;
    DKGlassScheduleMirror();
}

- (void)tabbarStatusDidChanged:(long long)status animated:(BOOL)animated {
    %orig;
    gInkStatusHits++;
    DKGlassScheduleMirror();
}

%end

%hook AWENormalModeTabBarInnerViewUIConfig

- (void)setTextColor:(UIColor *)textColor {
    %orig;
    DKGlassScheduleMirror();
}

%end

%hook AWENormalModeTabBarBadgeContainerView

- (void)layoutSubviews {
    %orig;
    DKGlassScheduleMirror();
}

%end

%end

#pragma mark - 设置项注册

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    DKSettingsRegister(DKKeyGlassTabBar, ^AWESettingItemModel *{
        // 选定后立刻生效，不必等抖音下一次布局。
        AWESettingItemModel *item = DKMakeGlassChoice(DKKeyGlassTabBar, DKKeyGlassTabBarClear, @"悬浮玻璃底栏", ^{
            // 玻璃接管与否决定抖音底栏背景归谁管，背景让位与底栏页面沉浸跟着重判。
            DKTabBarBackdropSetNeedsUpdate();
            DKTabBarPageImmersionSetNeedsUpdate();
            DKDoubleColumnImmersionSetNeedsUpdate();
            DKPlaybackOverlayRefresh();
            AWENormalModeTabBar *bar = gDouyinBar;
            if (@available(iOS 26.0, *)) {
                if (!bar) return;
                // 材质变了但深浅色没变，DKGlassApplyStyle 会因档位相同而空转；
                // 复位它，让拍摄圆键的 effect 也跟着重建。
                gGlassStyle = UIUserInterfaceStyleUnspecified;
                DKGlassUpdate(bar);
            }
        });
        return DKSettingsWithInfo(item,
            @"悬浮底栏、清屏按钮与长按倍速提示共用此材质；清屏按钮按原生分组悬浮，长视频的后退、暂停与前进共用胶囊。"
            @"模糊玻璃使用系统 Regular；清透玻璃显示更多背后视频细节。");
    });

    DKSettingsRegister(DKKeyGlassTabBarCollapseHideDot, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyGlassTabBarCollapseHideDot, @"收缩后不显示未读红点",
            @"开启后，底栏收缩成圆形按钮时不显示未读红点。底栏展开后，角标照常显示。");
        return DKSettingsOnChange(item, ^{ DKGlassSyncBadges(); });
    });

    DKSettingsRegister(DKKeyGlassTabBarTriPod, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyGlassTabBarTriPod, @"三段式液态玻璃底栏",
            @"闪电：单击打开液态玻璃工具菜单，可下载视频、音频、封面和复制文案，并进入设置或拍摄；双击拍摄、长按切换倍速。右侧头像：个人页。飞机最近分享仍在适配。需先开启悬浮玻璃底栏。");
        return DKSettingsOnChange(item, ^{
            gProfileAvatarLoaded = NO;
            DKGlassTabBarRefresh();
        });
    });

    if (DKGlassOSAvailable()) {
        %init(DKGlassTabBarHooks);
    }
}

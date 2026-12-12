#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
// DKTopBarFPSBadge.xm — 首页顶栏右侧实时刷新率（Hz）液态玻璃胶囊（支持 iOS 26 UIGlassEffect 与低版本磨砂）。

#import "DKTopBarFPSBadge.h"
#import "DKAdjustRange.h"
#import "DKGlassGuard.h"
#import "DKDySkinTheme.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKTopBarAlpha.h"
#import "DKTopBarGlassMetrics.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"
#import "DouyinHeaders.h"

#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <objc/runtime.h>

typedef NS_ENUM(NSInteger, DKTopBarFPSMode) {
    DKTopBarFPSModeOff = 0,
    DKTopBarFPSModeReplaceSearch = 1,
    DKTopBarFPSModeBesideSearch = 2,
};

typedef NS_ENUM(NSInteger, DKTopBarFPSColorMode) {
    DKTopBarFPSColorAdaptive = 0,
    DKTopBarFPSColorRainbow = 1,
    DKTopBarFPSColorMonochrome = 2,
};

static char kDKFPSBadgeViewKey;
static NSHashTable<AWEFeedTopBarContainer *> *gDKFPSContainers;

@interface DKFPSBadgeView : UIView
@property (nonatomic, strong) UIVisualEffectView *backdropView;
@property (nonatomic, strong) UIView *dotView;
@property (nonatomic, strong) UILabel *hzLabel;
@property (nonatomic, strong) CADisplayLink *displayLink;
@property (nonatomic) CFTimeInterval lastTick;
@property (nonatomic) NSUInteger frameCount;
@property (nonatomic) double smoothedFPS;
@property (nonatomic) CGFloat rainbowHue;
@property (nonatomic) BOOL lightTheme;
@property (nonatomic) BOOL clearGlass;
@property (nonatomic) BOOL themed;
@property (nonatomic) BOOL pollingHiddenAncestor;
- (void)applySize:(CGFloat)size lightTheme:(BOOL)lightTheme clearGlass:(BOOL)clearGlass;
- (void)updateAppearance;
@end

@implementation DKFPSBadgeView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.clipsToBounds = NO;

        _backdropView = [[UIVisualEffectView alloc] initWithEffect:nil];
        _backdropView.userInteractionEnabled = NO;
        _backdropView.clipsToBounds = YES;
        _backdropView.layer.borderWidth = 0.6;
        [self addSubview:_backdropView];

        _dotView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 5.0, 5.0)];
        _dotView.layer.cornerRadius = 2.5;
        _dotView.layer.shadowOffset = CGSizeZero;
        _dotView.layer.shadowRadius = 3.5;
        _dotView.layer.shadowOpacity = 0.85;
        [self addSubview:_dotView];

        _hzLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _hzLabel.textAlignment = NSTextAlignmentCenter;
        _hzLabel.font = [UIFont monospacedDigitSystemFontOfSize:9.5 weight:UIFontWeightBold];
        _hzLabel.adjustsFontSizeToFitWidth = YES;
        _hzLabel.minimumScaleFactor = 0.75;
        _hzLabel.text = @"60 Hz";
        [self addSubview:_hzLabel];

        _smoothedFPS = 60.0;
        _rainbowHue = 0.42;

        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(appDidBecomeActive)
                                                   name:UIApplicationDidBecomeActiveNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(appWillResignActive)
                                                   name:UIApplicationWillResignActiveNotification object:nil];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_displayLink invalidate];
    _displayLink = nil;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self syncDisplayLink];
}

- (void)setHidden:(BOOL)hidden {
    [super setHidden:hidden];
    [self syncDisplayLink];
}

- (void)setAlpha:(CGFloat)alpha {
    [super setAlpha:alpha];
    [self syncDisplayLink];
}

- (void)appDidBecomeActive {
    [self syncDisplayLink];
}

- (void)appWillResignActive {
    _displayLink.paused = YES;
    _lastTick = 0;
    _frameCount = 0;
}

- (void)syncDisplayLink {
    BOOL active = self.window && !self.hidden && self.alpha > 0.01
        && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    if (active) {
        if (!_displayLink) {
            _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(onTick:)];
            _pollingHiddenAncestor = NO;
            [_displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        }
        _displayLink.paused = NO;
    } else {
        // A display link retains its target. Release detached badges instead
        // of keeping one paused callback alive per recycled top bar.
        if (!self.window) { [_displayLink invalidate]; _displayLink = nil; }
        else _displayLink.paused = YES;
        _lastTick = 0;
        _frameCount = 0;
    }
}

- (void)onTick:(CADisplayLink *)link {
    // Recycled top bars can stay in the window below a hidden parent. Keep a
    // cheap visibility probe so they resume without observing every ancestor,
    // but do not sample/update the badge at display rate while invisible.
    BOOL visible = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    for (UIView *view = self; visible && view; view = view.superview)
        if (view.hidden || view.alpha <= .01) visible = NO;
    if (!visible) {
        if (!_pollingHiddenAncestor) {
            link.preferredFramesPerSecond = 10;
            _pollingHiddenAncestor = YES;
        }
        _lastTick = 0;
        _frameCount = 0;
        return;
    }
    if (_pollingHiddenAncestor) {
        link.preferredFramesPerSecond = 0;
        _pollingHiddenAncestor = NO;
        _lastTick = 0;
        _frameCount = 0;
        return;
    }
    CFTimeInterval now = link.timestamp;
    if (_lastTick <= 0) {
        _lastTick = now;
        _frameCount = 0;
        return;
    }
    _frameCount++;
    CFTimeInterval elapsed = now - _lastTick;
    if (elapsed < 0.25) return;

    double measured = (double)_frameCount / elapsed;
    _lastTick = now;
    _frameCount = 0;

    if (measured > 125.0) measured = 120.0;
    if (measured < 1.0) measured = 1.0;
    _smoothedFPS = _smoothedFPS * 0.35 + measured * 0.65;
    NSInteger displayHz = MAX(1, MIN(120, llround(_smoothedFPS)));

    _rainbowHue = fmod(_rainbowHue + 0.045, 1.0);
    NSString *text = [NSString stringWithFormat:@"%ld Hz", (long)displayHz];
    if (![_hzLabel.text isEqualToString:text]) _hzLabel.text = text;
    [self updateAccentForHz:displayHz];
}

- (UIColor *)accentColorForHz:(NSInteger)hz {
    DKTopBarFPSColorMode colorMode = (DKTopBarFPSColorMode)DKPrefInteger(DKKeyTopBarFPSColorMode);
    if (colorMode == DKTopBarFPSColorMonochrome) {
        return _lightTheme ? [UIColor colorWithWhite:0.12 alpha:0.95] : [UIColor colorWithWhite:1.0 alpha:0.95];
    }
    if (colorMode == DKTopBarFPSColorRainbow) {
        return [UIColor colorWithHue:_rainbowHue saturation:0.75 brightness:0.98 alpha:1.0];
    }
    if (hz >= 55) {
        return [UIColor colorWithRed:0.22 green:0.88 blue:0.68 alpha:1.0];
    }
    if (hz >= 40) {
        return [UIColor colorWithRed:0.98 green:0.76 blue:0.24 alpha:1.0];
    }
    return [UIColor colorWithRed:0.98 green:0.38 blue:0.42 alpha:1.0];
}

- (void)updateAccentForHz:(NSInteger)hz {
    UIColor *accent = [self accentColorForHz:hz];
    if (![_dotView.backgroundColor isEqual:accent]) _dotView.backgroundColor = accent;
    if (!_dotView.layer.shadowColor || !CGColorEqualToColor(_dotView.layer.shadowColor, accent.CGColor))
        _dotView.layer.shadowColor = accent.CGColor;
    if (![_hzLabel.textColor isEqual:accent]) _hzLabel.textColor = accent;
}

- (void)updateAppearance {
    if (@available(iOS 26.0, *)) {
        UIGlassEffect *effect = [UIGlassEffect effectWithStyle:_clearGlass ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
        if (_themed) effect.tintColor = DKDySkinFill(!_lightTheme, _clearGlass);
        else if (_clearGlass) effect.tintColor = DKGlassTintForStyle(_lightTheme ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark);
        effect.interactive = YES;
        _backdropView.effect = effect;
        _backdropView.layer.borderWidth = 0.0;
    } else {
        UIBlurEffectStyle style = _lightTheme ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark;
        _backdropView.effect = [UIBlurEffect effectWithStyle:style];
        _backdropView.layer.borderWidth = 0.5;
        _backdropView.layer.borderColor = [UIColor colorWithWhite:(_lightTheme ? 0.0 : 1.0) alpha:(_lightTheme ? 0.12 : 0.20)].CGColor;
    }
    if (_themed) {
        _backdropView.layer.borderWidth = .8;
        _backdropView.layer.borderColor = DKDySkinRim(!_lightTheme).CGColor;
    }
    [self updateAccentForHz:MAX(1, MIN(120, llround(_smoothedFPS)))];
}

- (void)applySize:(CGFloat)size lightTheme:(BOOL)lightTheme clearGlass:(BOOL)clearGlass {
    BOOL themed = DKDySkinEnabled();
    BOOL needStyle = _themed != themed || (_lightTheme != lightTheme) || (_clearGlass != clearGlass) || !_backdropView.effect;
    _themed = themed;
    _lightTheme = lightTheme;
    _clearGlass = clearGlass;
    if (needStyle) [self updateAppearance];
    if (CGRectGetWidth(self.bounds) == size && CGRectGetHeight(self.bounds) == size) return;

    self.bounds = CGRectMake(0, 0, size, size);
    _backdropView.frame = self.bounds;
    _backdropView.layer.cornerRadius = size / 2.0;

    CGFloat dotSize = MAX(4.5, round(size * 0.125));
    _dotView.bounds = CGRectMake(0, 0, dotSize, dotSize);
    _dotView.layer.cornerRadius = dotSize / 2.0;
    _dotView.center = CGPointMake(size / 2.0, size * 0.30);

    CGFloat fontSize = MAX(8.0, size * 0.22);
    _hzLabel.font = [UIFont monospacedDigitSystemFontOfSize:fontSize weight:UIFontWeightBold];
    _hzLabel.frame = CGRectMake(3.0, size * 0.42, size - 6.0, size * 0.40);
}

@end

static DKTopBarFPSMode DKCurrentFPSMode(void) {
    NSInteger val = DKPrefInteger(DKKeyTopBarFPSBadge);
    if (val == DKTopBarFPSModeReplaceSearch || val == DKTopBarFPSModeBesideSearch) {
        return (DKTopBarFPSMode)val;
    }
    return DKTopBarFPSModeOff;
}

static char kDKFPSHiddenCustomViewKey;

// 隐藏搜索只管理自己的透明 mask。不能复用全局淡出标记，否则关闭 FPS 会
// 清掉入口显隐功能的 mask；两份注入也不能把彼此的帧率内容当作原生图标。
@interface DKFPSSearchMaskBinding : NSObject
@property (nonatomic, weak) UIView *target;
@property (nonatomic, strong) CALayer *mask;
- (void)hide;
- (void)restore;
@end

@implementation DKFPSSearchMaskBinding
- (void)hide {
    UIView *target = self.target;
    if (!target || (target.layer.mask && target.layer.mask != self.mask)) return;
    if (!self.mask) self.mask = [CALayer layer];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.mask.frame = CGRectInset(target.bounds, -target.bounds.size.width, -target.bounds.size.height);
    self.mask.backgroundColor = UIColor.clearColor.CGColor;
    target.layer.mask = self.mask;
    [CATransaction commit];
}
- (void)restore {
    UIView *target = self.target;
    if (self.mask && target.layer.mask == self.mask) target.layer.mask = nil;
}
- (void)dealloc { [self restore]; }
@end

static BOOL DKFPSIsBadgeView(UIView *view) {
    // Objective-C 类可能来自另一份 image；只比较本地 Class 指针会漏掉它。
    for (Class cls = object_getClass(view); cls; cls = class_getSuperclass(cls)) {
        if ([NSStringFromClass(cls) isEqualToString:@"DKFPSBadgeView"]) return YES;
    }
    return NO;
}

static void DKFPSHideSearchSubviews(AWEHPTopBarCTAItemView *rightItem, UIView *badge, BOOL hide) {
    if (!rightItem) return;
    NSMutableArray<DKFPSSearchMaskBinding *> *bindings = objc_getAssociatedObject(rightItem, &kDKFPSHiddenCustomViewKey);
    if (!hide) {
        for (DKFPSSearchMaskBinding *binding in bindings) [binding restore];
        objc_setAssociatedObject(rightItem, &kDKFPSHiddenCustomViewKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }

    // 保留玻璃圆底和 FPS 内容，原生 hidden / alpha / 非本模块 mask 一律不改。
    NSMutableArray<UIView *> *targets = [NSMutableArray array];
    UIView *custom = rightItem.customView;
    if (custom && custom != badge && !DKFPSIsBadgeView(custom)
        && ![custom isKindOfClass:UIVisualEffectView.class]) [targets addObject:custom];
    for (UIView *sub in rightItem.subviews) {
        if (sub == badge || DKFPSIsBadgeView(sub) || [sub isKindOfClass:UIVisualEffectView.class]) continue;
        if (![targets containsObject:sub]) [targets addObject:sub];
    }
    if (!bindings) bindings = [NSMutableArray array];
    for (DKFPSSearchMaskBinding *binding in [bindings copy]) {
        if (!binding.target || ![targets containsObject:binding.target]) {
            [binding restore];
            [bindings removeObject:binding];
        }
    }
    for (UIView *target in targets) {
        DKFPSSearchMaskBinding *binding = nil;
        for (DKFPSSearchMaskBinding *existing in bindings) {
            if (existing.target == target) { binding = existing; break; }
        }
        if (!binding) {
            binding = [DKFPSSearchMaskBinding new];
            binding.target = target;
            [bindings addObject:binding];
        }
        [binding hide];
    }
    objc_setAssociatedObject(rightItem, &kDKFPSHiddenCustomViewKey, bindings, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void DKTopBarFPSBadgeSync(AWEFeedTopBarContainer *container) {
    if (!container || CGRectIsEmpty(container.bounds)) return;
    if (!gDKFPSContainers) gDKFPSContainers = [NSHashTable weakObjectsHashTable];
    [gDKFPSContainers addObject:container];

    DKFPSBadgeView *badge = objc_getAssociatedObject(container, &kDKFPSBadgeViewKey);
    DKTopBarFPSMode mode = DKCurrentFPSMode();
    UIView *rightRaw = [container respondsToSelector:@selector(discoverEntranceContentView)]
        ? container.discoverEntranceContentView : nil;
    AWEHPTopBarCTAItemView *rightItem = [rightRaw isKindOfClass:%c(AWEHPTopBarCTAItemView)]
        ? (AWEHPTopBarCTAItemView *)rightRaw : nil;

    if (mode == DKTopBarFPSModeOff) {
        DKFPSHideSearchSubviews(rightItem, badge, NO);
        if (badge) {
            [badge removeFromSuperview];
            objc_setAssociatedObject(container, &kDKFPSBadgeViewKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    if (!badge) {
        badge = [[DKFPSBadgeView alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(container, &kDKFPSBadgeViewKey, badge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    BOOL glassOn = DKGlassOSAvailable() && DKPrefBool(DKKeyTopBarGlass);
    BOOL clear = DKPrefBool(DKKeyTopBarGlassClear);
    BOOL searchShown = (DKPrefInteger(DKKeyTopBarSearchMode) == 0);
    CGFloat heightScale = glassOn ? MAX(DKAdjustValue(DKKeyTopBarGlassHeight), 1) / 100.0 : 0.88;
    AWEFeedMultiTabSegmentedControl *seg = [container respondsToSelector:@selector(segmentControlView)]
        ? container.segmentControlView : nil;
    UIScrollView *wrapper = [seg respondsToSelector:@selector(multiTabSegmentedControlScollWrapperView)]
        ? seg.multiTabSegmentedControlScollWrapperView : nil;
    DKTopBarGlassMetrics metrics = DKTopBarGlassComputeMetrics((DKTopBarGlassInput){
        .containerWidth = CGRectGetWidth(container.bounds),
        .contentWidth = wrapper ? wrapper.contentSize.width : 0.0,
        .heightScale = heightScale,
        .lengthScale = glassOn ? MAX(DKAdjustValue(DKKeyTopBarGlassLength), 1) / 100.0 : 1.0,
    });
    CGFloat circleDiameter = metrics.height;
    BOOL lightTheme = (seg && [seg respondsToSelector:@selector(isLightTheme)]) ? seg.isLightTheme : NO;
    [badge applySize:circleDiameter lightTheme:lightTheme clearGlass:clear];

    // 替换搜索位且右槽存在时，直接挂入 rightItem，与 DKTopBarGlass 圆钮共享同一坐标系与显隐层级
    if (mode == DKTopBarFPSModeReplaceSearch && rightItem && !CGRectIsEmpty(rightItem.bounds) && searchShown) {
        if (badge.superview != rightItem) {
            [rightItem addSubview:badge];
        }
        badge.backdropView.hidden = glassOn;
        CGFloat cx = glassOn ? metrics.rightCenterX : CGRectGetMidX(rightItem.bounds);
        CGFloat cy = CGRectGetMidY(rightItem.bounds);
        badge.center = CGPointMake(cx, cy);
        badge.alpha = 1.0;
        DKFPSHideSearchSubviews(rightItem, badge, YES);
        [rightItem bringSubviewToFront:badge];
        return;
    }

    // 其余情况（搜索被隐藏/移除，或「搜索左侧并列」模式）挂在 container 上，并正确转换槽位坐标
    if (badge.superview != container) {
        [container addSubview:badge];
    }
    badge.backdropView.hidden = NO;

    CGRect slotRect = (rightRaw && !CGRectIsEmpty(rightRaw.bounds))
        ? [rightRaw convertRect:rightRaw.bounds toView:container]
        : CGRectZero;
    CGFloat midY = !CGRectIsEmpty(slotRect) ? CGRectGetMidY(slotRect) : CGRectGetMidY(container.bounds);
    CGPoint targetCenter;
    if (mode == DKTopBarFPSModeReplaceSearch) {
        DKFPSHideSearchSubviews(rightItem, badge, YES);
        CGFloat cx = !CGRectIsEmpty(slotRect)
            ? (glassOn ? (CGRectGetMaxX(slotRect) - 12.0 - circleDiameter / 2.0) : CGRectGetMidX(slotRect))
            : (CGRectGetWidth(container.bounds) - 12.0 - circleDiameter / 2.0);
        targetCenter = CGPointMake(cx, midY);
    } else {
        DKFPSHideSearchSubviews(rightItem, badge, NO);
        CGFloat rightCircleCenterX = CGRectGetWidth(container.bounds) - 12.0 - circleDiameter / 2.0;
        if (!CGRectIsEmpty(slotRect) && !glassOn) {
            rightCircleCenterX = MIN(rightCircleCenterX, CGRectGetMidX(slotRect));
        }
        targetCenter = CGPointMake(rightCircleCenterX - circleDiameter - 8.0, midY);
    }

    badge.center = targetCenter;
    badge.alpha = DKTopBarAlphaFactor();
    [container bringSubviewToFront:badge];
}

void DKTopBarFPSBadgeRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKTopBarFPSBadgeRefresh(); });
        return;
    }
    for (AWEFeedTopBarContainer *container in gDKFPSContainers.allObjects) {
        DKTopBarFPSBadgeSync(container);
        [container setNeedsLayout];
    }
}

%hook AWEHPTopBarCTAItemView

- (void)layoutSubviews {
    %orig;
    if (DKCurrentFPSMode() == DKTopBarFPSModeOff) return;
    Class containerCls = %c(AWEFeedTopBarContainer);
    for (UIView *p = self.superview; p; p = p.superview) {
        if (containerCls && [p isKindOfClass:containerCls]) {
            AWEFeedTopBarContainer *c = (AWEFeedTopBarContainer *)p;
            if ([c respondsToSelector:@selector(discoverEntranceContentView)] && c.discoverEntranceContentView == self) {
                DKTopBarFPSBadgeSync(c);
            }
            break;
        }
    }
}

%end

%hook AWEFeedTopBarContainer

- (void)layoutSubviews {
    %orig;
    DKTopBarFPSBadgeSync(self);
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) DKTopBarFPSBadgeSync(self);
}

- (void)setAlpha:(CGFloat)alpha {
    %orig;
    DKFPSBadgeView *badge = objc_getAssociatedObject(self, &kDKFPSBadgeViewKey);
    if (badge) [badge syncDisplayLink];
}

%end

%hook AWEFeedMultiTabSegmentedControl

- (void)setIsLightTheme:(BOOL)isLightTheme {
    BOOL changed = self.isLightTheme != isLightTheme;
    %orig;
    if (!changed) return;
    UIView *container = self.superview.superview;
    if ([container isKindOfClass:%c(AWEFeedTopBarContainer)]) {
        DKTopBarFPSBadgeSync((AWEFeedTopBarContainer *)container);
    }
}

%end

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    DKSettingsRegister(DKKeyTopBarFPSBadge, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKSettingsWithInfo(
            DKMakeChoice(DKKeyTopBarFPSBadge, @"顶栏实时刷新率", @[ @"关闭", @"替换搜索位（点击仍可搜）", @"搜索左侧并列" ]),
            @"在首页顶栏右侧显示实时帧率（Hz）液态玻璃圆钮。替换搜索位时默认保留隐藏区域点击搜索。");
        return DKSettingsOnChange(item, ^{ DKTopBarFPSBadgeRefresh(); });
    });
    DKSettingsRegister(DKKeyTopBarFPSColorMode, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyTopBarFPSColorMode, @"刷新率圆钮配色", @[ @"随帧率变色", @"彩虹流光", @"跟随玻璃纯色" ]);
        return DKSettingsOnChange(item, ^{ DKTopBarFPSBadgeRefresh(); });
    });
    %init;
}

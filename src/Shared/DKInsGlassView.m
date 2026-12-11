#import "DKInsGlassView.h"
#import "DKGlassFlexView.h"
#import "DKInsFauxLiquidGlassView.h"
#import <QuartzCore/QuartzCore.h>

// Material parameters from DYins 1.1.1's helper at 0x20a9c8–0x20ac7c.
// The separate faux class is restored from 0x1d1ad0–0x1d2c50.
// Fallback backing/filter strength follows 0x1d3268 / 0x1d36d8; its fraction
// comes from 0x1c92fc (the original preference defaults to 15 percent).
static CGFloat DKInsGlassBlurFraction(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id saved = [defaults objectForKey:@"DYInsTabBarBlurPercent"];
    NSInteger percent = saved ? [defaults integerForKey:@"DYInsTabBarBlurPercent"] : 15;
    return MIN(MAX(percent, 0), 100) / 100.0;
}

@interface DKInsGlassView ()
@property(nonatomic, strong) DKGlassFlexView *glass;
@property(nonatomic, strong) DKInsFauxLiquidGlassView *faux;
@property(nonatomic) BOOL configured, dark, clear, highlight;
@property(nonatomic) CGFloat radius;
@property(nonatomic) CGFloat blurFraction;
- (void)updateFallbackMaterial;
- (void)updateFallbackFilters;
@end

@implementation DKInsGlassView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.backgroundColor = UIColor.clearColor;
        _glass = [[DKGlassFlexView alloc] initWithEffect:nil];
        _glass.userInteractionEnabled = NO;
        _glass.accessibilityElementsHidden = YES;
        _glass.clipsToBounds = YES;
        [self addSubview:_glass];
    }
    return self;
}
- (UIVisualEffectView *)effectView { return self.glass; }
- (UIView *)contentView { return self.glass.contentView; }
- (void)setFlexSourceView:(UIView *)source {
    _flexSourceView = source;
    self.glass.flexSourceView = source;
}
- (void)configureDark:(BOOL)dark clearStyle:(BOOL)clear cornerRadius:(CGFloat)radius highlight:(BOOL)highlight {
    BOOL changed = !self.configured || self.dark != dark || self.clear != clear || self.highlight != highlight;
    BOOL radiusChanged = !self.configured || self.radius != radius;
    self.dark = dark; self.clear = clear; self.highlight = highlight; self.radius = MAX(0, radius);
    if (changed) {
        self.glass.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        if (@available(iOS 26.0, *)) {
            UIGlassEffect *effect = [UIGlassEffect effectWithStyle:clear ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
            effect.interactive = YES;
            effect.tintColor = clear ? [UIColor colorWithWhite:1 alpha:dark ? .06 : .22]
                : dark ? [UIColor colorWithRed:.10 green:.11 blue:.14 alpha:.46] : [UIColor colorWithWhite:.96 alpha:.52];
            self.glass.effect = effect;
        } else {
            if (!self.faux) {
                self.faux = [DKInsFauxLiquidGlassView new];
                [self.glass.contentView insertSubview:self.faux atIndex:0];
            }
            [self updateFallbackMaterial];
        }
        if (@available(iOS 26.0, *)) {
            self.glass.layer.borderWidth = .65;
            self.glass.layer.borderColor = [UIColor colorWithWhite:1 alpha:clear ? .28 : .18].CGColor;
        } else {
            // The original fallback returns before the native border branch;
            // its rim is drawn by DKInsFauxLiquidGlassView's masked gradient.
            self.glass.layer.borderWidth = 0;
            self.glass.layer.borderColor = nil;
        }
    }
    if (changed || radiusChanged) [self.faux configureDark:dark clearStyle:clear cornerRadius:self.radius highlight:highlight];
    self.configured = YES;
    [self setNeedsLayout];
}
- (void)updateFallbackMaterial {
    self.blurFraction = DKInsGlassBlurFraction();
    BOOL blur = self.blurFraction > .005;
    self.glass.effect = blur ? [UIBlurEffect effectWithStyle:self.dark
        ? UIBlurEffectStyleSystemThinMaterialDark : UIBlurEffectStyleSystemUltraThinMaterialLight] : nil;
    if (self.dark) {
        self.glass.backgroundColor = blur
            ? [UIColor colorWithRed:.06 green:.08 blue:.11 alpha:self.clear ? .11 : .16]
            : [UIColor colorWithRed:.07 green:.09 blue:.12 alpha:self.clear ? .22 : .32];
    } else {
        self.glass.backgroundColor = [UIColor colorWithWhite:1 alpha:blur
            ? (self.clear ? .14 : .22) : (self.clear ? .28 : .40)];
    }
    [self updateFallbackFilters];
}
- (void)updateFallbackFilters {
    if (self.blurFraction <= .005) return;
    CGFloat fraction = self.blurFraction;
    CGFloat blurRadius = MAX(0, MIN(fraction * 18, 20));
    CGFloat backdropAlpha = MIN(.35 + fraction * .65, 1);
    CGFloat fallbackAlpha = MAX(.05, MIN(fraction, 1));
    CGFloat washAlpha = self.clear ? 0 : fraction * .12;
    // Only the effect view's own backing subviews are touched. Its contentView,
    // including the restored faux material and the page's content, stays opaque.
    for (UIView *view in self.glass.subviews) {
        if (view == self.glass.contentView) continue;
        NSString *name = NSStringFromClass(view.class);
        if ([name containsString:@"BackdropView"]) {
            BOOL applied = NO;
            @try {
                id filters = [view.layer valueForKey:@"filters"];
                if ([filters isKindOfClass:NSArray.class]) {
                    for (id filter in filters) {
                        @try {
                            id filterName = [filter valueForKey:@"name"];
                            if ([filterName isKindOfClass:NSString.class] && [filterName isEqualToString:@"gaussianBlur"]) {
                                [filter setValue:@(blurRadius) forKey:@"inputRadius"];
                                applied = YES;
                            }
                        } @catch (__unused NSException *exception) {}
                    }
                    if (applied) [view.layer setValue:filters forKey:@"filters"];
                }
            } @catch (__unused NSException *exception) {}
            view.alpha = applied ? backdropAlpha : fallbackAlpha;
        } else if ([name containsString:@"VisualEffectSubview"]) {
            view.alpha = washAlpha;
        }
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.glass.frame = self.bounds;
    self.faux.frame = self.glass.contentView.bounds;
    CGFloat limit = MIN(CGRectGetWidth(self.bounds), CGRectGetHeight(self.bounds));
    CGFloat radius = self.radius >= limit * .45 ? limit * .5 : self.radius;
    self.glass.layer.cornerRadius = radius;
    self.glass.layer.cornerCurve = kCACornerCurveContinuous;
    if (@available(iOS 26.0, *)) {
        UICornerConfiguration *corners = self.radius >= limit * .45
            ? [UICornerConfiguration capsuleConfiguration]
            : [UICornerConfiguration configurationWithUniformRadius:[UICornerRadius fixedRadius:radius]];
        self.glass.cornerConfiguration = corners;
    } else {
        if (self.blurFraction != DKInsGlassBlurFraction()) [self updateFallbackMaterial];
        // UIKit may rebuild its backing layers after assigning the effect.
        // The original helper likewise reapplies filter strength after layout.
        [self updateFallbackFilters];
    }
}
- (void)setPressed:(BOOL)pressed { [self.faux setPressed:pressed]; }
@end

#import "DKMessageStudioGlassView.h"
#import "DKGlassFlexView.h"
#import "DKInsGlassView.h"
#import "DKUtils.h"
#import "DKDySkinTheme.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>

@interface DKMessageStudioGlassView ()
@property(nonatomic, strong) DKGlassFlexView *glass;
@property(nonatomic, strong) DKInsGlassView *fallback;
@property(nonatomic, strong) UIView *readability;
@property(nonatomic) BOOL configured, dark, clear, highlight;
@property(nonatomic) BOOL dySkin;
@property(nonatomic) CGFloat radius;
@property(nonatomic) BOOL shapeConfigured, shapeCapsule;
@property(nonatomic) CGFloat shapeRadius;
@end

@implementation DKMessageStudioGlassView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.backgroundColor = UIColor.clearColor;
        if (@available(iOS 26.0, *)) {
            _glass = [[DKGlassFlexView alloc] initWithEffect:nil];
            _glass.userInteractionEnabled = NO;
            _glass.accessibilityElementsHidden = YES;
            _glass.clipsToBounds = YES;
            [self addSubview:_glass];
            _readability = [UIView new];
            _readability.userInteractionEnabled = NO;
            _readability.accessibilityElementsHidden = YES;
            _readability.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [_glass.contentView insertSubview:_readability atIndex:0];
        } else {
            _fallback = [DKInsGlassView new];
            [self addSubview:_fallback];
        }
    }
    return self;
}
- (UIVisualEffectView *)effectView { return self.glass ?: self.fallback.effectView; }
- (UIView *)contentView { return self.glass ? self.glass.contentView : self.fallback.contentView; }
- (void)setFlexSourceView:(UIView *)source {
    _flexSourceView = source;
    self.glass.flexSourceView = source;
    self.fallback.flexSourceView = source;
}
- (void)configureDark:(BOOL)dark clearStyle:(BOOL)clear cornerRadius:(CGFloat)radius highlight:(BOOL)highlight {
    radius = isfinite(radius) ? MAX(0, radius) : 0;
    BOOL theme = DKDySkinEnabled();
    BOOL appearanceChanged = !self.configured || self.dark != dark || self.clear != clear || theme != self.dySkin;
    self.dySkin = theme;
    BOOL materialChanged = !self.configured || self.clear != clear || (clear && self.dark != dark);
    BOOL shapeChanged = !self.configured || self.radius != radius;
    BOOL fallbackChanged = appearanceChanged || shapeChanged || self.highlight != highlight;
    self.dark = dark; self.clear = clear; self.radius = radius; self.highlight = highlight;
    if (@available(iOS 26.0, *)) {
        UIUserInterfaceStyle style = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        UIUserInterfaceStyle override = clear ? UIUserInterfaceStyleUnspecified : style;
        if (self.glass.overrideUserInterfaceStyle != override) self.glass.overrideUserInterfaceStyle = override;
        if (materialChanged) {
            // Match the comment panel: Regular keeps UIKit's own tint, while
            // Clear uses the shared appearance tint and remains interactive.
            UIGlassEffect *effect = [UIGlassEffect effectWithStyle:clear ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
            effect.tintColor = clear ? DKGlassTintForStyle(style) : nil;
            effect.interactive = YES;
            self.glass.effect = effect;
        }
        if (appearanceChanged) {
            // Shade only our backing surface. Keep the effect and its content
            // fully opaque so text and selected-pill tints retain their opacity.
            self.readability.backgroundColor = theme ? DKDySkinFill(dark, clear) :
                [UIColor colorWithWhite:dark ? .065 : .985 alpha:clear ? .18 : .26];
            if (theme) DKDySkinApplyRim(self.glass, YES, dark);
            else {
                self.glass.layer.borderWidth = .5;
                self.glass.layer.borderColor = [UIColor colorWithWhite:1 alpha:clear ? .24 : .16].CGColor;
            }
        }
    } else if (fallbackChanged) {
        [self.fallback configureDark:dark clearStyle:clear cornerRadius:radius highlight:highlight];
        DKDySkinApplyRim(self.fallback.effectView, theme, dark);
    }
    self.configured = YES;
    if (appearanceChanged || shapeChanged) [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (@available(iOS 26.0, *)) {
        self.glass.frame = self.bounds;
        self.readability.frame = self.glass.contentView.bounds;
        CGFloat limit = MAX(0, MIN(CGRectGetWidth(self.bounds), CGRectGetHeight(self.bounds)));
        BOOL capsule = limit > 0 && self.radius >= limit * .45;
        CGFloat radius = capsule ? limit * .5 : self.radius;
        if (self.glass.layer.cornerRadius != radius) self.glass.layer.cornerRadius = radius;
        self.glass.layer.cornerCurve = kCACornerCurveContinuous;
        if (!self.shapeConfigured || self.shapeCapsule != capsule || (!capsule && self.shapeRadius != radius)) {
            self.glass.cornerConfiguration = capsule ? [UICornerConfiguration capsuleConfiguration]
                : [UICornerConfiguration configurationWithUniformRadius:[UICornerRadius fixedRadius:radius]];
            self.shapeConfigured = YES; self.shapeCapsule = capsule; self.shapeRadius = radius;
        }
    } else {
        self.fallback.frame = self.bounds;
    }
}
- (void)setPressed:(BOOL)pressed { [self.fallback setPressed:pressed]; }
@end

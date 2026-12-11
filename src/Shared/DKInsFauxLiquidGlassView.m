#import "DKInsFauxLiquidGlassView.h"
#import <QuartzCore/QuartzCore.h>

// Restored from the arm64 slice of DYins 1.1.1 (MD5 9d80a38b1f13e331d99667dbc3fe276e).
// Original DIInsFauxLiquidGlassView: init 0x1d1ad0, configure 0x1d1e20,
// syncLayerFrames 0x1d296c, setPressed 0x1d2b48, layoutSubviews 0x1d2c08.
// This view deliberately contains no blur: the original class also consists only of layers.
@interface DKInsFauxLiquidGlassView ()
@property(nonatomic, strong) CAGradientLayer *bodyWashLayer;
@property(nonatomic, strong) CAGradientLayer *specularLayer;
@property(nonatomic, strong) CAGradientLayer *rimGradLayer;
@property(nonatomic, strong) CAShapeLayer *rimMaskLayer;
@property(nonatomic, strong) CALayer *pressFlashLayer;
@property(nonatomic) BOOL darkMode;
@property(nonatomic) BOOL clearMode;
@property(nonatomic) BOOL highlightMode;
@property(nonatomic) CGFloat glassRadius;
- (void)syncLayerFrames;
@end

static id DKInsFauxWhite(CGFloat white, CGFloat alpha) {
    return (__bridge id)[UIColor colorWithWhite:white alpha:alpha].CGColor;
}

static id DKInsFauxRGB(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha) {
    return (__bridge id)[UIColor colorWithRed:red / 255.0 green:green / 255.0 blue:blue / 255.0 alpha:alpha].CGColor;
}

@implementation DKInsFauxLiquidGlassView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = UIColor.clearColor;
        self.clipsToBounds = YES;

        _bodyWashLayer = [CAGradientLayer layer];
        _bodyWashLayer.startPoint = CGPointMake(0.15, 0);
        _bodyWashLayer.endPoint = CGPointMake(0.85, 1);
        [self.layer addSublayer:_bodyWashLayer];

        _specularLayer = [CAGradientLayer layer];
        _specularLayer.startPoint = CGPointMake(0.08, 0);
        _specularLayer.endPoint = CGPointMake(0.92, 1);
        // NSConstantArray objects at 0x47a158 / 0x475e50.
        _specularLayer.locations = @[@0, @0.32, @0.62, @0.88, @1];
        [self.layer addSublayer:_specularLayer];

        _rimGradLayer = [CAGradientLayer layer];
        _rimGradLayer.startPoint = CGPointMake(0.05, 0);
        _rimGradLayer.endPoint = CGPointMake(0.95, 1);
        // NSConstantArray objects at 0x47a170 / 0x475e78.
        _rimGradLayer.locations = @[@0, @0.35, @0.68, @1];
        _rimMaskLayer = [CAShapeLayer layer];
        _rimMaskLayer.fillColor = UIColor.clearColor.CGColor;
        _rimMaskLayer.strokeColor = UIColor.whiteColor.CGColor;
        _rimMaskLayer.lineWidth = 1.1;
        _rimGradLayer.mask = _rimMaskLayer;
        [self.layer addSublayer:_rimGradLayer];

        _pressFlashLayer = [CALayer layer];
        _pressFlashLayer.backgroundColor = [UIColor colorWithWhite:1 alpha:0].CGColor;
        [self.layer addSublayer:_pressFlashLayer];
    }
    return self;
}

- (void)configureDark:(BOOL)dark clearStyle:(BOOL)clear cornerRadius:(CGFloat)radius highlight:(BOOL)highlight {
    _darkMode = dark;
    _clearMode = clear;
    _highlightMode = highlight;
    _glassRadius = radius;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (highlight && dark) {
        // 0x1d1ed0–0x1d2190.
        _bodyWashLayer.colors = @[
            DKInsFauxRGB(42, 48, 58, clear ? 0.05 : 0.09),
            DKInsFauxRGB(12, 15, 20, clear ? 0.02 : 0.10)
        ];
        _specularLayer.colors = @[
            DKInsFauxWhite(1, clear ? 0.22 : 0.14),
            DKInsFauxWhite(1, clear ? 0.05 : 0.03),
            DKInsFauxWhite(1, 0),
            DKInsFauxWhite(1, clear ? 0.03 : 0.02),
            DKInsFauxWhite(1, clear ? 0.12 : 0.08)
        ];
        _rimGradLayer.colors = @[
            DKInsFauxWhite(1, clear ? 0.58 : 0.40),
            DKInsFauxWhite(1, clear ? 0.12 : 0.08),
            DKInsFauxWhite(1, clear ? 0.10 : 0.07),
            DKInsFauxWhite(1, clear ? 0.42 : 0.26)
        ];
    } else if (highlight) {
        // 0x1d2320–0x1d25bc.
        _bodyWashLayer.colors = @[
            DKInsFauxWhite(1, clear ? 0.16 : 0.24),
            DKInsFauxRGB(242, 246, 252, clear ? 0.08 : 0.14)
        ];
        _specularLayer.colors = @[
            DKInsFauxWhite(1, clear ? 0.48 : 0.34),
            DKInsFauxWhite(1, clear ? 0.12 : 0.08),
            DKInsFauxWhite(1, 0),
            DKInsFauxWhite(1, 0.05),
            DKInsFauxWhite(1, clear ? 0.26 : 0.18)
        ];
        _rimGradLayer.colors = @[
            DKInsFauxWhite(1, 0.94), DKInsFauxWhite(0, 0.06),
            DKInsFauxWhite(0, 0.04), DKInsFauxWhite(1, 0.78)
        ];
    } else if (dark) {
        // 0x1d2194–0x1d231c.
        _bodyWashLayer.colors = @[
            DKInsFauxRGB(18, 20, 24, clear ? 0.04 : 0.08),
            DKInsFauxRGB(12, 14, 18, clear ? 0.02 : 0.09)
        ];
        _specularLayer.colors = nil;
        _rimGradLayer.colors = @[
            DKInsFauxWhite(1, 0.06), DKInsFauxWhite(1, 0.03),
            DKInsFauxWhite(1, 0.03), DKInsFauxWhite(1, 0.06)
        ];
    } else {
        // 0x1d25c0–0x1d2738.
        _bodyWashLayer.colors = @[
            DKInsFauxWhite(1, clear ? 0.05 : 0.14),
            DKInsFauxRGB(242, 246, 252, clear ? 0.03 : 0.09)
        ];
        _specularLayer.colors = nil;
        _rimGradLayer.colors = @[
            DKInsFauxWhite(0, 0.06), DKInsFauxWhite(0, 0.04),
            DKInsFauxWhite(0, 0.04), DKInsFauxWhite(0, 0.06)
        ];
    }
    [CATransaction commit];
    [self syncLayerFrames];
}

- (void)syncLayerFrames {
    CGRect bounds = self.bounds;
    if (CGRectGetWidth(bounds) < 2 || CGRectGetHeight(bounds) < 2) return;
    CGFloat halfSide = MIN(CGRectGetWidth(bounds), CGRectGetHeight(bounds)) * 0.5;
    CGFloat radius = _glassRadius > 0 && _glassRadius < halfSide ? _glassRadius : halfSide;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.layer.cornerRadius = radius;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    _bodyWashLayer.frame = bounds;
    _specularLayer.frame = bounds;
    _rimGradLayer.frame = bounds;
    _pressFlashLayer.frame = bounds;
    _rimMaskLayer.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(bounds, 0.55, 0.55)
                                                 cornerRadius:MAX(radius - 0.55, 0)].CGPath;
    [CATransaction commit];
}

- (void)setPressed:(BOOL)pressed {
    [CATransaction begin];
    [CATransaction setAnimationDuration:pressed ? 0.10 : 0.22];
    CGFloat alpha = pressed ? (_darkMode ? 0.14 : 0.26) : 0;
    _pressFlashLayer.backgroundColor = [UIColor colorWithWhite:1 alpha:alpha].CGColor;
    [CATransaction commit];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self syncLayerFrames];
}

@end

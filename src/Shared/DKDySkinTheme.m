#import "DKDySkinTheme.h"
#import "DKKeys.h"
#import <math.h>

BOOL DKDySkinEnabled(void) {
    // All callers are within an existing feature's own activation gate.
    id preference = [NSUserDefaults.standardUserDefaults objectForKey:DKKeyDySkinTheme];
    return !preference || [preference boolValue];
}

UIColor *DKDySkinFill(BOOL dark, BOOL clear) {
    return dark ? [UIColor colorWithRed:.095 green:.107 blue:.141 alpha:clear ? .17 : .31]
                : [UIColor colorWithRed:.99 green:.99 blue:1 alpha:clear ? .16 : .32];
}

UIColor *DKDySkinRim(BOOL dark) {
    return [UIColor colorWithWhite:1 alpha:dark ? .32 : .78];
}

void DKDySkinApplyRim(UIView *surface, BOOL enabled, BOOL dark) {
    if (!surface) return;
    CGFloat width = enabled ? (dark ? .5 : .75) : 0;
    CALayer *layer = surface.layer;
    if (layer.borderWidth != width) layer.borderWidth = width;
    if (!enabled) return;
    UIColor *rim = DKDySkinRim(dark);
    if (!layer.borderColor || !CGColorEqualToColor(layer.borderColor, rim.CGColor)) layer.borderColor = rim.CGColor;
}

UIColor *DKDySkinInk(BOOL dark) {
    return dark ? UIColor.whiteColor : [UIColor colorWithRed:.13 green:.15 blue:.2 alpha:1];
}

CGFloat DKDySkinRadius(CGSize size, BOOL capsule) {
    if (!isfinite(size.width) || !isfinite(size.height)) return 0;
    CGFloat side = MAX(0, MIN(size.width, size.height));
    return capsule ? side / 2 : MIN(side / 2, MIN(26, MAX(12, round(side * .30))));
}

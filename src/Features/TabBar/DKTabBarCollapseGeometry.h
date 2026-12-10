#ifndef DKTabBarCollapseGeometry_h
#define DKTabBarCollapseGeometry_h
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>

// 档位与 DKTabBarCollapseSide 一致。输出处于抖音底栏坐标，允许圆键向上超出短底栏。
static inline CGRect DKTabBarCollapseCircleFrame(CGRect bounds, CGFloat inset, CGFloat bottom,
                                                 CGFloat diameter, int side) {
    CGFloat width = fmax(0.0, bounds.size.width);
    CGFloat edge = fmin(fmax(12.0, inset), width / 4.0);
    CGFloat size = fmin(fmax(1.0, diameter), fmax(1.0, width - 2.0 * edge));
    CGFloat left = CGRectGetMinX(bounds) + edge;
    if (side == 2) left = CGRectGetMaxX(bounds) - edge - size;
    else if (side == 3) left = CGRectGetMidX(bounds) - size / 2.0;
    return CGRectMake(left, bottom - size, size, size);
}
#endif

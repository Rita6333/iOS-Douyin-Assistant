#ifndef DKDiscMenuGeometry_h
#define DKDiscMenuGeometry_h

#include <CoreGraphics/CGGeometry.h>
#include <math.h>
#include <stdbool.h>

typedef enum {
    DKDiscMenuPointAvatar,
    DKDiscMenuPointLike,
    DKDiscMenuPointComment,
    DKDiscMenuPointFavorite,
    DKDiscMenuPointShare
} DKDiscMenuPoint;

static const CGFloat DKDiscMenuOuterArcRadius = 148.0;
static const CGFloat DKDiscMenuOuterArcHalfThickness = 20.0;

static inline CGFloat DKDiscMenuClampCenter(CGFloat value, CGFloat minimum, CGFloat maximum) {
    // 极小分屏无法容纳整个菜单时，两侧均分超出部分。
    if (minimum > maximum) return (minimum + maximum) * 0.5;
    return fmin(maximum, fmax(minimum, value));
}

// 两个矩形须使用相同坐标系，safeViewport 为去掉安全区边缘后的可用矩形。
static inline CGPoint DKDiscMenuAnchor(CGRect viewport, CGRect safeViewport, bool reference) {
    const CGFloat right = reference ? 31.0 : 34.0;
    const CGFloat desiredX = CGRectGetMaxX(viewport) - (reference ? 31.3 : 34.0);
    const CGFloat desiredY = CGRectGetMinY(viewport) + CGRectGetHeight(viewport) * (reference ? 0.7192 : 0.62);
    // 参考菜单左侧预留 56pt 宽的评论计数框，下方预留分享计数。
    // 高级菜单的弧端在上下 66°，预留半圆端帽及额外的 2pt 外框。
    const CGFloat arcPadding = DKDiscMenuOuterArcHalfThickness + 2.0;
    const CGFloat arcHeight = ceil(DKDiscMenuOuterArcRadius * sin(66.0 * acos(-1.0) / 180.0) + arcPadding);
    const CGFloat left = reference ? 133.0 : DKDiscMenuOuterArcRadius + arcPadding;
    const CGFloat top = reference ? 118.5 : arcHeight;
    const CGFloat bottom = reference ? 126.0 : arcHeight;
    return CGPointMake(DKDiscMenuClampCenter(desiredX, CGRectGetMinX(safeViewport) + left,
                                             CGRectGetMaxX(safeViewport) - right),
                       DKDiscMenuClampCenter(desiredY, CGRectGetMinY(safeViewport) + top,
                                             CGRectGetMaxY(safeViewport) - bottom));
}

// 结果为玻璃圆面的圆心，计数文本位于圆面下方，不参与圆心计算。
static inline CGPoint DKDiscMenuTargetCenter(CGPoint anchor, DKDiscMenuPoint target, bool reference) {
    static const CGPoint referenceOffsets[] = {
        {1.8, -88.5}, {-71.9, -82.2}, {-104.9, -11.2}, {-71.9, 59.4}, {1.6, 79.8}
    };
    // 原高级菜单左右斜角为 132°/228°，半径 92pt。
    static const CGPoint advancedOffsets[] = {
        {0.0, -78.0}, {-61.56, -68.37}, {-92.0, 0.0}, {-61.56, 68.37}, {0.0, 78.0}
    };
    if ((unsigned)target > DKDiscMenuPointShare) return anchor;
    CGPoint offset = reference ? referenceOffsets[target] : advancedOffsets[target];
    return CGPointMake(anchor.x + offset.x, anchor.y + offset.y);
}

static inline CGFloat DKDiscMenuTargetDiameter(DKDiscMenuPoint target, bool reference) {
    if (target == DKDiscMenuPointAvatar) return reference ? 56.0 : 48.0;
    return reference ? 48.0 : 44.0;
}

#endif

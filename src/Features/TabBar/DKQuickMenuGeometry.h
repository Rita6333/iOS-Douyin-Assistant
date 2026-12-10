#ifndef DKQuickMenuGeometry_h
#define DKQuickMenuGeometry_h
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdbool.h>

// safeRect 已扣除系统安全区。菜单靠近闪电，窄屏或横屏时在安全区内滚动。
static inline CGRect DKQuickMenuFrame(CGRect safeRect, CGRect anchor, CGSize preferred) {
    CGFloat margin = 12.0;
    CGRect available = CGRectInset(safeRect, fmin(margin, safeRect.size.width / 4.0),
                                   fmin(margin, safeRect.size.height / 4.0));
    CGFloat width = fmin(fmax(0.0, preferred.width), fmax(0.0, available.size.width));
    CGFloat height = fmin(fmax(0.0, preferred.height), fmax(0.0, available.size.height));
    bool anchored = !CGRectIsNull(anchor) && !CGRectIsEmpty(anchor) && CGRectIntersectsRect(anchor, safeRect);
    CGFloat x = anchored ? CGRectGetMidX(anchor) - width / 2.0 : CGRectGetMidX(available) - width / 2.0;
    CGFloat y = anchored ? CGRectGetMinY(anchor) - margin - height : CGRectGetMaxY(available) - height;
    x = fmax(CGRectGetMinX(available), fmin(x, CGRectGetMaxX(available) - width));
    y = fmax(CGRectGetMinY(available), fmin(y, CGRectGetMaxY(available) - height));
    return CGRectMake(x, y, width, height);
}
#endif

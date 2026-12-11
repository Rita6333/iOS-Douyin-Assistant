#include "DKTabBarCollapseGeometry.h"
#include <assert.h>
#include <stdio.h>

static void Near(CGFloat actual, CGFloat expected) { assert(fabs(actual - expected) < 0.001); }

int main(void) {
    CGRect bounds = CGRectMake(0.0, 0.0, 393.0, 83.0);
    CGRect left = DKTabBarCollapseCircleFrame(bounds, 21.0, 62.0, 62.0, 1);
    CGRect right = DKTabBarCollapseCircleFrame(bounds, 21.0, 62.0, 62.0, 2);
    CGRect center = DKTabBarCollapseCircleFrame(bounds, 21.0, 62.0, 62.0, 3);
    Near(CGRectGetMinX(left), 21.0);
    Near(CGRectGetMaxX(right), 393.0 - 21.0);
    Near(CGRectGetMidX(center), 393.0 / 2.0);
    Near(CGRectGetMaxY(left), 62.0);
    Near(left.size.width, left.size.height);

    // 三段式整体缩放时圆键保持同高度，不按胶囊展开宽度偏移。
    CGRect scaled = DKTabBarCollapseCircleFrame(bounds, 21.0, 62.0, 62.0 * 0.65, 3);
    Near(CGRectGetMidX(scaled), 393.0 / 2.0);
    Near(CGRectGetMaxY(scaled), 62.0);
    Near(scaled.size.width, 40.3);

    // 旋转及非零坐标原点使用底栏的真实 bounds，不能混用原生内部父视图坐标。
    CGRect rotated = CGRectMake(12.0, 0.0, 734.0, 49.0);
    CGRect landscape = DKTabBarCollapseCircleFrame(rotated, 59.0, 49.0, 50.0, 2);
    Near(CGRectGetMaxX(landscape), CGRectGetMaxX(rotated) - 59.0);
    Near(CGRectGetMaxY(landscape), 49.0);

    CGRect tiny = DKTabBarCollapseCircleFrame(CGRectMake(0, 0, 120, 40), 80, 40, 160, 3);
    assert(CGRectGetMinX(tiny) >= 0 && CGRectGetMaxX(tiny) <= 120);
    Near(tiny.size.width, tiny.size.height);

    // Side keys converge on the same circle and retain their relative configured scale.
    CGAffineTransform base = CGAffineTransformMakeScale(0.65, 0.65);
    CGPoint keyCenter = CGPointMake(320.0, 42.0);
    CGAffineTransform moved = DKTabBarCollapseSideTransform(base, keyCenter, center);
    Near(keyCenter.x + moved.tx, CGRectGetMidX(center));
    Near(keyCenter.y + moved.ty, CGRectGetMidY(center));
    Near(moved.a / base.a, 0.18);
    Near(moved.d / base.d, 0.18);
    // Nonzero base translations remain additive rather than being discarded.
    base = CGAffineTransformMake(0.0, 0.8, -0.8, 0.0, 3.0, -2.0);
    moved = DKTabBarCollapseSideTransform(base, keyCenter, right);
    Near(moved.b, base.b * 0.18); Near(moved.c, base.c * 0.18);
    Near(keyCenter.x + moved.tx - base.tx, CGRectGetMidX(right));
    Near(keyCenter.y + moved.ty - base.ty, CGRectGetMidY(right));
    puts("Collapse geometry tests passed: left/right/center, tripod scale, rotation, constrained width, side-key motion.");
    return 0;
}

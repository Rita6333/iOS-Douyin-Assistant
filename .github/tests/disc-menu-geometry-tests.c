#include "DKDiscMenuGeometry.h"
#include <assert.h>
#include <stdio.h>

static void expectPoint(CGPoint actual, CGPoint expected, CGFloat tolerance) {
    assert(fabs(actual.x - expected.x) <= tolerance);
    assert(fabs(actual.y - expected.y) <= tolerance);
}

static void checkMenuFits(CGRect viewport, CGRect safe, bool reference) {
    CGPoint anchor = DKDiscMenuAnchor(viewport, safe, reference);
    assert(CGRectContainsRect(safe, CGRectMake(anchor.x - 30, anchor.y - 30, 60, 60)));
    for (int i = DKDiscMenuPointAvatar; i <= DKDiscMenuPointShare; ++i) {
        DKDiscMenuPoint target = (DKDiscMenuPoint)i;
        CGPoint center = DKDiscMenuTargetCenter(anchor, target, reference);
        CGFloat diameter = DKDiscMenuTargetDiameter(target, reference);
        CGFloat radius = diameter * 0.5;
        assert(CGRectContainsRect(safe, CGRectMake(center.x - radius, center.y - radius, diameter, diameter)));
        if (target != DKDiscMenuPointAvatar) {
            assert(CGRectContainsRect(safe, CGRectMake(center.x - 28, center.y + radius + 4, 56, 16)));
        }
    }
    if (!reference) {
        // 采样四条弧的中心线，连同圆端帽、描边及外框都应位于安全区域。
        static const CGFloat arcs[][2] = {{218, 246}, {183.5, 211.5}, {148.5, 176.5}, {114, 142}};
        CGFloat edge = DKDiscMenuOuterArcHalfThickness + 2;
        for (unsigned i = 0; i < sizeof(arcs) / sizeof(arcs[0]); ++i) {
            for (CGFloat angle = arcs[i][0]; angle <= arcs[i][1]; angle += 0.5) {
                CGFloat radians = angle * acos(-1.0) / 180.0;
                CGFloat x = anchor.x + DKDiscMenuOuterArcRadius * cos(radians);
                CGFloat y = anchor.y + DKDiscMenuOuterArcRadius * sin(radians);
                assert(CGRectContainsRect(safe, CGRectMake(x - edge, y - edge, 2 * edge, 2 * edge)));
            }
        }
    }
}

int main(void) {
    CGRect phone = CGRectMake(0, 0, 393, 852);
    CGRect safe = CGRectMake(0, 59, 393, 759);
    CGPoint anchor = DKDiscMenuAnchor(phone, safe, true);
    expectPoint(anchor, CGPointMake(361.7, 612.6), 0.25);
    const CGPoint measured[] = {{363.4, 524.1}, {289.8, 530.4}, {256.8, 601.5}, {289.8, 672.1}, {363.3, 692.4}};
    for (int i = DKDiscMenuPointAvatar; i <= DKDiscMenuPointShare; ++i) {
        expectPoint(DKDiscMenuTargetCenter(anchor, (DKDiscMenuPoint)i, true), measured[i], 0.25);
    }
    assert(DKDiscMenuTargetDiameter(DKDiscMenuPointAvatar, true) == 56);
    assert(DKDiscMenuTargetDiameter(DKDiscMenuPointShare, true) == 48);
    CGPoint advanced = DKDiscMenuAnchor(phone, safe, false);
    expectPoint(advanced, CGPointMake(359, 528.24), 0.01);
    expectPoint(DKDiscMenuTargetCenter(advanced, DKDiscMenuPointShare, false), CGPointMake(359, 606.24), 0.01);
    assert(DKDiscMenuTargetDiameter(DKDiscMenuPointAvatar, false) == 48);
    assert(DKDiscMenuTargetDiameter(DKDiscMenuPointLike, false) == 44);

    const CGRect screens[][2] = {
        {phone, safe},
        {CGRectMake(0, 0, 320, 568), CGRectMake(0, 20, 320, 548)},
        {CGRectMake(0, 0, 852, 393), CGRectMake(59, 0, 734, 372)},
        {CGRectMake(0, 0, 568, 320), CGRectMake(0, 0, 568, 320)},
        {CGRectMake(0, 0, 1024, 1366), CGRectMake(0, 24, 1024, 1322)},
        {CGRectMake(-110, 64, 393, 852), CGRectMake(-110, 123, 393, 759)}
    };
    for (unsigned i = 0; i < sizeof(screens) / sizeof(screens[0]); ++i) {
        checkMenuFits(screens[i][0], screens[i][1], true);
        checkMenuFits(screens[i][0], screens[i][1], false);
    }
    CGRect shiftedPhone = CGRectOffset(phone, -110, 64);
    CGRect shiftedSafe = CGRectOffset(safe, -110, 64);
    expectPoint(DKDiscMenuAnchor(shiftedPhone, shiftedSafe, true), CGPointMake(anchor.x - 110, anchor.y + 64), 0.01);
    expectPoint(DKDiscMenuAnchor(shiftedPhone, shiftedSafe, false), CGPointMake(advanced.x - 110, advanced.y + 64), 0.01);
    puts("Disc menu geometry tests passed");
    return 0;
}

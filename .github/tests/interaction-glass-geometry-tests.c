#include "DKInteractionGlassGeometry.h"
#include <assert.h>

static void assert_contained(DKInteractionGlassRect circle, DKInteractionGlassRect viewport, double inset) {
    assert(circle.width >= 8 && circle.width == circle.height);
    assert(circle.x >= viewport.x + inset && circle.y >= viewport.y + inset);
    assert(circle.x + circle.width <= viewport.x + viewport.width - inset);
    assert(circle.y + circle.height <= viewport.y + viewport.height - inset);
}

int main(void) {
    DKInteractionGlassRect screen = {0, 0, 393, 852};
    DKInteractionGlassRect frame = {334, 360, 60, 60};
    DKInteractionGlassRect circle = DKInteractionCircleFit(frame, screen, 3);
    // Screenshot regression: native icon stays at x=364; its rim must fit before x=390.
    assert(circle.x + circle.width * .5 == 364);
    assert(circle.y + circle.height * .5 == 390);
    assert(circle.width == 52);
    assert_contained(circle, screen, 3);

    DKInteractionGlassRect centered = {100, 100, 48, 48};
    circle = DKInteractionCircleFit(centered, screen, 3);
    assert(circle.x == 100 && circle.y == 100 && circle.width == 48);
    // Conversion to a button/row coordinate system must produce the same visible circle.
    circle = DKInteractionCircleFit((DKInteractionGlassRect){0, 0, 60, 60},
                                  (DKInteractionGlassRect){-334, -360, 393, 852}, 3);
    assert(circle.x == 4 && circle.y == 4 && circle.width == 52);
    // Runtime reserves the physical margin before converting a 50% scaled row.
    circle = DKInteractionCircleFit((DKInteractionGlassRect){0, 0, 120, 120},
                                  (DKInteractionGlassRect){-662, -714, 774, 1692}, 0);
    assert(circle.x == 8 && circle.y == 8 && circle.width == 104);
    assert(334 + (circle.x + circle.width) * .5 == 390);
    // A clipped ancestor can be tighter than the window, including at the bottom.
    DKInteractionGlassRect clip = {330, 350, 63, 72};
    circle = DKInteractionCircleFit(frame, clip, 3);
    assert(circle.width == 52);
    assert_contained(circle, clip, 3);
    circle = DKInteractionCircleFit((DKInteractionGlassRect){334, 800, 74, 74}, screen, 3);
    assert(circle.width == 24);
    assert_contained(circle, screen, 3);
    // Large native scaling still yields a circle aligned with its original center.
    circle = DKInteractionCircleFit((DKInteractionGlassRect){300, 400, 140, 140}, screen, 3);
    assert(circle.x + circle.width * .5 == 370 && circle.width == 40);
    assert_contained(circle, screen, 3);

    assert(!DKInteractionCircleFit((DKInteractionGlassRect){390, 100, 48, 48}, screen, 3).width);
    assert(!DKInteractionCircleFit((DKInteractionGlassRect){0, 0, 0, 48}, screen, 3).width);
    assert(!DKInteractionCircleFit((DKInteractionGlassRect){NAN, 0, 48, 48}, screen, 3).width);
    assert(!DKInteractionCircleFit(centered, (DKInteractionGlassRect){0, 0, 0, 0}, 3).width);
    assert(!DKInteractionCircleFit(centered, screen, -1).width);
    return 0;
}

#include "DKInteractionRailGeometry.h"
#include <assert.h>

int main(void) {
    DKInteractionRailRect buttons[] = {{8, 292, 44, 54}, {8, 100, 44, 54}, {8, 164, 44, 54}, {8, 228, 44, 54}};
    DKInteractionRailRect plate = DKInteractionRailMeasure(buttons, 4);
    assert(plate.x == 5 && plate.y == 94 && plate.width == 50 && plate.height == 258);
    plate = DKInteractionRailMeasure(buttons + 1, 2);
    assert(plate.y == 94 && plate.height == 130);
    DKInteractionRailRect scaled[] = {{27, 210, 22, 27}, {27, 242, 22, 27}};
    plate = DKInteractionRailMeasure(scaled, 2);
    assert(plate.x + plate.width * .5 == 38 && plate.height == 71);
    assert(DKInteractionRailMeasure(buttons, 1).height == 66);
    assert(!DKInteractionRailMeasure(NULL, 4).width);
    assert(!DKInteractionRailMeasure(buttons, 0).width);
    scaled[1].x += 45;
    assert(!DKInteractionRailMeasure(scaled, 2).width);
    scaled[1].x = NAN;
    assert(!DKInteractionRailMeasure(scaled, 2).width);
    return 0;
}

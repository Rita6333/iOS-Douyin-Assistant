#include "DKProfileStudioStackGeometry.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    DKPSStackRect a = {16, 120, 100, 100}, n = {136, 120, 238, 100};
    DKPSStackGeometry g = DKPSStackMake(a, n, 16, 358, false, 0);
    assert(g.valid && g.avatar.x == 16 && g.avatar.width == 358);
    assert(g.name.y == 232 && g.addedHeight == 112);
    DKPSStackRect after = DKPSStackMove(g, (DKPSStackRect){0, 220, 390, 80}, 0, false);
    assert(after.y == 332 && after.height == 80);
    DKPSStackRect above = DKPSStackMove(g, (DKPSStackRect){0, 0, 390, 80}, 0, false);
    assert(above.y == 0 && above.height == 80);
    DKPSStackRect backdrop = DKPSStackMove(g, (DKPSStackRect){0, 100, 390, 300}, 0, true);
    assert(backdrop.y == 100 && backdrop.height == 412);
    DKPSStackRect query = DKPSStackQuery(g, (DKPSStackRect){0, 300, 390, 200});
    assert(query.y == 188 && query.height == 312);
    g = DKPSStackMake(a, a, 0, 390, true, 250);
    assert(g.valid && g.avatar.height == 250 && g.addedHeight == 150);
    g = DKPSStackMake(a, a, 0, 390, true, 50);
    assert(g.valid && g.avatar.height == 100 && g.addedHeight == 0);
    g = DKPSStackMake(a, (DKPSStackRect){16, 250, 358, 98}, 16, 358, false, 0);
    assert(g.valid && g.addedHeight == 0); // Existing vertical spacing is not collapsed downstream.
    assert(!DKPSStackMake(a, n, 0, NAN, false, 0).valid);
    assert(!DKPSStackMake(a, n, 0, 390, true, INFINITY).valid);
    assert(!DKPSStackMake(a, n, 0, 390, true, 9999).valid);
    puts("Profile stack geometry passed: side-by-side rows, same-cell height, downstream content, decoration and query expansion");
    return 0;
}

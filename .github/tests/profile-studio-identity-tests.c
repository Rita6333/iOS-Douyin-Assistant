#include "DKProfileStudioIdentityGeometry.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    assert(!DKPSIdentityMeasure(393, NAN, true, true).valid);
    assert(!DKPSIdentityMeasure(0, 215, true, false).valid);
    assert(!DKPSIdentityMeasure(393, 170, true, true).valid);
    DKPSIdentityMetrics compact = DKPSIdentityMeasure(393, 187, true, false);
    assert(compact.valid && compact.side >= 72 && compact.statsHeight >= 46);
    DKPSIdentityMetrics full = DKPSIdentityMeasure(393, 256, true, true);
    assert(full.valid && full.side >= 88 && full.bioHeight == 36);
    for (int width = 320; width <= 480; width += 8) {
        for (int h = 176; h <= 360; h++) {
            for (int flags = 0; flags < 4; flags++) {
                DKPSIdentityMetrics m = DKPSIdentityMeasure(width, h, flags & 1, flags & 2);
                assert(m.valid && m.avatarY >= 0 && m.side >= 54);
                assert(m.avatarY + m.side <= m.nameY && m.nameY + 28 <= m.accountY);
                assert(m.accountY + ((flags & 1) ? 18 : 0) <= m.bioY);
                assert(m.bioY + m.bioHeight <= m.statsY && m.statsY + m.statsHeight <= h);
                assert((width - 2 * m.inset) / 4 >= 64);
            }
        }
    }
    puts("Profile identity geometry passed for compact and expanded headers");
}

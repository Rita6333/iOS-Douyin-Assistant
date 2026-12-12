#ifndef DKProfileStudioIdentityGeometry_h
#define DKProfileStudioIdentityGeometry_h
#include <stdbool.h>
#include <math.h>

// Point coordinates local to the native identity band. No change to the
// waterfall layout's content size is necessary, even in the compact version.
typedef struct {
    double side, avatarY, nameY, accountY, bioY, bioHeight, statsY, statsHeight, inset;
    bool valid;
} DKPSIdentityMetrics;

static inline DKPSIdentityMetrics DKPSIdentityMeasure(double width, double height, bool account, bool bio) {
    DKPSIdentityMetrics m = {0};
    if (!isfinite(width) || !isfinite(height) || width < 260 || height < 140 || height > 700) return m;
    const double details = (account ? 18 : 0) + (bio ? 18 : 0);
    const double room = floor(height) - (28 + details + 12);
    if (room < 100) return m;
    m.inset = fmax(10, fmin(20, round(width * .039)));
    m.statsHeight = fmin(60, fmax(46, floor(room * .37)));
    m.bioHeight = bio ? (room >= 168 ? 36 : 18) : 0;
    m.side = fmin(floor(fmin(width * .235, 104)), room - m.statsHeight - fmax(0, m.bioHeight - 18));
    if (m.side < 54) return m;
    double spare = height - (m.side + 28 + (account ? 18 : 0) + m.bioHeight + m.statsHeight);
    double gap = fmin(12, floor(spare / 3));
    m.avatarY = floor((spare - 2 * gap) / 2);
    m.nameY = m.avatarY + m.side + gap;
    m.accountY = m.nameY + 28;
    m.bioY = m.accountY + (account ? 18 : 0);
    m.statsY = m.bioY + m.bioHeight + gap;
    m.valid = m.avatarY >= 0 && m.statsY + m.statsHeight <= height;
    return m;
}
#endif

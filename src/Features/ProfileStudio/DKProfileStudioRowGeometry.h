#ifndef DKProfileStudioRowGeometry_h
#define DKProfileStudioRowGeometry_h
#include <stdbool.h>
#include <stddef.h>
#include <math.h>

typedef struct { double x, y, width, height; } DKPSRowRect;

// A row is a connected horizontal band. Nickname + edit stay together; the
// account ID and each biography line get their own shared translation.
static inline bool DKPSCenterRows(const DKPSRowRect *rects, size_t count, double left, double width, double *shifts) {
    if (!rects || !shifts || count == 0 || count > 48 || !isfinite(left) || !isfinite(width) || width < 120) return false;
    bool placed[48] = {false};
    for (size_t i = 0; i < count; i++) {
        DKPSRowRect r = rects[i];
        if (!isfinite(r.x) || !isfinite(r.y) || !isfinite(r.width) || !isfinite(r.height) || r.width <= 0 || r.height <= 0) return false;
    }
    for (size_t start = 0; start < count; start++) {
        if (placed[start]) continue;
        bool row[48] = {false}; row[start] = true;
        double top = rects[start].y, bottom = top + rects[start].height;
        double minX = rects[start].x, maxX = minX + rects[start].width;
        bool changed = true;
        while (changed) {
            changed = false;
            for (size_t i = 0; i < count; i++) if (!placed[i] && !row[i]) {
                DKPSRowRect r = rects[i];
                double overlap = fmin(bottom, r.y + r.height) - fmax(top, r.y);
                if (overlap < fmin(6, fmin(bottom - top, r.height) * .35)) continue;
                row[i] = true; changed = true;
                top = fmin(top, r.y); bottom = fmax(bottom, r.y + r.height);
                minX = fmin(minX, r.x); maxX = fmax(maxX, r.x + r.width);
            }
        }
        if (maxX - minX > width + 1) return false;
        double shift = left + width * .5 - (minX + maxX) * .5;
        for (size_t i = 0; i < count; i++) if (row[i]) { placed[i] = true; shifts[i] = shift; }
    }
    return true;
}
#endif

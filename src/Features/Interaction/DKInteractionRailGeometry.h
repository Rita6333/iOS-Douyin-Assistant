#pragma once
#include <stddef.h>
#include <math.h>

typedef struct { double x, y, width, height; } DKInteractionRailRect;

// Measure the visible controls after native scaling and stack offsets. Reject
// a horizontal toolbar or transient zero-sized layout instead of covering it.
static inline DKInteractionRailRect DKInteractionRailMeasure(const DKInteractionRailRect *items, size_t count) {
    const DKInteractionRailRect empty = {0, 0, 0, 0};
    if (!items || count == 0 || count > 8) return empty;
    double top = INFINITY, bottom = -INFINITY, left = INFINITY, right = -INFINITY, maxWidth = 0;
    for (size_t i = 0; i < count; ++i) {
        DKInteractionRailRect item = items[i];
        if (!isfinite(item.x) || !isfinite(item.y) || !isfinite(item.width) || !isfinite(item.height) ||
            item.width < 8 || item.width > 144 || item.height < 8 || item.height > 240) return empty;
        top = fmin(top, item.y);
        bottom = fmax(bottom, item.y + item.height);
        left = fmin(left, item.x);
        right = fmax(right, item.x + item.width);
        maxWidth = fmax(maxWidth, item.width);
    }
    double span = right - left;
    if (span > maxWidth * 1.36 || (count > 1 && bottom - top < span)) return empty;
    double width = fmax(26, fmin(100, span + 6));
    double height = fmax(width, bottom - top + 12);
    if (!isfinite(height) || height > 960) return empty;
    return (DKInteractionRailRect){round((left + right - width) * .5), round((top + bottom - height) * .5), ceil(width), ceil(height)};
}

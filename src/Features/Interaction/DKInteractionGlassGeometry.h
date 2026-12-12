#pragma once
#include <math.h>

typedef struct { double x, y, width, height; } DKInteractionGlassRect;

// Keep the glass centered on its icon. Reduce its diameter at a clipping edge
// instead of moving the glass away from the native control or cutting its rim.
static inline DKInteractionGlassRect DKInteractionCircleFit(DKInteractionGlassRect frame,
                                                           DKInteractionGlassRect viewport,
                                                           double inset) {
    const DKInteractionGlassRect empty = {0, 0, 0, 0};
    if (!isfinite(frame.x) || !isfinite(frame.y) || !isfinite(frame.width) || !isfinite(frame.height) ||
        !isfinite(viewport.x) || !isfinite(viewport.y) || !isfinite(viewport.width) || !isfinite(viewport.height) ||
        !isfinite(inset) || inset < 0 || frame.width <= 0 || frame.height <= 0 ||
        viewport.width <= inset * 2 || viewport.height <= inset * 2) return empty;
    double cx = frame.x + frame.width * .5, cy = frame.y + frame.height * .5;
    double left = viewport.x + inset, right = viewport.x + viewport.width - inset;
    double top = viewport.y + inset, bottom = viewport.y + viewport.height - inset;
    double radius = fmin(frame.width, frame.height) * .5;
    radius = fmin(radius, fmin(fmin(cx - left, right - cx), fmin(cy - top, bottom - cy)));
    if (!isfinite(cx) || !isfinite(cy) || !isfinite(radius) || radius < 4) return empty;
    return (DKInteractionGlassRect){cx - radius, cy - radius, radius * 2, radius * 2};
}

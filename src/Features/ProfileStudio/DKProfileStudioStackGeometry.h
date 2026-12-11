#ifndef DKProfileStudioStackGeometry_h
#define DKProfileStudioStackGeometry_h
#include <stdbool.h>
#include <math.h>

typedef struct { double x, y, width, height; } DKPSStackRect;
typedef struct {
    DKPSStackRect avatar, name;
    double top, nativeBottom, bottom, addedHeight;
    bool sameCell, valid;
} DKPSStackGeometry;

static inline bool DKPSStackRectValid(DKPSStackRect r) {
    return isfinite(r.x) && isfinite(r.y) && isfinite(r.width) && isfinite(r.height) && r.width > 0 && r.height > 0;
}
static inline DKPSStackGeometry DKPSStackMake(DKPSStackRect avatar, DKPSStackRect name,
                                              double x, double width, bool sameCell, double requiredHeight) {
    DKPSStackGeometry g = {0};
    if (!DKPSStackRectValid(avatar) || !DKPSStackRectValid(name) || !isfinite(x) || !isfinite(width) || width < 120 ||
        !isfinite(requiredHeight) || requiredHeight < 0) return g;
    g.sameCell = sameCell;
    g.top = fmin(avatar.y, name.y);
    g.nativeBottom = fmax(avatar.y + avatar.height, name.y + name.height);
    if (sameCell) {
        g.avatar = (DKPSStackRect){x, avatar.y, width, fmax(avatar.height, requiredHeight)};
        g.name = g.avatar;
    } else {
        g.avatar = (DKPSStackRect){x, g.top, width, avatar.height};
        g.name = (DKPSStackRect){x, g.top + avatar.height + 12, width, name.height};
    }
    g.bottom = fmax(g.avatar.y + g.avatar.height, g.name.y + g.name.height);
    // Never pull later native content upward or produce an unbounded header.
    g.addedHeight = fmax(0, g.bottom - g.nativeBottom);
    g.valid = isfinite(g.bottom) && isfinite(g.addedHeight) && g.addedHeight <= 2000;
    return g;
}
static inline DKPSStackRect DKPSStackMove(DKPSStackGeometry g, DKPSStackRect native, unsigned identity, bool decoration) {
    if (!g.valid) return native;
    if (identity == 1) return g.avatar;
    if (identity == 2) return g.name;
    if (native.y >= g.nativeBottom - .5) native.y += g.addedHeight;
    else if (decoration && native.y <= g.top + .5 && native.y + native.height >= g.nativeBottom - .5)
        native.height += g.addedHeight;
    return native;
}
static inline DKPSStackRect DKPSStackQuery(DKPSStackGeometry g, DKPSStackRect rect) {
    if (g.valid && isfinite(rect.y) && isfinite(rect.height)) { rect.y -= g.addedHeight; rect.height += g.addedHeight; }
    return rect;
}
#endif

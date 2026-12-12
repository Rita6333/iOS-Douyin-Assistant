#ifndef DKMessageStudioRowPolicy_h
#define DKMessageStudioRowPolicy_h
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
// Official inbox entries need material even when the host has no cell-to-chat binding.
static inline bool DKMessageStudioDecorateRow(bool verified, bool chatListCell, int64_t type, bool interactionSession) {
    return verified || chatListCell || type == 1003 || interactionSession;
}
// Restrict transparency to broad backing surfaces, never avatar rings, counters or action buttons.
static inline bool DKMessageStudioBackingSize(double width, double height, double referenceWidth) {
    return referenceWidth > 0 && width >= referenceWidth * .72 && height >= 12;
}
// Filtering never remaps native row indexes. Unknown metadata or unverified bindings remain visible.
static inline bool DKMessageStudioRowHidden(unsigned filter, unsigned available, unsigned matches,
    bool nativeSource, size_t sections, size_t nativeRows, size_t modelRows, size_t row,
    bool sameSnapshot, bool exactCellModel) {
    return filter > 0 && filter < 4 && (available & (1u << filter)) && nativeSource && sections == 1 &&
        nativeRows == modelRows && row < modelRows && sameSnapshot && exactCellModel && !(matches & (1u << filter));
}
static inline unsigned DKMessageStudioAvailableFilters(bool modelsAligned, bool unreadKnown, bool pinnedKnown, bool groupsKnown) {
    return 1u | (modelsAligned && unreadKnown ? 2u : 0u) | (modelsAligned && pinnedKnown ? 4u : 0u) | (modelsAligned && groupsKnown ? 8u : 0u);
}
#endif

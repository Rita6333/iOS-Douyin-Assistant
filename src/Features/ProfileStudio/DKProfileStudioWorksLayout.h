#ifndef DKProfileStudioWorksLayout_h
#define DKProfileStudioWorksLayout_h
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
// Only plain, vertical native flow layouts whose visible cells are all known
// work cells participate. Custom/waterfall layouts keep their native geometry.
// pageTree is the same-page snapshot from this refresh, including work cells.
BOOL DKProfileStudioWorksApply(UIView *root, UIView *header, BOOL enabled, NSArray<UIView *> *pageTree);
void DKProfileStudioWorksRestore(UIView *root);
#ifdef __cplusplus
}
#endif
#endif

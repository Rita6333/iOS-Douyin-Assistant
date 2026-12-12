#ifndef DKProfileStudioStackLayout_h
#define DKProfileStudioStackLayout_h
#import <UIKit/UIKit.h>
#ifdef __cplusplus
extern "C" {
#endif
// Keeps the native layout instance and delegate. Returns YES only after its
// public attributes expose the reserved rows and the visible container fits.
// Embedded lists can reserve height through verified full-width parent cells.
// Only the native page header may share its space with a cover or toolbar.
// Restore releases owned frame changes.
BOOL DKProfileStudioStackApply(UICollectionView *collection, UICollectionViewCell *avatar,
                                UICollectionViewCell *name, CGFloat sameCellRequiredHeight);
void DKProfileStudioStackRestore(UICollectionView *collection);
NSString *DKProfileStudioStackStatus(UICollectionView *collection);
// Displayed frame including the stacked rows' offset, before accessory overrides.
CGRect DKProfileStudioStackBaseFrame(UICollectionView *collection, UICollectionViewCell *cell);
CGFloat DKProfileStudioStackAddedHeight(UICollectionView *collection);
// Overrides at most three verified accessory cells inside the active header.
// Values contain CGRects in collection content coordinates; empty clears them.
// The original native attributes, main stack geometry and content size stay intact.
BOOL DKProfileStudioStackSetAccessoryFrames(UICollectionView *collection, NSDictionary<NSIndexPath *, NSValue *> *frames);
// Query a native height without observing this adapter's added content size.
CGFloat DKProfileStudioStackNativeHeight(UICollectionView *collection, CGFloat (^query)(void));
#ifdef __cplusplus
}
#endif
#endif

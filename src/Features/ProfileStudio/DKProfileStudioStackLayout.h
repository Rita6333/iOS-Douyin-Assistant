#ifndef DKProfileStudioStackLayout_h
#define DKProfileStudioStackLayout_h
#import <UIKit/UIKit.h>
#ifdef __cplusplus
extern "C" {
#endif
// Keeps the native layout instance and delegate. Returns YES only after its
// public attributes expose the reserved rows and the visible container fits.
// A clipped inner collection can reserve height through up to three verified
// full-width parent cells whose content is a single body. Other siblings and
// unrecognized nesting remain unchanged. Restore releases owned frame changes.
BOOL DKProfileStudioStackApply(UICollectionView *collection, UICollectionViewCell *avatar,
                                UICollectionViewCell *name, CGFloat sameCellRequiredHeight);
void DKProfileStudioStackRestore(UICollectionView *collection);
NSString *DKProfileStudioStackStatus(UICollectionView *collection);
CGRect DKProfileStudioStackNativeFrame(UICollectionView *collection, UICollectionViewCell *cell);
CGFloat DKProfileStudioStackAddedHeight(UICollectionView *collection);
#ifdef __cplusplus
}
#endif
#endif

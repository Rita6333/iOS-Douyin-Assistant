#ifndef DKProfileStudioHeaderHeight_h
#define DKProfileStudioHeaderHeight_h
#import <UIKit/UIKit.h>
#ifdef __cplusplus
extern "C" {
#endif
// Fallback for a verified native header section whose outer page still uses
// its cached unstacked height. NO means a native layout pass is still pending
// or the exact section/cell binding could not be established.
BOOL DKProfileStudioHeaderHeightReserve(UIView *header, UICollectionView *inner, CGFloat addedHeight);
void DKProfileStudioHeaderHeightRestore(UIView *header);
#ifdef __cplusplus
}
#endif
#endif

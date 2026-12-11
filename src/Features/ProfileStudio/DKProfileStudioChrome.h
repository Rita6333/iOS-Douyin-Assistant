#ifndef DKProfileStudioChrome_h
#define DKProfileStudioChrome_h
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
// The caller verifies that root belongs to the current account's own profile.
// Returns native navigation items and the existing private-works row without changing them.
NSArray<UIView *> *DKProfileStudioChromeTargets(UIView *root);
#ifdef __cplusplus
}
#endif
#endif

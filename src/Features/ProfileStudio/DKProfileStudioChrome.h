#ifndef DKProfileStudioChrome_h
#define DKProfileStudioChrome_h
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
// The caller verifies that root belongs to the current account's own profile.
// Returns native navigation items and the existing private-works row without changing them.
NSArray<UIView *> *DKProfileStudioChromeTargets(UIView *root, NSArray<UIView *> *tree, NSArray<UIView *> *tabs);
// Only known native profile tab bars and their verified native items. The
// caller may clear the container's backing without changing its native layout.
NSArray<UIView *> *DKProfileStudioTabContainers(UIView *root, NSArray<UIView *> *tree);
NSArray<UIView *> *DKProfileStudioTabTargets(UIView *root, NSArray<UIView *> *tabs);
#ifdef __cplusplus
}
#endif
#endif

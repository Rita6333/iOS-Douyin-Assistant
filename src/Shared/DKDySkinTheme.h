#pragma once
#import <UIKit/UIKit.h>
#ifdef __cplusplus
extern "C" {
#endif
// Opt in at the feature surface. The existing tab bar keeps its own material.
BOOL DKDySkinEnabled(void);
UIColor *DKDySkinFill(BOOL dark, BOOL clear);
UIColor *DKDySkinRim(BOOL dark);
void DKDySkinApplyRim(UIView *surface, BOOL enabled, BOOL dark);
UIColor *DKDySkinInk(BOOL dark);
CGFloat DKDySkinRadius(CGSize size, BOOL capsule);
#ifdef __cplusplus
}
#endif

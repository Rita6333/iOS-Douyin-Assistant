#ifndef DKProfileStudioScope_h
#define DKProfileStudioScope_h
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
// Revalidate live native account context; a cached MyProfile class is not proof.
BOOL DKProfileStudioIsOwnHeader(UIView *header);
// Reject embedded profile pages, including pages pushed from one's own profile.
BOOL DKProfileStudioSamePage(UIView *scope, UIView *view);
#ifdef __cplusplus
}
#endif
#endif

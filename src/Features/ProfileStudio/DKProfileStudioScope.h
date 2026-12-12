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
// Only for a direct child of a parent already admitted to this traversal.
BOOL DKProfileStudioCanDescend(UIView *scope, UIView *child);
// Reuse the validated header only inside the synchronous styling pass.
void DKProfileStudioWithVerifiedHeader(UIView *header, void (^apply)(void));
#ifdef __cplusplus
}
#endif
#endif

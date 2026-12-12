#ifndef DKProfileStudioLayout_h
#define DKProfileStudioLayout_h
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

// Main-thread only. Returns YES after the native flow layout has produced two
// separate full-width identity rows and the original views have been centered.
BOOL DKProfileStudioLayoutApply(UIView *header, BOOL enabled);
void DKProfileStudioLayoutRestore(UIView *header);
NSString *DKProfileStudioLayoutStatus(UIView *header);
#ifdef __cplusplus
}
#endif

#endif

#ifndef DKProfileStudioPillBar_h
#define DKProfileStudioPillBar_h
#import <UIKit/UIKit.h>

// One per verified own-profile session. Native items keep their labels,
// accessibility actions, hit regions and scroll positions.
@interface DKProfileStudioPillBar : NSObject
- (BOOL)applyRoot:(UIView *)root
       containers:(NSArray<UIView *> *)containers
            items:(NSArray<UIView *> *)items
            pearl:(BOOL)pearl
       clearStyle:(BOOL)clear;
- (BOOL)hasSelectionInContainer:(UIView *)container;
- (void)restore;
@end
#endif

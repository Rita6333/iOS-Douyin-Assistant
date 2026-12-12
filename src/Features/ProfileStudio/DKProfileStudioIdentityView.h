#import <UIKit/UIKit.h>

@class DKProfileStudioSnapshot;
@interface DKProfileStudioIdentityView : UIView
- (BOOL)applySnapshot:(DKProfileStudioSnapshot *)snapshot header:(UIView *)header
                pearl:(BOOL)pearl glassStats:(BOOL)glassStats clearStyle:(BOOL)clear;
- (void)restore;
+ (void)releaseReusedCell:(UIView *)cell;
@end

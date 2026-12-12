#import <UIKit/UIKit.h>

// A native row and a standalone interaction shortcut share one non-interactive surface.
@interface DKMessageStudioInteraction : NSObject
@property(nonatomic, readonly) BOOL enabled;
@property(nonatomic, weak, readonly) UITableViewCell *row;
+ (BOOL)hasInteractionTitleInCell:(UITableViewCell *)cell;
- (void)attachRow:(UITableViewCell *)cell dark:(BOOL)dark clearStyle:(BOOL)clear;
- (void)layoutRow:(UITableViewCell *)cell;
- (void)releaseRow:(UITableViewCell *)cell;
- (UIView *)refreshEntryInHost:(UIView *)host table:(UITableView *)table nativeHeader:(UIView *)header
                        dark:(BOOL)dark clearStyle:(BOOL)clear;
- (void)detach;
@end

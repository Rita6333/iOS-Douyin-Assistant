#ifndef DKProfileStudioSnapshot_h
#define DKProfileStudioSnapshot_h
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
// A single native header binding. Keep the actual controls for hit forwarding
// and image updates. Capturing never moves, hides or reparents a native view.
@interface DKProfileStudioSnapshot : NSObject
+ (nullable instancetype)captureHeader:(UIView *)header;
@property(nonatomic, readonly, strong) UIImageView *avatar;
@property(nonatomic, readonly, strong, nullable) UIView *badge;
@property(nonatomic, readonly, strong) UILabel *name;
@property(nonatomic, readonly, strong, nullable) UILabel *account;
@property(nonatomic, readonly, strong, nullable) UILabel *bio;
@property(nonatomic, readonly, strong, nullable) UIControl *edit;
@property(nonatomic, readonly, strong, nullable) UIView *editTarget;
// The three arrays share one visual order, from left to right.
@property(nonatomic, readonly, copy) NSArray<UIView *> *statGroups;
@property(nonatomic, readonly, copy) NSArray<UILabel *> *statTitles;
@property(nonatomic, readonly, copy) NSArray<UILabel *> *statValues;
@property(nonatomic, readonly, copy) NSArray<UIView *> *sources;
@end
NS_ASSUME_NONNULL_END
#endif

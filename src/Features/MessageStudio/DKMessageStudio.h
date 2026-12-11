#ifndef DKMessageStudio_h
#define DKMessageStudio_h
#import <UIKit/UIKit.h>

@interface DKMessageStudioHeaderView : UIView
@property(nonatomic, copy) void (^filterChanged)(NSInteger filter);
@property(nonatomic, copy) void (^openSettings)(void);
@property(nonatomic, copy) NSArray<NSDictionary *> *friends;
- (void)applyConfig:(NSDictionary *)config;
- (CGFloat)preferredHeightForWidth:(CGFloat)width;
- (void)setFilter:(NSInteger)filter;
- (void)setCounts:(NSArray<NSNumber *> *)counts compatible:(BOOL)compatible;
- (void)setCounts:(NSArray<NSNumber *> *)counts availableFilters:(NSUInteger)available;
- (void)updateNow;
@end

#ifdef __cplusplus
extern "C" {
#endif
FOUNDATION_EXPORT NSNotificationName const DKMessageStudioChangedNotification;
NSDictionary *DKMessageStudioConfig(void);
BOOL DKMessageStudioSaveConfig(NSDictionary *config);
void DKMessageStudioRefresh(void);
void DKMessageStudioReset(void);
NSString *DKMessageStudioStatus(void);
UIViewController *DKMessageStudioSettingsController(void);
void DKMessageStudioInstall(void);
UIView *DKMessageStudioMakeBackgroundView(void);
#ifdef __cplusplus
}
#endif
#endif

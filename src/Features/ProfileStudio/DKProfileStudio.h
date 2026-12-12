#ifndef DKProfileStudio_h
#define DKProfileStudio_h
#import <UIKit/UIKit.h>
#ifdef __cplusplus
extern "C" {
#endif
FOUNDATION_EXPORT NSNotificationName const DKProfileStudioChangedNotification;
NSDictionary *DKProfileStudioConfig(void);
BOOL DKProfileStudioSaveConfig(NSDictionary *config);
void DKProfileStudioRefresh(void);
void DKProfileStudioQueueHeader(UIView *header);
void DKProfileStudioReset(void);
void DKProfileStudioInstall(void);
NSString *DKProfileStudioStatus(void);
UIViewController *DKProfileStudioSettingsController(void);
#ifdef __cplusplus
}
#endif
#endif

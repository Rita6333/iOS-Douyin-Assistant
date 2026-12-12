#pragma once
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
// Loads the bundled component and prepares its original configuration.
void DKDySkinInstall(void);
void DKDySkinRefresh(void);
NSString *DKDySkinStatus(void);
typedef NS_ENUM(NSInteger, DKDySkinSettingsPage) {
    DKDySkinSettingsPageMessages,
    DKDySkinSettingsPageChat,
};
UIViewController *DKDySkinSettingsControllerForSection(DKDySkinSettingsPage section);
#ifdef __cplusplus
}
#endif

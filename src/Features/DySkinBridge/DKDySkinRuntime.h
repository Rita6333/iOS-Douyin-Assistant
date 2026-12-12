#pragma once
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
// Loads the bundled, unmodified page implementation. Its constructors install
// the native adapters. These functions do not synthesize a replacement page.
void DKDySkinInstall(void);
void DKDySkinRefresh(void);
void DKDySkinReset(void);
NSString *DKDySkinStatus(void);
// Effective original-chat ownership. These never load the runtime from a view hook.
BOOL DKDySkinChatGlassEnabled(void);
BOOL DKDySkinChatMessageStyleEnabled(void);
typedef NS_ENUM(NSInteger, DKDySkinSettingsPage) {
    DKDySkinSettingsPageMessages,
    DKDySkinSettingsPageProfile,
    DKDySkinSettingsPageChat,
};
UIViewController *DKDySkinSettingsController(void);
UIViewController *DKDySkinSettingsControllerForPage(BOOL profile);
UIViewController *DKDySkinSettingsControllerForSection(DKDySkinSettingsPage section);
#ifdef __cplusplus
}
#endif

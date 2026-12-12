#ifndef DKLicense_h
#define DKLicense_h
#include <stdbool.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
@class UIViewController;
#endif
#ifdef __cplusplus
extern "C" {
#endif
bool DKLicenseFeaturesEnabledAtLaunch(void);
#ifdef __OBJC__
BOOL DKLicenseIsAuthorized(void);
NSString *DKLicenseDeviceCode(void);
NSString *DKLicenseCurrentCard(void);
NSString *DKLicenseStatusText(void);
NSDictionary *DKLicenseDiagnostics(void);
NSDictionary *DKLicenseCurrentPayload(void);
void DKLicenseActivate(NSString *card, void (^completion)(BOOL success, NSString *message));
void DKLicenseRefresh(void (^completion)(BOOL success, NSString *message));
void DKLicenseStart(void);
void DKLicenseOpen(UIViewController *presenter);
void DKLicensePresentActivationPrompt(UIViewController *presenter);
extern NSNotificationName const DKLicenseChangedNotification;
#endif
#ifdef __cplusplus
}
#endif
#endif

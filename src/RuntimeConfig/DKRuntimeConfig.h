#ifndef DKRuntimeConfig_h
#define DKRuntimeConfig_h
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
extern NSNotificationName const DKRuntimeConfigChangedNotification;
void DKRuntimeConfigStart(void);
BOOL DKRuntimeConfigEnabled(void);
void DKRuntimeConfigSetEnabled(BOOL enabled);
BOOL DKRuntimeConfigRulesEnabled(void);
void DKRuntimeConfigSetRulesEnabled(BOOL enabled);
void DKRuntimeConfigRefresh(void (^completion)(BOOL success, NSString *message));
void DKRuntimeConfigRestoreBuiltin(void);
NSDictionary *DKRuntimeConfigStatus(void);
NSString *DKRuntimeConfigText(NSString *key, NSString *fallback);
double DKRuntimeConfigNumber(NSString *key, double fallback);
NSArray<NSString *> *DKRuntimeConfigKeywords(void);
#ifdef __cplusplus
}
#endif
#endif

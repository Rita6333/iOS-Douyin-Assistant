#import "DY778Core.h"

FOUNDATION_EXPORT NSNotificationName const DY778AutoSparkChangedNotification;
FOUNDATION_EXPORT void DY778InstallAutoSpark(void);
FOUNDATION_EXPORT void DY778ResetAutoSpark(void);
FOUNDATION_EXPORT BOOL DY778AutoSparkEnabled(void);
FOUNDATION_EXPORT NSDictionary *DY778AutoSparkConfig(NSString *account);
FOUNDATION_EXPORT BOOL DY778AutoSparkSaveConfig(NSString *account, NSDictionary *config);
FOUNDATION_EXPORT NSDictionary *DY778AutoSparkRecipients(NSDictionary *config);
FOUNDATION_EXPORT NSString *DY778AutoSparkText(NSDictionary *config, NSDictionary *recipient);
FOUNDATION_EXPORT NSInteger DY778AutoSparkTime(NSDictionary *config, NSDictionary *recipient);
FOUNDATION_EXPORT NSString *DY778AutoSparkTimeText(NSInteger minute);
FOUNDATION_EXPORT NSString *DY778AutoSparkStatus(NSString *account, NSString *uid);
FOUNDATION_EXPORT NSString *DY778AutoSparkRuntimeStatus(void);
FOUNDATION_EXPORT UIViewController *DY778AutoSparkSettingsController(void);
FOUNDATION_EXPORT BOOL DY778AutoSparkSendTextToConversation(NSString *account, NSString *conversationID, NSString *text);

#import <UIKit/UIKit.h>

typedef void (^DY778AIMessageCompletion)(NSString * _Nullable text, NSError * _Nullable error);

FOUNDATION_EXPORT NSDictionary *DY778AIMessageConfig(NSString *account);
FOUNDATION_EXPORT BOOL DY778AIMessageSaveConfig(NSString *account, NSDictionary *config);
FOUNDATION_EXPORT void DY778AIMessageReset(void);
FOUNDATION_EXPORT NSString * _Nullable DY778AIMessageAPIKey(NSString *account);
FOUNDATION_EXPORT BOOL DY778AIMessageSaveAPIKey(NSString *account, NSString *key, NSError **error);
FOUNDATION_EXPORT void DY778AIMessageHandleIncoming(id message);
FOUNDATION_EXPORT UIViewController *DY778AIMessageSettingsController(void);

FOUNDATION_EXPORT void DY778AIMessageGenerateReply(NSString *account, NSString *incomingText,
                                                   NSString *style, NSString *endpoint, NSString *model,
                                                   NSString *apiKey, DY778AIMessageCompletion completion);

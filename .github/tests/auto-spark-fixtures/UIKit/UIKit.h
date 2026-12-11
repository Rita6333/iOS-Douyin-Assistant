// Foundation-only host fixtures for running the scheduling engine on macOS CI.
#import <Foundation/Foundation.h>
@class UIViewController, UIColor, UIImage, UIWindow, UIFont;
typedef NSInteger UIUserInterfaceStyle;
typedef NS_ENUM(NSInteger, UIApplicationState) {
    UIApplicationStateActive, UIApplicationStateInactive, UIApplicationStateBackground
};
typedef NSUInteger UIBackgroundTaskIdentifier;
static const UIBackgroundTaskIdentifier UIBackgroundTaskInvalid = NSUIntegerMax;
@interface UIApplication : NSObject
@property(nonatomic) UIApplicationState applicationState;
@property(nonatomic) NSTimeInterval backgroundTimeRemaining;
@property(nonatomic) BOOL denyBackgroundTask;
@property(nonatomic) BOOL expireSynchronously;
@property(nonatomic) NSUInteger backgroundStarts;
@property(nonatomic, strong) NSMutableArray *backgroundEnds;
@property(nonatomic, copy) dispatch_block_t expiration;
+ (instancetype)sharedApplication;
- (UIBackgroundTaskIdentifier)beginBackgroundTaskWithName:(NSString *)name expirationHandler:(dispatch_block_t)handler;
- (void)endBackgroundTask:(UIBackgroundTaskIdentifier)identifier;
@end
static NSString *const UIApplicationDidBecomeActiveNotification = @"FixtureBecameActive";
static NSString *const UIApplicationWillResignActiveNotification = @"FixtureResignActive";
static NSString *const UIApplicationDidEnterBackgroundNotification = @"FixtureEnteredBackground";
static NSString *const UIApplicationWillEnterForegroundNotification = @"FixtureEnteringForeground";
static NSString *const UIApplicationSignificantTimeChangeNotification = @"FixtureTimeChanged";

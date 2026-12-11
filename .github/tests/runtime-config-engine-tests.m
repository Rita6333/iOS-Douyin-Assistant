#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <assert.h>
static NSString *fixtureRoot, *temporaryRoot;
static NSString *FixtureRead(NSString *name) { return [NSString stringWithContentsOfFile:[fixtureRoot stringByAppendingPathComponent:name] encoding:NSUTF8StringEncoding error:nil]; }
static BOOL authorized = YES;
static NSUInteger requests;
static NSURL *lastURL;
static NSDictionary *lastInput;
static void (^reply)(NSData *, NSInteger, NSError *);
NSNotificationName const DKLicenseChangedNotification = @"FixtureLicenseChanged";
BOOL DKLicenseIsAuthorized(void) { return authorized; }
void DKLicensePostJSON(NSURL *url, NSDictionary *input, NSString *token, void (^completion)(NSData *, NSInteger, NSError *)) {
    assert(token == nil); requests++; lastURL = url; lastInput = input; reply = [completion copy];
}
@implementation UIApplication
+ (instancetype)sharedApplication { static UIApplication *app; if (!app) app = [self new]; return app; }
@end
static NSArray *FixtureDirectories(NSSearchPathDirectory directory, NSSearchPathDomainMask domain, BOOL tilde) {
    (void)directory; (void)domain; (void)tilde; return @[temporaryRoot];
}
// Include the production engine with only its compile-time environment replaced.
#define DKLicenseConfig_h
#define DK_LICENSE_SERVER_URL @"https://config.example.test:8443"
#define DK_LICENSE_PUBLIC_KEY FixtureRead(@"public-key.txt")
#define DK_VERSION @"0.8.18"
#define NSSearchPathForDirectoriesInDomains FixtureDirectories
#import "../../src/RuntimeConfig/DKRuntimeConfig.m"
#undef NSSearchPathForDirectoriesInDomains

static void Drain(void) { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]]; }
static void Respond(NSString *name, NSInteger status) {
    void (^completion)(NSData *, NSInteger, NSError *) = reply; reply = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"manifest":name ? FixtureRead([name stringByAppendingString:@".txt"]) : NSNull.null} options:0 error:nil];
    completion(data, status, nil); Drain();
}
static void Ready(void) { DKConfigLastRequest = DKConfigLastFailure = DKConfigLastSuccess = 0; }
int main(int argc, const char **argv) {
    @autoreleasepool {
        assert(argc == 2); fixtureRoot = @(argv[1]); temporaryRoot = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        [NSFileManager.defaultManager createDirectoryAtPath:temporaryRoot withIntermediateDirectories:YES attributes:nil error:nil];
        // Set up a dedicated test preference suite before production initialization.
        NSString *suite = [@"com.dy778.config.test." stringByAppendingString:NSUUID.UUID.UUIDString];
        DKConfigPreferences = [[NSUserDefaults alloc] initWithSuiteName:suite];
        DKConfigRecord = [NSMutableDictionary dictionary]; DKConfigLoaded = YES;
        DKConfigClockAnchor = DKConfigWall(); DKConfigUptimeAnchor = DKConfigUptime();
        UIApplication.sharedApplication.applicationState = UIApplicationStateActive;
        DKRuntimeConfigStart(); assert(requests == 0);
        assert([DKRuntimeConfigText(@"quick_menu.title", @"builtin") isEqual:@"builtin"]);
        assert(DKRuntimeConfigNumber(@"quick_menu.dimmer", 0.52) == 0.52);
        assert(DKRuntimeConfigKeywords().count == 0);

        DKRuntimeConfigSetEnabled(YES); assert(requests == 1);
        assert([lastURL.absoluteString isEqual:@"https://config.example.test:8443/api/v1/runtime-config"]);
        assert([lastInput isEqual:@{@"version":@"0.8.18"}]);
        DKRuntimeConfigSetEnabled(NO); Respond(@"valid", 200);
        assert(!DKConfigPayload && !DKConfigRecord[@"revision"]); // Disabled request cannot activate or poison floor.
        Ready(); DKRuntimeConfigSetEnabled(YES); Respond(@"valid", 200);
        assert([DKRuntimeConfigText(@"quick_menu.title", @"builtin") isEqual:@"在线工具"]);
        assert(DKRuntimeConfigNumber(@"quick_menu.dimmer", .52) == .6);
        assert(DKRuntimeConfigKeywords().count == 0);
        DKRuntimeConfigSetRulesEnabled(YES); assert(DKRuntimeConfigKeywords().count == 1);
        assert([DKConfigRecord[@"revision"] intValue] == 7 && [NSData dataWithContentsOfFile:DKConfigCachePath()]);

        // Simulate a fresh process: cache must be revalidated with the real RSA key.
        [DKConfigPreferences synchronize]; DKConfigLoaded = NO; DKConfigPayload = nil; DKConfigPreferences = nil;
        // The production suite is replaced below only for this fresh-load read.
        NSUserDefaults *testPreferences = [[NSUserDefaults alloc] initWithSuiteName:suite];
        DKConfigLoadLocked(); DKConfigPreferences = testPreferences;
        assert([DKConfigPayload[@"revision"] intValue] == 7);
        assert([DKRuntimeConfigText(@"quick_menu.title", @"builtin") isEqual:@"在线工具"]);

        NSUInteger count = requests; DKConfigFetch(NO, nil); assert(requests == count); // 6h automatic and 30s manual gates.
        DKRuntimeConfigRefresh(nil); assert(requests == count);
        Ready(); DKRuntimeConfigRefresh(nil); Respond(@"incompatible", 200);
        assert([DKConfigRecord[@"revision"] intValue] == 7 && [DKRuntimeConfigText(@"quick_menu.title", @"builtin") isEqual:@"在线工具"]);
        DKConfigLastRequest = 0; DKConfigFetch(NO, nil); assert(requests == count + 1); // Failure backoff.

        Ready(); DKRuntimeConfigRefresh(nil);
        NSString *cache = DKConfigCachePath(), *directory = cache.stringByDeletingLastPathComponent;
        NSString *backup = [directory stringByAppendingString:@".held"];
        assert([NSFileManager.defaultManager moveItemAtPath:directory toPath:backup error:nil]);
        assert([@"block-directory" writeToFile:directory atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        Respond(@"higher", 200); assert([DKConfigRecord[@"revision"] intValue] == 7);
        assert([DKRuntimeConfigText(@"quick_menu.title", @"builtin") isEqual:@"在线工具"]);
        [NSFileManager.defaultManager removeItemAtPath:directory error:nil];
        assert([NSFileManager.defaultManager moveItemAtPath:backup toPath:directory error:nil]);

        Ready(); DKRuntimeConfigRefresh(nil); DKRuntimeConfigRestoreBuiltin(); Respond(@"higher", 200);
        assert(!DKRuntimeConfigEnabled() && [DKConfigRecord[@"revision"] intValue] == 7 && !DKConfigRecord[@"manifest"]);
        assert([DKRuntimeConfigText(@"quick_menu.title", @"builtin") isEqual:@"builtin"]);
        assert(DKConfigLastSuccess == 0 && !DKConfigRecord[@"checkedAt"]);
        // Restore must remove the six-hour success gate, including after a fresh process.
        DKConfigLoaded = NO; DKConfigPayload = nil; DKConfigLoadLocked(); DKConfigPreferences = testPreferences;
        count = requests; DKConfigLastRequest = 0; // Only the independent 30-second anti-spam gate elapses.
        DKRuntimeConfigSetEnabled(YES); assert(requests == count + 1); Respond(@"same_revision_changed", 200);
        assert(!DKConfigPayload && [DKConfigRecord[@"revision"] intValue] == 7);
        Ready(); DKRuntimeConfigRefresh(nil); Respond(@"higher", 200); assert([DKConfigRecord[@"revision"] intValue] == 8);

        Ready(); DKRuntimeConfigRefresh(nil); authorized = NO;
        [NSNotificationCenter.defaultCenter postNotificationName:DKLicenseChangedNotification object:nil];
        authorized = YES; Respond(@"empty", 200);
        assert([DKConfigRecord[@"revision"] intValue] == 8); // A request crossing revocation cannot activate later.

        authorized = NO; assert([DKRuntimeConfigText(@"quick_menu.title", @"builtin") isEqual:@"builtin"]); authorized = YES;
        NSMutableDictionary *expired = [DKConfigPayload mutableCopy]; expired[@"expires_at"] = @(DKConfigWall() - 1); DKConfigPayload = expired;
        assert([DKRuntimeConfigText(@"quick_menu.title", @"builtin") isEqual:@"builtin"]);
        DKConfigPayload = DKRuntimeConfigVerifyManifest(FixtureRead(@"higher.txt"), FixtureRead(@"public-key.txt"), @"0.8.18", DKConfigWall(), @8, DKConfigRecord[@"identity"], nil);
        DKConfigRecord[@"lastSeen"] = @(DKConfigWall() + 121); assert(DKRuntimeConfigNumber(@"quick_menu.dimmer", .52) == .52);
        DKConfigRecord[@"lastSeen"] = @(floor(DKConfigWall()));
        Ready(); DKRuntimeConfigRefresh(nil); Respond(nil, 200); assert(DKConfigRecord[@"checkedAt"] && DKConfigRecord[@"manifest"]);
        assert(DKConfigRecordValid(DKConfigRecord));
        [DKConfigPreferences synchronize];
        DKConfigLoaded = NO; DKConfigPayload = nil; DKConfigPreferences = nil; DKConfigLoadLocked(); DKConfigPreferences = testPreferences;
        count = requests; DKConfigFetch(NO, nil); assert(requests == count); // Persisted null-result check throttles startup.
        assert(!DKConfigRecordValid(@{@"revision":@YES,@"identity":@"bad",@"lastSeen":@1}));

        // A maintenance write failure must notify open consumers during this tick, not a minute later.
        __block NSUInteger changes = 0;
        id observer = [NSNotificationCenter.defaultCenter addObserverForName:DKRuntimeConfigChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { changes++; }];
        Drain(); changes = 0; DKConfigLastUsable = YES;
        assert([NSFileManager.defaultManager moveItemAtPath:directory toPath:backup error:nil]);
        assert([@"block-directory" writeToFile:directory atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        [DKConfigTimer fire]; Drain();
        assert(!DKConfigStorageValid && changes > 0 && [DKRuntimeConfigText(@"quick_menu.title", @"builtin") isEqual:@"builtin"]);
        [NSNotificationCenter.defaultCenter removeObserver:observer];
        [NSFileManager.defaultManager removeItemAtPath:directory error:nil];
        assert([NSFileManager.defaultManager moveItemAtPath:backup toPath:directory error:nil]);
        DKConfigStorageValid = YES;

        // Every cache load rechecks the signed envelope instead of trusting its local schema.
        NSMutableDictionary *invalidCache = [DKConfigRecord mutableCopy];
        invalidCache[@"manifest"] = [invalidCache[@"manifest"] stringByAppendingString:@"a"];
        assert(DKConfigSave(invalidCache)); DKConfigLoaded = NO; DKConfigPayload = nil; DKConfigLoadLocked(); DKConfigPreferences = testPreferences;
        assert(!DKConfigPayload && [DKConfigRecord[@"revision"] intValue] == 8);
        assert([DKRuntimeConfigText(@"quick_menu.title", @"builtin") isEqual:@"builtin"]);
        DKRuntimeConfigRestoreBuiltin(); [DKConfigPreferences removePersistentDomainForName:suite];
        [NSFileManager.defaultManager removeItemAtPath:temporaryRoot error:nil];
        puts("Runtime config engine: opt-in transport, stale callbacks, throttling, atomic-write failure, rollback and fallback passed");
    }
    return 0;
}

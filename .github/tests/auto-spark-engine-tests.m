#import "DY778AutoSpark.h"
#import <assert.h>
#import <stdio.h>

static NSUserDefaults *preferences;
static NSString *account = @"123";
static BOOL authorized = YES;
NSNotificationName const DY778PreferencesChangedNotification = @"FixturePreferencesChanged";
NSUserDefaults *DY778Preferences(void) { return preferences; }
NSString *DY778CurrentAccountID(void) { return account; }
BOOL DKLicenseIsAuthorized(void) { return authorized; }
void DY778Set(NSString *key, id value) {
    if (value) [preferences setObject:value forKey:key]; else [preferences removeObjectForKey:key];
    [NSNotificationCenter.defaultCenter postNotificationName:DY778PreferencesChangedNotification object:nil userInfo:@{@"key":key}];
}
id DY778Read(id object, NSString *key) {
    if ([object isKindOfClass:NSDictionary.class]) return object[key];
    if (![object respondsToSelector:NSSelectorFromString(key)]) return nil;
    @try { return [object valueForKey:key]; } @catch (NSException *error) { return nil; }
}
NSString *DY778Identifier(id value) {
    return [value isKindOfClass:NSString.class] ? value : [value isKindOfClass:NSNumber.class] ? [value stringValue] : nil;
}
void DY778RecordHook(NSString *key, BOOL installed) { (void)key; (void)installed; }
@implementation UIApplication
+ (instancetype)sharedApplication {
    static UIApplication *app; if (!app) app = [self new]; return app;
}
- (UIBackgroundTaskIdentifier)beginBackgroundTaskWithName:(NSString *)name expirationHandler:(dispatch_block_t)handler {
    self.backgroundStarts++; self.expiration = handler;
    if (self.expireSynchronously) handler();
    return self.denyBackgroundTask ? UIBackgroundTaskInvalid : self.backgroundStarts;
}
- (void)endBackgroundTask:(UIBackgroundTaskIdentifier)identifier {
    if (!self.backgroundEnds) self.backgroundEnds = [NSMutableArray array];
    assert(![self.backgroundEnds containsObject:@(identifier)]);
    [self.backgroundEnds addObject:@(identifier)];
}
@end

@interface SparkFixtureRoot : NSObject
@property(nonatomic, copy) NSDictionary *config;
@end
@implementation SparkFixtureRoot @end
@interface TIMXOConversation : NSObject
@property(nonatomic, strong) id r;
@property(nonatomic, copy) NSString *identifier;
@property(nonatomic) BOOL isCurrentUserAParticipant;
@end
@implementation TIMXOConversation @end
@interface TIMXOConversationManager : NSObject
@property(nonatomic, strong) id r;
@property(nonatomic, strong) NSMutableDictionary *conversations;
- (instancetype)initWithRootObject:(id)root;
- (id)conversationIDFor1to1ChatWithOtherUserID:(long long)uid inbox:(int)inbox;
- (id)fetchConversationsWithIdentifiers:(id)identifiers;
@end
@implementation TIMXOConversationManager
- (instancetype)initWithRootObject:(id)root {
    if ((self = [super init])) { self.r = root; self.conversations = [NSMutableDictionary dictionary]; } return self;
}
- (id)conversationIDFor1to1ChatWithOtherUserID:(long long)uid inbox:(int)inbox {
    return [NSString stringWithFormat:@"0:1:%@:%lld", [self.r config][@"uid"], uid];
}
- (id)fetchConversationsWithIdentifiers:(id)identifiers {
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *cid in identifiers) if (self.conversations[cid]) [result addObject:self.conversations[cid]];
    return result;
}
@end
@interface IESIMSendMessageModel : NSObject
@property(nonatomic, copy) NSString *conversationId;
@property(nonatomic, copy) NSString *preferMessageId;
@property(nonatomic, copy) NSDictionary *messageContentDict;
@property(nonatomic) long long messageType;
- (instancetype)initWithConversationId:(id)cid;
@end
@implementation IESIMSendMessageModel
- (instancetype)initWithConversationId:(id)cid { if ((self = [super init])) self.conversationId = cid; return self; }
@end
@interface SparkFixtureMessage : NSObject
@property(nonatomic, copy) NSString *identifier;
@property(nonatomic, copy) NSDictionary *content;
@property(nonatomic) long long messageType;
@property(nonatomic) long long sender;
@end
@implementation SparkFixtureMessage @end
@interface IESIMMessageSender : NSObject
@property(nonatomic, strong) id sdkRoot;
@property(nonatomic, strong) NSMutableArray *sent;
@property(nonatomic, strong) SparkFixtureMessage *lastMessage;
@property(nonatomic) BOOL changesIdentifier;
@property(nonatomic) BOOL throwsAfterSubmitting;
- (id)sendMessage:(IESIMSendMessageModel *)model;
- (void)message:(id)message inConversation:(id)conversation didReceiveResponse:(id)response error:(id)error;
@end
@implementation IESIMMessageSender
- (instancetype)init { if ((self = [super init])) self.sent = [NSMutableArray array]; return self; }
- (id)sendMessage:(IESIMSendMessageModel *)model {
    [self.sent addObject:@{@"conversation":model.conversationId, @"body":model.messageContentDict}];
    self.lastMessage = [SparkFixtureMessage new]; self.lastMessage.identifier = self.changesIdentifier ? NSUUID.UUID.UUIDString : model.preferMessageId;
    self.lastMessage.sender = [[self.sdkRoot config][@"uid"] longLongValue];
    self.lastMessage.messageType = model.messageType; self.lastMessage.content = model.messageContentDict;
    if (self.throwsAfterSubmitting) @throw [NSException exceptionWithName:@"FixtureSendException" reason:nil userInfo:nil];
    return self.lastMessage;
}
- (void)message:(id)message inConversation:(id)conversation didReceiveResponse:(id)response error:(id)error {}
@end

// Include the real engine to exercise its actual persisted reservation and host callbacks.
#import "../../src/Features/DY778/DY778AutoSpark.m"

static void drain(void) { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]]; }
static TIMXOConversation *addConversation(TIMXOConversationManager *manager, NSString *uid) {
    TIMXOConversation *conversation = [TIMXOConversation new]; conversation.r = manager.r;
    conversation.identifier = [manager conversationIDFor1to1ChatWithOtherUserID:uid.longLongValue inbox:0];
    conversation.isCurrentUserAParticipant = YES; manager.conversations[conversation.identifier] = conversation; return conversation;
}
static NSMutableDictionary *settings(void) {
    return [@{@"enabled":@YES, @"minute":@0, @"text":@"default 🔥", @"recipients":@{
        @"456":@{@"uid":@"456", @"name":@"A"}, @"789":@{@"uid":@"789", @"name":@"B", @"text":@"custom\n🔥", @"minute":@0}}} mutableCopy];
}
static void enterBackground(void) {
    UIApplication.sharedApplication.applicationState = UIApplicationStateInactive;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    UIApplication.sharedApplication.applicationState = UIApplicationStateBackground;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
}
static void becomeActive(void) {
    UIApplication.sharedApplication.applicationState = UIApplicationStateInactive;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillEnterForegroundNotification object:nil];
    UIApplication.sharedApplication.applicationState = UIApplicationStateActive;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
}
int main(void) {
    @autoreleasepool {
        NSString *suite = [@"com.dy778.autospark.test." stringByAppendingString:NSUUID.UUID.UUIDString];
        preferences = [[NSUserDefaults alloc] initWithSuiteName:suite];
        DY778AutoSparkInstallHooks();
        SparkFixtureRoot *root = [SparkFixtureRoot new]; root.config = @{@"uid":account};
        TIMXOConversationManager *manager = [[TIMXOConversationManager alloc] initWithRootObject:root];
        TIMXOConversation *a = addConversation(manager, @"456"); addConversation(manager, @"789");
        IESIMMessageSender *sender = [IESIMMessageSender new]; sender.sdkRoot = root; drain();
        NSMutableDictionary *config = settings(); assert(DY778AutoSparkSaveConfig(account, config));

        // No guessed message type: wait until a real native text envelope has been observed.
        DY778AutoSparkTick(); assert(sender.sent.count == 0);
        IESIMSendMessageModel *native = [[IESIMSendMessageModel alloc] initWithConversationId:a.identifier];
        native.messageType = 9; native.messageContentDict = @{@"text":@"share card", @"aweme_id":@"123"};
        DY778AutoSparkLearn(sender, native); drain();
        assert(!DY778AutoSparkDictionary([preferences objectForKey:DY778AutoSparkFormatKey()])[account]);
        native.messageType = 7; native.messageContentDict = @{@"text":@"fixture"};
        DY778AutoSparkLearn(sender, native); drain();
        assert([DY778AutoSparkDictionary([preferences objectForKey:DY778AutoSparkFormatKey()])[account] intValue] == 7);

        UIApplication.sharedApplication.applicationState = UIApplicationStateBackground;
        DY778AutoSparkTick(); assert(sender.sent.count == 0);
        UIApplication.sharedApplication.applicationState = UIApplicationStateActive;
        authorized = NO; DY778AutoSparkTick(); assert(sender.sent.count == 0); authorized = YES;
        account = @"999"; DY778AutoSparkTick(); assert(sender.sent.count == 0); account = @"123";

        // First due recipient is reserved durably before submitting; repeated ticks cannot resend it.
        DY778AutoSparkTick(); assert(sender.sent.count == 1);
        assert([sender.sent[0][@"body"][@"text"] isEqual:@"default 🔥"]);
        NSDictionary *pending = DY778AutoSparkLedger(account, @"456"); assert([pending[@"state"] isEqual:@"pending"]);
        DY778AutoSparkTick(); assert(sender.sent.count == 1);
        [sender message:sender.lastMessage inConversation:a didReceiveResponse:@{} error:nil]; drain();
        assert([DY778AutoSparkLedger(account, @"456")[@"state"] isEqual:@"sent"]);

        // A second friend uses their override, including multiline content and a changed native ID.
        DY778AutoSparkLastSubmission = 0; sender.changesIdentifier = YES; DY778AutoSparkTick();
        assert(sender.sent.count == 2 && [sender.sent[1][@"body"][@"text"] isEqual:@"custom\n🔥"]);
        assert([DY778AutoSparkLedger(account, @"789")[@"messageID"] isEqual:sender.lastMessage.identifier]);
        [sender message:sender.lastMessage inConversation:@"0:1:123:456" didReceiveResponse:nil error:nil]; drain();
        assert([DY778AutoSparkLedger(account, @"789")[@"state"] isEqual:@"pending"]);
        [sender message:sender.lastMessage inConversation:@"0:1:123:789" didReceiveResponse:nil error:[NSError errorWithDomain:@"fixture" code:1 userInfo:nil]]; drain();
        assert([DY778AutoSparkLedger(account, @"789")[@"state"] isEqual:@"failed"]);

        // Reset/re-add/edit does not erase a day's reservation, including after preferences reload.
        DY778ResetAutoSpark(); config = settings(); config[@"text"] = @"changed";
        DY778AutoSparkSaveConfig(account, config); preferences = [[NSUserDefaults alloc] initWithSuiteName:suite];
        DY778AutoSparkLastSubmission = 0; DY778AutoSparkTick(); assert(sender.sent.count == 2);

        // Fresh recipients: pause, root mismatch, empty content and invalid times must never submit.
        addConversation(manager, @"222"); config[@"recipients"] = @{@"222":@{@"uid":@"222", @"paused":@YES}};
        DY778AutoSparkSaveConfig(account, config); DY778AutoSparkTick(); assert(sender.sent.count == 2);
        config[@"recipients"] = @{@"222":@{@"uid":@"222"}}; config[@"text"] = @" \n ";
        DY778AutoSparkSaveConfig(account, config); DY778AutoSparkTick(); assert(sender.sent.count == 2);
        config[@"text"] = @"message"; config[@"minute"] = @1440;
        DY778AutoSparkSaveConfig(account, config); DY778AutoSparkTick(); assert(sender.sent.count == 2);
        config[@"minute"] = @0; DY778AutoSparkSaveConfig(account, config);
        root.config = @{@"uid":@"999"}; DY778AutoSparkTick(); assert(sender.sent.count == 2); root.config = @{@"uid":account};

        // An exception after host acceptance stays pending and occupies the day.
        sender.throwsAfterSubmitting = YES; [DY778AutoSparkReadinessTimes removeAllObjects]; DY778AutoSparkTick(); assert(sender.sent.count == 3);
        DY778AutoSparkLastSubmission = 0; DY778AutoSparkTick(); assert(sender.sent.count == 3);
        assert([DY778AutoSparkLedger(account, @"222")[@"state"] isEqual:@"pending"]);
        preferences = [[NSUserDefaults alloc] initWithSuiteName:suite];
        DY778AutoSparkLastSubmission = 0; [DY778AutoSparkReadinessTimes removeAllObjects]; DY778AutoSparkTick(); assert(sender.sent.count == 3);
        assert(!DY778AutoSparkSaveConfig(@"999", settings()));

        // Exercise actual lifecycle observers with a finite UIKit lease and fresh recipient.
        UIApplication *app = UIApplication.sharedApplication; app.backgroundTimeRemaining = 30;
        app.applicationState = UIApplicationStateInactive;
        sender.throwsAfterSubmitting = NO; sender.changesIdentifier = NO;
        config = settings(); config[@"recipients"] = @{@"333":@{@"uid":@"333"}}; addConversation(manager, @"333");
        DY778AutoSparkSaveConfig(account, config); DY778InstallAutoSpark();
        DY778AutoSparkTick(); assert(sender.sent.count == 3); // Inactive never submits.
        enterBackground(); assert(app.backgroundStarts == 0 && sender.sent.count == 3); // Default is off.

        app.applicationState = UIApplicationStateInactive;
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        config[@"background"] = @YES; DY778AutoSparkSaveConfig(account, config);
        DY778AutoSparkLastSubmission = 0; enterBackground();
        assert(app.backgroundStarts == 1 && sender.sent.count == 4 && DY778AutoSparkTimer);
        dispatch_block_t oldExpiration = app.expiration;
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
        assert(app.backgroundStarts == 1 && sender.sent.count == 4);
        [sender message:sender.lastMessage inConversation:@"0:1:123:333" didReceiveResponse:nil error:nil]; drain();
        assert(app.backgroundEnds.count == 1 && !DY778AutoSparkTimer && !DY778AutoSparkBackgroundAccount);
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
        assert(app.backgroundStarts == 1); // No reacquisition after completion.

        // A new background interval may run; a stale expiration cannot terminate its lease.
        becomeActive(); app.applicationState = UIApplicationStateInactive;
        config[@"recipients"] = @{@"444":@{@"uid":@"444"}}; addConversation(manager, @"444");
        DY778AutoSparkSaveConfig(account, config); DY778AutoSparkLastSubmission = 0; enterBackground();
        assert(app.backgroundStarts == 2 && sender.sent.count == 5);
        oldExpiration(); assert(DY778AutoSparkBackgroundAccount && app.backgroundEnds.count == 1);
        app.expiration(); assert(!DY778AutoSparkTimer && app.backgroundEnds.count == 2);
        DY778AutoSparkLastSubmission = 0; DY778AutoSparkTick(); assert(sender.sent.count == 5);
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
        assert(app.backgroundStarts == 2); // Expiry cannot be renewed in the same background interval.

        // Denial, synchronous expiration, and a short system budget never permit a submission.
        for (NSUInteger mode = 0; mode < 3; mode++) {
            config[@"enabled"] = @NO; DY778AutoSparkSaveConfig(account, config); becomeActive();
            app.applicationState = UIApplicationStateInactive;
            NSString *uid = [NSString stringWithFormat:@"%lu", (unsigned long)(555 + mode)];
            config[@"recipients"] = @{uid:@{@"uid":uid}}; addConversation(manager, uid);
            config[@"enabled"] = @YES; DY778AutoSparkSaveConfig(account, config);
            app.denyBackgroundTask = mode == 0; app.expireSynchronously = mode == 1;
            app.backgroundTimeRemaining = mode == 2 ? 4 : 30;
            DY778AutoSparkLastSubmission = 0; enterBackground();
            assert(sender.sent.count == 5 && !DY778AutoSparkTimer && !DY778AutoSparkBackgroundAccount);
        }
        app.denyBackgroundTask = NO; app.expireSynchronously = NO; app.backgroundTimeRemaining = 30;

        // Revoking consent or switching accounts terminates an active background lease.
        config[@"enabled"] = @NO; DY778AutoSparkSaveConfig(account, config); becomeActive();
        app.applicationState = UIApplicationStateInactive; config[@"enabled"] = @YES;
        DY778AutoSparkSaveConfig(account, config); DY778AutoSparkLastSubmission = 0; enterBackground();
        assert(sender.sent.count == 6 && DY778AutoSparkBackgroundAccount);
        config[@"background"] = @NO; DY778AutoSparkSaveConfig(account, config);
        assert(!DY778AutoSparkTimer && !DY778AutoSparkBackgroundAccount);
        config[@"enabled"] = @NO; DY778AutoSparkSaveConfig(account, config); becomeActive();
        app.applicationState = UIApplicationStateInactive;
        config[@"enabled"] = @YES; config[@"background"] = @YES;
        config[@"recipients"] = @{@"666":@{@"uid":@"666"}}; addConversation(manager, @"666");
        DY778AutoSparkSaveConfig(account, config); DY778AutoSparkLastSubmission = 0; enterBackground();
        assert(sender.sent.count == 7 && DY778AutoSparkBackgroundAccount);
        account = @"999"; DY778AutoSparkTick();
        assert(!DY778AutoSparkTimer && !DY778AutoSparkBackgroundAccount && sender.sent.count == 7);
        account = @"123";
        // Foreground catch-up does not submit a second copy of a background reservation.
        DY778AutoSparkLastSubmission = 0; becomeActive(); assert(sender.sent.count == 7);

        // Only the due set captured during deactivation may submit in the background interval.
        app.applicationState = UIApplicationStateInactive;
        config[@"recipients"] = @{@"777":@{@"uid":@"777"}}; addConversation(manager, @"777"); addConversation(manager, @"888");
        DY778AutoSparkSaveConfig(account, config); DY778AutoSparkLastSubmission = 0; enterBackground();
        assert(sender.sent.count == 8 && DY778AutoSparkBackgroundAccount);
        config[@"recipients"] = @{@"777":@{@"uid":@"777"}, @"888":@{@"uid":@"888"}};
        DY778AutoSparkLastSubmission = 0; DY778AutoSparkSaveConfig(account, config); DY778AutoSparkTick();
        assert(sender.sent.count == 8 && DY778AutoSparkBackgroundAccount);
        DY778AutoSparkBackgroundDeadline = NSProcessInfo.processInfo.systemUptime - 1;
        DY778AutoSparkTick(); assert(!DY778AutoSparkTimer && !DY778AutoSparkBackgroundAccount);
        DY778AutoSparkLastSubmission = 0; becomeActive(); assert(sender.sent.count == 9);
        assert([sender.sent.lastObject[@"conversation"] isEqual:@"0:1:123:888"]);
        [sender message:sender.lastMessage inConversation:@"0:1:123:888" didReceiveResponse:nil error:nil]; drain();

        // An invalid schedule does not consume background time or arrange a future wake-up.
        app.applicationState = UIApplicationStateInactive;
        config[@"recipients"] = @{@"999":@{@"uid":@"999", @"minute":@1440}};
        DY778AutoSparkSaveConfig(account, config);
        NSUInteger starts = app.backgroundStarts; enterBackground();
        assert(app.backgroundStarts == starts && sender.sent.count == 9 && !DY778AutoSparkBackgroundAccount);
        DY778ResetAutoSpark();
        [preferences removePersistentDomainForName:suite];
        puts("Auto spark engine tests passed");
    }
    return 0;
}

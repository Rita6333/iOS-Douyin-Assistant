#import "DY778AutoSpark.h"
#import "DY778AutoSparkPolicy.h"
#import "DY778AutoSparkTemplate.h"
#import "DY778SparkPolicy.h"
#import "DKLicense.h"
#import <string.h>

NSNotificationName const DY778AutoSparkChangedNotification = @"DY778AutoSparkChanged";
static NSString *const DY778AutoSparkAccountsKey = @"spark.auto.accounts";
// Delivery records deliberately survive disabling, removing a friend and resetting settings.
static NSString *const DY778AutoSparkLedgerKey = @"spark.auto.delivery";
static NSTimer *DY778AutoSparkTimer;
static NSHashTable *DY778AutoSparkSenders, *DY778AutoSparkManagers;
static NSMapTable *DY778AutoSparkTemplateConversations;
static NSMutableDictionary *DY778AutoSparkReadiness;
static NSMutableDictionary *DY778AutoSparkReadinessTimes;
static NSMutableDictionary *DY778AutoSparkInFlight;
static NSTimeInterval DY778AutoSparkLastSubmission;
// One finite UIKit lease per background transition. Never renew it to keep the app alive.
static UIBackgroundTaskIdentifier DY778AutoSparkBackgroundTask;
static NSString *DY778AutoSparkBackgroundAccount;
static NSSet *DY778AutoSparkBackgroundRecipients;
static NSInteger DY778AutoSparkBackgroundDay;
static NSTimeInterval DY778AutoSparkBackgroundDeadline;
static NSUInteger DY778AutoSparkBackgroundGeneration;
static BOOL DY778AutoSparkBackgroundAttempted;
static NSString *DY778AutoSparkBackgroundStatus, *DY778AutoSparkBackgroundStatusAccount;
static void DY778AutoSparkSchedule(void);
static void DY778AutoSparkStopBackground(NSString *status);
static NSString *DY778AutoSparkFormatKey(void);

@protocol DY778AutoSparkModelInitializable <NSObject>
- (instancetype)initWithConversationId:(NSString *)identifier;
@end

static NSDictionary *DY778AutoSparkDictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}
NSDictionary *DY778AutoSparkConfig(NSString *account) {
    if (!account.length) return @{};
    NSMutableDictionary *config = [@{@"enabled":@NO, @"background":@NO, @"templates":@NO, @"text":@"续火花 🔥", @"minute":@540} mutableCopy];
    [config addEntriesFromDictionary:DY778AutoSparkDictionary(DY778AutoSparkDictionary(
        [DY778Preferences() objectForKey:DY778AutoSparkAccountsKey])[account])];
    return config;
}
NSDictionary *DY778AutoSparkRecipients(NSDictionary *config) {
    NSDictionary *saved = DY778AutoSparkDictionary(config[@"recipients"]);
    NSMutableDictionary *recipients = [NSMutableDictionary dictionary];
    for (id uid in saved) {
        if (![uid isKindOfClass:NSString.class] || !DY778AutoSparkUserID([uid UTF8String], NULL) ||
            ![saved[uid] isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *recipient = [saved[uid] mutableCopy]; recipient[@"uid"] = uid;
        recipients[uid] = recipient;
    }
    return recipients;
}
static NSString *DY778AutoSparkValidText(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] > 500) return nil;
    return [[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] length] ? value : nil;
}
NSString *DY778AutoSparkText(NSDictionary *config, NSDictionary *recipient) {
    return DY778AutoSparkValidText(recipient[@"text"] ?: config[@"text"]);
}
NSInteger DY778AutoSparkTime(NSDictionary *config, NSDictionary *recipient) {
    id value = recipient[@"minute"] ?: config[@"minute"] ?: @540;
    if (![value isKindOfClass:NSNumber.class] || [value doubleValue] != [value longLongValue] ||
        !DY778AutoSparkMinute([value longLongValue])) return -1;
    return [value integerValue];
}
NSString *DY778AutoSparkTimeText(NSInteger minute) {
    return DY778AutoSparkMinute(minute) ? [NSString stringWithFormat:@"%02ld:%02ld", (long)(minute / 60), (long)(minute % 60)] : @"未设置";
}
static BOOL DY778AutoSparkFlag(id value) { return [value isKindOfClass:NSNumber.class] && [value boolValue]; }
BOOL DY778AutoSparkEnabled(void) {
    return DKLicenseIsAuthorized() && DY778AutoSparkFlag(DY778AutoSparkConfig(DY778CurrentAccountID())[@"enabled"]);
}
BOOL DY778AutoSparkSaveConfig(NSString *account, NSDictionary *config) {
    if (!NSThread.isMainThread || !account.length || ![account isEqual:DY778CurrentAccountID()]) return NO;
    NSMutableDictionary *all = [DY778AutoSparkDictionary([DY778Preferences() objectForKey:DY778AutoSparkAccountsKey]) mutableCopy];
    if (config.count) all[account] = [config copy]; else [all removeObjectForKey:account];
    DY778Set(DY778AutoSparkAccountsKey, all);
    return YES;
}
static NSInteger DY778AutoSparkDay(NSDate *date, NSInteger *minute) {
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = NSTimeZone.localTimeZone;
    NSDateComponents *parts = [calendar components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay |
        NSCalendarUnitHour | NSCalendarUnitMinute fromDate:date];
    if (minute) *minute = parts.hour * 60 + parts.minute;
    return parts.year * 10000 + parts.month * 100 + parts.day;
}
static NSDictionary *DY778AutoSparkLedger(NSString *account, NSString *uid) {
    NSDictionary *all = DY778AutoSparkDictionary([DY778Preferences() objectForKey:DY778AutoSparkLedgerKey]);
    return DY778AutoSparkDictionary(DY778AutoSparkDictionary(all[account])[uid]);
}
static NSInteger DY778AutoSparkCounter(NSDictionary *entry) {
    id number = entry[@"counter"];
    return [number isKindOfClass:NSNumber.class] && [number doubleValue] == [number longLongValue] &&
        [number longLongValue] >= 0 && [number unsignedLongLongValue] <= (unsigned long long)NSIntegerMax ? [number integerValue] : 0;
}
static void DY778AutoSparkChanged(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:DY778AutoSparkChangedNotification object:nil];
}
static BOOL DY778AutoSparkWriteLedger(NSString *account, NSString *uid, NSDictionary *entry) {
    NSMutableDictionary *all = [DY778AutoSparkDictionary([DY778Preferences() objectForKey:DY778AutoSparkLedgerKey]) mutableCopy];
    NSMutableDictionary *friends = [DY778AutoSparkDictionary(all[account]) mutableCopy];
    friends[uid] = entry; all[account] = friends;
    [DY778Preferences() setObject:all forKey:DY778AutoSparkLedgerKey];
    // Persist the reservation before calling the host so a process restart cannot repeat a submission.
    BOOL persisted = [DY778Preferences() synchronize];
    DY778AutoSparkChanged();
    return persisted;
}
static void DY778AutoSparkSetReadiness(NSString *account, NSString *uid, NSString *message) {
    if (!DY778AutoSparkReadiness) DY778AutoSparkReadiness = [NSMutableDictionary dictionary];
    NSArray *key = @[account, uid];
    if ([DY778AutoSparkReadiness[key] isEqual:message]) return;
    DY778AutoSparkReadiness[key] = message; DY778AutoSparkChanged();
}
NSString *DY778AutoSparkStatus(NSString *account, NSString *uid) {
    if (!account.length || !uid.length) return @"尚未发送";
    NSDictionary *entry = DY778AutoSparkLedger(account, uid);
    if ([entry[@"day"] integerValue] >= DY778AutoSparkDay(NSDate.date, NULL)) {
        NSString *state = entry[@"state"];
        if ([state isEqual:@"sent"]) return @"今日已发送";
        if ([state isEqual:@"failed"]) return @"发送失败，今日不自动重发";
        if ([state isEqual:@"storageFailure"]) return @"未发送：发送记录保存失败，请检查存储空间";
        return @"已提交，等待确认；今日不重复发送";
    }
    return DY778AutoSparkReadiness[@[account, uid]] ?: @"今日待发送";
}

static BOOL DY778AutoSparkCanRun(void) {
    UIApplication *app = UIApplication.sharedApplication;
    if (app.applicationState == UIApplicationStateActive) return YES;
    NSString *account = DY778CurrentAccountID();
    return app.applicationState == UIApplicationStateBackground && DY778AutoSparkBackgroundAccount.length &&
        DY778AutoSparkBackgroundTask != UIBackgroundTaskInvalid &&
        [account isEqual:DY778AutoSparkBackgroundAccount] && DY778AutoSparkEnabled() &&
        DY778AutoSparkFlag(DY778AutoSparkConfig(account)[@"background"]) &&
        DY778AutoSparkBackgroundDay == DY778AutoSparkDay(NSDate.date, NULL) &&
        NSProcessInfo.processInfo.systemUptime < DY778AutoSparkBackgroundDeadline && app.backgroundTimeRemaining > 5;
}
NSString *DY778AutoSparkRuntimeStatus(void) {
    if (!DY778AutoSparkEnabled()) return @"自动续火已暂停";
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive)
        return DY778AutoSparkFlag(DY778AutoSparkConfig(DY778CurrentAccountID())[@"background"]) ?
            @"前台运行 · 已允许短时后台续发" : @"前台运行 · 退到后台后暂停";
    if (DY778AutoSparkCanRun()) return @"短时后台处理中，等待系统许可时间结束";
    if ([DY778AutoSparkBackgroundStatusAccount isEqual:DY778CurrentAccountID()]) return DY778AutoSparkBackgroundStatus;
    return @"等待回到前台";
}

static NSSet *DY778AutoSparkBackgroundWork(NSString *account) {
    NSDictionary *config = DY778AutoSparkConfig(account), *recipients = DY778AutoSparkRecipients(config);
    NSMutableSet *work = [NSMutableSet set];
    NSInteger minute = 0, day = DY778AutoSparkDay(NSDate.date, &minute);
    for (NSString *uid in recipients) {
        NSDictionary *recipient = recipients[uid], *entry = DY778AutoSparkLedger(account, uid);
        if ([uid isEqual:account] || [recipient[@"paused"] boolValue]) continue;
        if (DY778AutoSparkBackgroundRecipients && ![DY778AutoSparkBackgroundRecipients containsObject:uid]) continue;
        if ([entry[@"day"] integerValue] == day && [entry[@"state"] isEqual:@"pending"]) { [work addObject:uid]; continue; }
        if (DY778AutoSparkDue(YES, YES, account.length > 0, DY778AutoSparkText(config, recipient).length > 0,
            (int)minute, (int)DY778AutoSparkTime(config, recipient), (int)day, [entry[@"day"] intValue])) [work addObject:uid];
    }
    return work;
}
static void DY778AutoSparkStopBackground(NSString *status) {
    if (!DY778AutoSparkBackgroundAccount.length) return;
    UIBackgroundTaskIdentifier identifier = DY778AutoSparkBackgroundTask;
    DY778AutoSparkBackgroundStatusAccount = DY778AutoSparkBackgroundAccount;
    DY778AutoSparkBackgroundStatus = status;
    DY778AutoSparkBackgroundAccount = nil; DY778AutoSparkBackgroundDeadline = 0;
    DY778AutoSparkBackgroundRecipients = nil; DY778AutoSparkBackgroundDay = 0;
    DY778AutoSparkBackgroundTask = UIBackgroundTaskInvalid; ++DY778AutoSparkBackgroundGeneration;
    [DY778AutoSparkTimer invalidate]; DY778AutoSparkTimer = nil;
    if (identifier != UIBackgroundTaskInvalid) [UIApplication.sharedApplication endBackgroundTask:identifier];
    DY778AutoSparkChanged();
}
static void DY778AutoSparkPrepareBackground(void) {
    UIApplication *app = UIApplication.sharedApplication;
    NSString *account = DY778CurrentAccountID();
    if (app.applicationState == UIApplicationStateBackground || DY778AutoSparkBackgroundAttempted) return;
    DY778AutoSparkBackgroundAttempted = YES;
    NSSet *work = DY778AutoSparkBackgroundWork(account);
    if (DY778AutoSparkBackgroundAccount.length ||
        !DY778AutoSparkEnabled() || !DY778AutoSparkFlag(DY778AutoSparkConfig(account)[@"background"]) ||
        !work.count) return;
    DY778AutoSparkBackgroundRecipients = work;
    DY778AutoSparkBackgroundDay = DY778AutoSparkDay(NSDate.date, NULL);
    DY778AutoSparkBackgroundAccount = [account copy]; DY778AutoSparkBackgroundTask = UIBackgroundTaskInvalid;
    // Keep a safety margin for cleanup; the system may grant less than this local ceiling.
    DY778AutoSparkBackgroundDeadline = NSProcessInfo.processInfo.systemUptime + 25;
    NSUInteger generation = ++DY778AutoSparkBackgroundGeneration;
    UIBackgroundTaskIdentifier identifier = [app beginBackgroundTaskWithName:@"DY778.AutoSpark" expirationHandler:^{
        dispatch_block_t expire = ^{
            if (generation == DY778AutoSparkBackgroundGeneration)
                DY778AutoSparkStopBackground(@"后台时间已结束，等待回到前台");
        };
        if (NSThread.isMainThread) expire(); else dispatch_async(dispatch_get_main_queue(), expire);
    }];
    if (generation != DY778AutoSparkBackgroundGeneration) {
        if (identifier != UIBackgroundTaskInvalid) [app endBackgroundTask:identifier];
        return;
    }
    DY778AutoSparkBackgroundTask = identifier;
    if (identifier == UIBackgroundTaskInvalid) {
        DY778AutoSparkStopBackground(@"系统未提供足够后台时间，等待回到前台"); return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation == DY778AutoSparkBackgroundGeneration)
            DY778AutoSparkStopBackground(@"后台时间已结束，等待回到前台");
    });
    DY778AutoSparkChanged();
}
static void DY778AutoSparkEnterBackground(void) {
    // Request the assertion during deactivation, then use its budget only after entering background.
    // A notification delivered to an already-backgrounded process cannot acquire another lease.
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateBackground || !DY778AutoSparkBackgroundAccount.length) return;
    [DY778AutoSparkReadinessTimes removeAllObjects]; DY778AutoSparkSchedule(); DY778AutoSparkChanged();
}

// Match complete Objective-C ABIs before touching private host APIs.
static BOOL DY778AutoSparkMethod(Class cls, SEL selector, char result, const char *args) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.methodReturnType[0] != result || signature.numberOfArguments != strlen(args) + 2) return NO;
    for (NSUInteger i = 0; args[i]; i++) if ([signature getArgumentTypeAtIndex:i + 2][0] != args[i]) return NO;
    return YES;
}
static BOOL DY778AutoSparkCan(id object, NSString *name, char result, const char *args) {
    return object && DY778AutoSparkMethod(object_getClass(object), NSSelectorFromString(name), result, args);
}
static id DY778AutoSparkRoot(id object) {
    id root = DY778Read(object, @"sdkRoot") ?: DY778Read(object, @"r");
    if (root) return root;
    for (NSString *name in @[@"_sdkRoot", @"sdkRoot", @"_r", @"r"]) {
        Ivar ivar = class_getInstanceVariable(object_getClass(object), name.UTF8String);
        const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
        if (type && type[0] == '@') { id value = object_getIvar(object, ivar); if (value) return value; }
    }
    return nil;
}
static NSString *DY778AutoSparkRootAccount(id root) {
    return DY778Identifier(DY778Read(DY778Read(root, @"config"), @"uid"));
}
static void DY778AutoSparkCapture(id object, BOOL sender) {
    if (!object) return;
    dispatch_block_t capture = ^{
        if (sender) {
            if (!DY778AutoSparkSenders) DY778AutoSparkSenders = [NSHashTable weakObjectsHashTable];
            [DY778AutoSparkSenders addObject:object];
        } else {
            if (!DY778AutoSparkManagers) DY778AutoSparkManagers = [NSHashTable weakObjectsHashTable];
            [DY778AutoSparkManagers addObject:object];
        }
    };
    if (NSThread.isMainThread) capture(); else dispatch_async(dispatch_get_main_queue(), capture);
}
// AutoMessage-reversed's local hook report identifies these three template setters.
// Observe complete native triples only; never synthesize a type or send through the template.
@interface DY778AutoSparkTemplateObservation : NSObject
@property(nonatomic, copy) NSDictionary *body;
@property(nonatomic, weak) id conversation;
@property(nonatomic, strong) NSNumber *type;
@property(nonatomic, copy) NSString *account;
@property(nonatomic, weak) id root;
@property(nonatomic, copy) NSString *conversationID;
@property(nonatomic, copy) NSString *owner;
@property(nonatomic) NSUInteger fields;
@end
@implementation DY778AutoSparkTemplateObservation @end
static char DY778AutoSparkTemplateKey;

static NSDictionary *DY778AutoSparkPlainEnvelope(id body) {
    if ([body isKindOfClass:NSString.class]) {
        if ([body length] > 8192) return nil;
        body = [NSJSONSerialization JSONObjectWithData:[body dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    }
    if (![body isKindOfClass:NSDictionary.class] || !DY778AutoSparkValidText(body[@"text"])) return nil;
    NSSet *allowed = [NSSet setWithArray:@[@"text",@"aweType",@"mention_users",@"richTextInfos"]];
    for (id key in body) if (![allowed containsObject:key]) return nil;
    if (![NSJSONSerialization isValidJSONObject:body]) return nil;
    NSData *snapshot = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    return snapshot.length <= 8192 ? [NSJSONSerialization JSONObjectWithData:snapshot options:0 error:nil] : nil;
}
static void DY778AutoSparkObserveTemplate(id object, NSUInteger field, id value) {
    // A fresh field triple is required after each complete attempt, including failed attempts.
    // This prevents a reused template's new content from learning an old conversation/type.
    NSString *accountAtSetter = [DY778CurrentAccountID() copy];
    NSDictionary *bodyAtSetter = field == 1 ? DY778AutoSparkPlainEnvelope(value) : nil;
    id conversationRoot = field == 2 ? DY778AutoSparkRoot(value) : nil;
    NSString *ownerAtSetter = field == 2 ? [DY778AutoSparkRootAccount(conversationRoot) copy] : nil;
    NSString *cidAtSetter = field == 2 ? [DY778Identifier(DY778Read(value,@"identifier")) copy] : nil;
    dispatch_block_t observe = ^{
        DY778AutoSparkTemplateObservation *state = objc_getAssociatedObject(object,&DY778AutoSparkTemplateKey);
        if (!state) { state = [DY778AutoSparkTemplateObservation new]; objc_setAssociatedObject(object,&DY778AutoSparkTemplateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        NSString *currentAccount = DY778CurrentAccountID();
        if (![accountAtSetter isEqual:currentAccount]) { state.fields = 0; state.body = nil; state.conversation = nil; state.type = nil; return; }
        if ((state.fields & field) || ![state.account isEqual:currentAccount]) { state.fields = 0; state.body = nil; state.conversation = nil; state.type = nil; }
        state.account = currentAccount;
        if (field == 1) state.body = bodyAtSetter;
        else if (field == 2) { state.conversation = value; state.root = conversationRoot; state.owner = ownerAtSetter; state.conversationID = cidAtSetter; }
        else if (field == 4) state.type = value;
        state.fields |= field;
        if (state.fields != 7) return; state.fields = 0;
        id conversation = state.conversation;
        if (!DY778AutoSparkPlainEnvelope(state.body) || !state.type || state.type.longLongValue <= 0 ||
            ![conversation isKindOfClass:NSClassFromString(@"TIMXOConversation")]) return;
        id root = DY778AutoSparkRoot(conversation); NSString *account = DY778AutoSparkRootAccount(root);
        NSString *cid = DY778Identifier(DY778Read(conversation,@"identifier"));
        if (!account.length || root != state.root || ![account isEqual:state.owner] || ![cid isEqual:state.conversationID] || ![account isEqual:DY778CurrentAccountID()] ||
            !DY778SparkSingleChatBindingMatches(cid.UTF8String,account.UTF8String,account.UTF8String,NULL) ||
            !DY778AutoSparkFlag(DY778Read(conversation,@"isCurrentUserAParticipant"))) return;
        // Template enums are not proven identical to IESIM message types. Preserve the
        // native conversation only; type learning remains exclusive to real IESIM sends/receipts.
        if (!DY778AutoSparkTemplateConversations) DY778AutoSparkTemplateConversations = [NSMapTable strongToWeakObjectsMapTable];
        [DY778AutoSparkTemplateConversations setObject:conversation forKey:@[account,cid]];
        [DY778AutoSparkReadinessTimes removeAllObjects];
    };
    if (NSThread.isMainThread) observe(); else dispatch_async(dispatch_get_main_queue(),observe);
}
static BOOL DY778AutoSparkInstallTemplateHooks(Class cls) {
    static NSMutableSet *installed; if (!installed) installed = [NSMutableSet set];
    if (!cls || !DY778AutoSparkMethod(cls,NSSelectorFromString(@"setContent:"),'v',"@") ||
        !DY778AutoSparkMethod(cls,NSSelectorFromString(@"setConversation:"),'v',"@")) return NO;
    BOOL wide = DY778AutoSparkMethod(cls,NSSelectorFromString(@"setMessageType:"),'v',"q");
    if (!wide && !DY778AutoSparkMethod(cls,NSSelectorFromString(@"setMessageType:"),'v',"i")) return NO;
    NSString *className = NSStringFromClass(cls); if ([installed containsObject:className]) return YES;
    for (NSString *name in @[@"setContent:",@"setConversation:",@"setMessageType:"]) {
        SEL selector = NSSelectorFromString(name); Method method = class_getInstanceMethod(cls,selector);
        IMP original = method_getImplementation(method); IMP replacement;
        if ([name isEqual:@"setMessageType:"]) {
            if (wide) replacement = imp_implementationWithBlock(^(id object,long long value) { ((void (*)(id,SEL,long long))original)(object,selector,value); DY778AutoSparkObserveTemplate(object,4,@(value)); });
            else replacement = imp_implementationWithBlock(^(id object,int value) { ((void (*)(id,SEL,int))original)(object,selector,value); DY778AutoSparkObserveTemplate(object,4,@(value)); });
        } else {
            NSUInteger field = [name isEqual:@"setContent:"] ? 1 : 2;
            replacement = imp_implementationWithBlock(^(id object,id value) { ((void (*)(id,SEL,id))original)(object,selector,value); DY778AutoSparkObserveTemplate(object,field,value); });
        }
        class_replaceMethod(cls,selector,replacement,method_getTypeEncoding(method));
    }
    [installed addObject:className]; return YES;
}
static id DY778AutoSparkFindConversation(id value, NSString *cid, NSUInteger depth) {
    if (!value || depth > 3) return nil;
    if ([value isKindOfClass:NSClassFromString(@"TIMXOConversation")])
        return [DY778Identifier(DY778Read(value, @"identifier")) isEqual:cid] ? value : nil;
    if ([value isKindOfClass:NSDictionary.class]) value = [value allValues];
    if ([value isKindOfClass:NSArray.class]) for (id item in value) {
        id found = DY778AutoSparkFindConversation(item, cid, depth + 1); if (found) return found;
    }
    return nil;
}
static NSNumber *DY778AutoSparkTextType(id model) {
    id body = DY778Read(model, @"content") ?: DY778Read(model, @"messageContentDict");
    if (!DY778AutoSparkPlainEnvelope(body)) return nil;
    NSNumber *number = DY778Read(model, @"messageType");
    return [number isKindOfClass:NSNumber.class] && number.longLongValue > 0 ? number : nil;
}
static NSString *DY778AutoSparkFormatKey(void) {
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    return [NSString stringWithFormat:@"spark.auto.textTypes.%@.%@", info[@"CFBundleShortVersionString"] ?: @"", info[@"CFBundleVersion"] ?: @""];
}
static void DY778AutoSparkLearn(id sender, id model) {
    DY778AutoSparkCapture(sender, YES);
    NSNumber *type = DY778AutoSparkTextType(model);
    id root = DY778AutoSparkRoot(sender);
    NSString *owner = DY778AutoSparkRootAccount(root);
    NSString *cid = DY778Identifier(DY778Read(model, @"conversationId"));
    if (!type || !owner.length || !DY778SparkSingleChatBindingMatches(cid.UTF8String, owner.UTF8String, owner.UTF8String, NULL)) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![owner isEqual:DY778CurrentAccountID()] || ![owner isEqual:DY778AutoSparkRootAccount(root)]) return;
        NSMutableDictionary *known = [DY778AutoSparkDictionary([DY778Preferences() objectForKey:DY778AutoSparkFormatKey()]) mutableCopy];
        known[owner] = type; [DY778Preferences() setObject:known forKey:DY778AutoSparkFormatKey()];
        [DY778AutoSparkReadinessTimes removeAllObjects];
    });
}
static BOOL DY778AutoSparkApplyReceipt(NSString *account, NSString *uid, NSString *cid, NSString *identifier, id error) {
    NSMutableDictionary *entry = [DY778AutoSparkLedger(account,uid) mutableCopy];
    if (!identifier.length || (![entry[@"messageID"] isEqual:identifier] && ![entry[@"requestID"] isEqual:identifier]) || ![entry[@"conversation"] isEqual:cid]) return NO;
    if ([entry[@"state"] isEqual:@"sent"]) return YES;
    entry[@"state"] = error ? @"failed" : @"sent";
    if (!error && [entry[@"sequence"] isKindOfClass:NSNumber.class] && [entry[@"sequence"] integerValue] > DY778AutoSparkCounter(entry)) entry[@"counter"] = entry[@"sequence"];
    DY778AutoSparkWriteLedger(account,uid,entry);
    if ([account isEqual:DY778AutoSparkBackgroundAccount] && !DY778AutoSparkBackgroundWork(account).count) DY778AutoSparkStopBackground(@"本轮后台处理已完成，等待回到前台");
    return YES;
}
static void DY778AutoSparkReceipt(id sender, id message, id conversation, id error) {
    DY778AutoSparkCapture(sender, YES);
    id root = DY778AutoSparkRoot(sender);
    NSString *account = DY778AutoSparkRootAccount(root);
    NSString *cid = [conversation isKindOfClass:NSString.class] ? conversation : DY778Identifier(DY778Read(conversation, @"identifier"));
    NSString *identifier = DY778Identifier(DY778Read(message, @"identifier"));
    NSString *from = DY778Identifier(DY778Read(message, @"sender"));
    char peer[33];
    if (![from isEqual:account] || !DY778SparkSingleChatPeer(cid.UTF8String, account.UTF8String, peer, sizeof(peer))) return;
    NSString *uid = [NSString stringWithUTF8String:peer];
    NSNumber *type = !error ? DY778AutoSparkTextType(message) : nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!account.length || ![account isEqual:DY778AutoSparkRootAccount(root)]) return;
        if (type && [account isEqual:DY778CurrentAccountID()]) {
            NSMutableDictionary *known = [DY778AutoSparkDictionary([DY778Preferences() objectForKey:DY778AutoSparkFormatKey()]) mutableCopy];
            known[account] = type; [DY778Preferences() setObject:known forKey:DY778AutoSparkFormatKey()];
            [DY778AutoSparkReadinessTimes removeAllObjects];
        }
        if (DY778AutoSparkApplyReceipt(account,uid,cid,identifier,error)) return;
        // The host can spin a nested run loop and emit its native ID before sendMessage:
        // returns that ID. Buffer only within this exact pending request; replay still
        // requires the final native/request alias, never CID alone.
        NSDictionary *flight = DY778AutoSparkInFlight[@[account,uid]];
        NSDictionary *entry = DY778AutoSparkLedger(account,uid);
        NSMutableArray *receipts = flight[@"receipts"];
        if (identifier.length && [flight[@"requestID"] isEqual:entry[@"requestID"]] && [flight[@"conversation"] isEqual:cid] && receipts.count < 8)
            [receipts addObject:@{@"identifier":identifier,@"error":error ?: NSNull.null}];
    });
}

static void DY778AutoSparkSubmit(NSString *account, NSString *uid, NSString *text, NSInteger day) {
    NSDate *now = NSDate.date;
    NSDictionary *startingConfig = DY778AutoSparkConfig(account), *startingRecipient = DY778AutoSparkDictionary(DY778AutoSparkRecipients(startingConfig)[uid]);
    NSInteger counter = DY778AutoSparkCounter(DY778AutoSparkLedger(account,uid));
    if (counter == NSIntegerMax) { DY778AutoSparkSetReadiness(account,uid,@"发送计数已达上限，请检查配置"); return; }
    NSInteger sequence = counter + 1; BOOL templates = DY778AutoSparkFlag(startingConfig[@"templates"]);
    NSString *rendered = templates ? DY778AutoSparkExpandTemplate(text,startingRecipient,sequence,now) : DY778AutoSparkValidText(text);
    if (!rendered) { DY778AutoSparkSetReadiness(account,uid,@"续火消息展开后为空或超过 500 字，请修改内容"); return; }
    NSNumber *type = DY778AutoSparkDictionary([DY778Preferences() objectForKey:DY778AutoSparkFormatKey()])[account];
    if (![type isKindOfClass:NSNumber.class] || type.longLongValue <= 0) {
        DY778AutoSparkSetReadiness(account, uid, @"首次使用请先在抖音正常发送一条文字消息"); return;
    }
    id sender = nil, manager = nil, root = nil;
    for (id candidate in DY778AutoSparkSenders.allObjects) {
        id candidateRoot = DY778AutoSparkRoot(candidate);
        BOOL receipts = DY778AutoSparkCan(candidate, @"message:inConversation:didReceiveResponse:error:", 'v', "@@@@") ||
            DY778AutoSparkCan(candidate, @"message:inConversation:didReceiveAsyncResponse:error:", 'v', "@@@@");
        if (![DY778AutoSparkRootAccount(candidateRoot) isEqual:account] || !receipts ||
            !DY778AutoSparkCan(candidate, @"sendMessage:", '@', "@")) continue;
        for (id service in DY778AutoSparkManagers.allObjects) {
            if (DY778AutoSparkRoot(service) == candidateRoot) { sender = candidate; manager = service; root = candidateRoot; break; }
        }
        if (sender) break;
    }
    NSString *unavailable = @"消息服务未就绪，请先打开一次好友聊天";
    NSString *cid = nil; id conversation = nil;
    if (sender && DY778AutoSparkCan(manager, @"conversationIDFor1to1ChatWithOtherUserID:inbox:", '@', "qi") &&
        DY778AutoSparkCan(manager, @"fetchConversationsWithIdentifiers:", '@', "@")) {
        @try {
            cid = ((id (*)(id, SEL, long long, int))objc_msgSend)(manager, NSSelectorFromString(@"conversationIDFor1to1ChatWithOtherUserID:inbox:"), uid.longLongValue, 0);
            if ([cid isKindOfClass:NSString.class] && DY778SparkSingleChatBindingMatches(cid.UTF8String, account.UTF8String, DY778AutoSparkRootAccount(root).UTF8String, uid.UTF8String)) {
                id found = ((id (*)(id, SEL, id))objc_msgSend)(manager, NSSelectorFromString(@"fetchConversationsWithIdentifiers:"), @[cid]);
                conversation = DY778AutoSparkFindConversation(found, cid, 0);
                if (!conversation) {
                    id observed = [DY778AutoSparkTemplateConversations objectForKey:@[account,cid]];
                    if (DY778AutoSparkRoot(observed) == root && [DY778Identifier(DY778Read(observed,@"identifier")) isEqual:cid]) conversation = observed;
                }
            }
        } @catch (__unused NSException *exception) { conversation = nil; }
        unavailable = @"未取得好友的已有会话，请先打开一次该聊天";
    }
    if (!conversation || DY778AutoSparkRoot(conversation) != root ||
        !DY778AutoSparkFlag(DY778Read(conversation, @"isCurrentUserAParticipant"))) {
        DY778AutoSparkSetReadiness(account, uid, unavailable); return;
    }
    Class cls = NSClassFromString(@"IESIMSendMessageModel");
    if (!DY778AutoSparkMethod(cls, NSSelectorFromString(@"initWithConversationId:"), '@', "@") ||
        !DY778AutoSparkMethod(cls, NSSelectorFromString(@"setMessageType:"), 'v', "q") ||
        !DY778AutoSparkMethod(cls, NSSelectorFromString(@"setMessageContentDict:"), 'v', "@") ||
        !DY778AutoSparkMethod(cls, NSSelectorFromString(@"setPreferMessageId:"), 'v', "@")) {
        DY778AutoSparkSetReadiness(account, uid, @"当前抖音版本的文字发送接口不兼容"); return;
    }
    id model = nil; NSString *requestID = NSUUID.UUID.UUIDString;
    @try {
        model = [(id<DY778AutoSparkModelInitializable>)[cls alloc] initWithConversationId:cid];
        if (!model) return;
        ((void (*)(id, SEL, long long))objc_msgSend)(model, NSSelectorFromString(@"setMessageType:"), type.longLongValue);
        ((void (*)(id, SEL, id))objc_msgSend)(model, NSSelectorFromString(@"setMessageContentDict:"), @{@"text":rendered});
        ((void (*)(id, SEL, id))objc_msgSend)(model, NSSelectorFromString(@"setPreferMessageId:"), requestID);
    } @catch (__unused NSException *exception) { DY778AutoSparkSetReadiness(account, uid, @"文字消息创建失败，稍后重试"); return; }
    // Re-read the live configuration immediately before a send; no queued recipient snapshots.
    NSDictionary *config = DY778AutoSparkConfig(account), *recipient = DY778AutoSparkDictionary(DY778AutoSparkRecipients(config)[uid]);
    NSString *liveRendered = templates ? DY778AutoSparkExpandTemplate(DY778AutoSparkText(config,recipient),recipient,sequence,now) : DY778AutoSparkText(config,recipient);
    NSInteger minute = 0, currentDay = DY778AutoSparkDay(NSDate.date, &minute);
    if (currentDay != day || !recipient.count || templates != DY778AutoSparkFlag(config[@"templates"]) || ![rendered isEqual:liveRendered] ||
        counter != DY778AutoSparkCounter(DY778AutoSparkLedger(account,uid)) || !DY778AutoSparkDue(DY778AutoSparkEnabled() && ![recipient[@"paused"] boolValue],
        DY778AutoSparkCanRun(), [account isEqual:DY778CurrentAccountID()] &&
        [account isEqual:DY778AutoSparkRootAccount(root)], [text isEqual:DY778AutoSparkText(config, recipient)], (int)minute,
        (int)DY778AutoSparkTime(config, recipient), (int)day, [DY778AutoSparkLedger(account, uid)[@"day"] intValue])) return;
    NSMutableDictionary *entry = [@{@"day":@(day), @"state":@"pending", @"messageID":requestID, @"requestID":requestID,
        @"conversation":cid, @"counter":@(counter), @"sequence":@(sequence), @"resolvedText":rendered} mutableCopy];
    if (!DY778AutoSparkWriteLedger(account, uid, entry)) {
        entry[@"state"] = @"storageFailure"; DY778AutoSparkWriteLedger(account, uid, entry); return;
    }
    DY778AutoSparkLastSubmission = NSProcessInfo.processInfo.systemUptime;
    if (!DY778AutoSparkInFlight) DY778AutoSparkInFlight = [NSMutableDictionary dictionary];
    NSArray *flightKey = @[account,uid];
    NSDictionary *flight = @{@"requestID":requestID,@"conversation":cid,@"receipts":[NSMutableArray array]};
    DY778AutoSparkInFlight[flightKey] = flight;
    @try {
        id message = ((id (*)(id, SEL, id))objc_msgSend)(sender, NSSelectorFromString(@"sendMessage:"), model);
        NSString *nativeID = DY778Identifier(DY778Read(message, @"identifier"));
        if (nativeID.length && ![nativeID isEqual:requestID]) {
            // A nested host run loop may have already delivered a receipt. Merge only the
            // native alias into the current record, retaining its sent/failed state and counter.
            NSMutableDictionary *latest = [DY778AutoSparkLedger(account,uid) mutableCopy];
            if ([latest[@"requestID"] isEqual:requestID]) { latest[@"messageID"] = nativeID; DY778AutoSparkWriteLedger(account,uid,latest); }
        }
        for (NSDictionary *receipt in flight[@"receipts"]) DY778AutoSparkApplyReceipt(account,uid,cid,receipt[@"identifier"],receipt[@"error"] == NSNull.null ? nil : receipt[@"error"]);
    } @catch (__unused NSException *exception) {
        // The host may already have accepted it. Keep the reservation until its receipt arrives.
        DY778AutoSparkChanged();
    } @finally {
        if (DY778AutoSparkInFlight[flightKey] == flight) [DY778AutoSparkInFlight removeObjectForKey:flightKey];
    }
}

BOOL DY778AutoSparkSendTextToConversation(NSString *account, NSString *conversationID, NSString *text) {
    if (!NSThread.isMainThread || !DKLicenseIsAuthorized() || UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        !account.length || ![account isEqual:DY778CurrentAccountID()] || ![text isKindOfClass:NSString.class] ||
        !text.length || text.length > 500 || !DY778AutoSparkPlainEnvelope(@{@"text":text}) || !conversationID.length) return NO;
    char peer[33] = {0};
    if (!DY778SparkSingleChatPeer(conversationID.UTF8String, account.UTF8String, peer, sizeof(peer))) return NO;
    id sender = nil, manager = nil, root = nil;
    for (id candidate in DY778AutoSparkSenders.allObjects) {
        id candidateRoot = DY778AutoSparkRoot(candidate);
        if (![DY778AutoSparkRootAccount(candidateRoot) isEqual:account] ||
            !DY778AutoSparkCan(candidate,@"sendMessage:",'@',"@") ||
            (!DY778AutoSparkCan(candidate,@"message:inConversation:didReceiveResponse:error:",'v',"@@@@") &&
             !DY778AutoSparkCan(candidate,@"message:inConversation:didReceiveAsyncResponse:error:",'v',"@@@@"))) continue;
        for (id service in DY778AutoSparkManagers.allObjects) {
            if (DY778AutoSparkRoot(service) == candidateRoot &&
                DY778AutoSparkCan(service,@"fetchConversationsWithIdentifiers:",'@',"@")) {
                sender = candidate; manager = service; root = candidateRoot; break;
            }
        }
        if (sender) break;
    }
    if (!sender || !manager || !root || ![DY778AutoSparkRootAccount(root) isEqual:account] ||
        !DY778SparkSingleChatBindingMatches(conversationID.UTF8String,account.UTF8String,account.UTF8String,peer)) return NO;
    NSNumber *type = DY778AutoSparkDictionary([DY778Preferences() objectForKey:DY778AutoSparkFormatKey()])[account];
    if (![type isKindOfClass:NSNumber.class] || type.longLongValue <= 0) return NO;
    id conversation = nil;
    @try {
        id result = ((id (*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"fetchConversationsWithIdentifiers:"),@[conversationID]);
        conversation = DY778AutoSparkFindConversation(result,conversationID,0);
    } @catch (__unused NSException *exception) { return NO; }
    if (!conversation || DY778AutoSparkRoot(conversation) != root ||
        !DY778AutoSparkFlag(DY778Read(conversation,@"isCurrentUserAParticipant")) ||
        ![DY778Identifier(DY778Read(conversation,@"identifier")) isEqual:conversationID]) return NO;
    Class cls = NSClassFromString(@"IESIMSendMessageModel");
    SEL init = NSSelectorFromString(@"initWithConversationId:"), setType = NSSelectorFromString(@"setMessageType:"),
        setContent = NSSelectorFromString(@"setMessageContentDict:"), setPreferred = NSSelectorFromString(@"setPreferMessageId:");
    if (!DY778AutoSparkMethod(cls,init,'@',"@") || !DY778AutoSparkMethod(cls,setType,'v',"q") ||
        !DY778AutoSparkMethod(cls,setContent,'v',"@") || !DY778AutoSparkMethod(cls,setPreferred,'v',"@")) return NO;
    NSString *requestID = NSUUID.UUID.UUIDString; id model = nil;
    @try {
        model = [(id<DY778AutoSparkModelInitializable>)[cls alloc] initWithConversationId:conversationID];
        if (!model) return NO;
        ((void (*)(id,SEL,long long))objc_msgSend)(model,setType,type.longLongValue);
        ((void (*)(id,SEL,id))objc_msgSend)(model,setContent,@{@"text":text});
        ((void (*)(id,SEL,id))objc_msgSend)(model,setPreferred,requestID);
        if (![account isEqual:DY778CurrentAccountID()] || !DKLicenseIsAuthorized() ||
            ![DY778AutoSparkRootAccount(DY778AutoSparkRoot(sender)) isEqual:account] ||
            !DY778SparkSingleChatBindingMatches(conversationID.UTF8String,account.UTF8String,account.UTF8String,peer)) return NO;
        ((id (*)(id,SEL,id))objc_msgSend)(sender,NSSelectorFromString(@"sendMessage:"),model);
    } @catch (__unused NSException *exception) { return NO; }
    return YES;
}

static void DY778AutoSparkTick(void) {
    if (DY778AutoSparkBackgroundAccount.length && (!DY778AutoSparkCanRun() || !DY778AutoSparkBackgroundWork(DY778AutoSparkBackgroundAccount).count)) {
        DY778AutoSparkStopBackground(@"后台处理已停止，等待回到前台"); return;
    }
    if (!DY778AutoSparkEnabled() || !DY778AutoSparkCanRun() ||
        NSProcessInfo.processInfo.systemUptime - DY778AutoSparkLastSubmission < 3) return;
    NSString *account = DY778CurrentAccountID(); NSDictionary *config = DY778AutoSparkConfig(account);
    NSInteger minute = 0, day = DY778AutoSparkDay(NSDate.date, &minute);
    NSDictionary *recipients = DY778AutoSparkRecipients(config);
    NSUInteger checked = 0;
    if (!DY778AutoSparkReadinessTimes) DY778AutoSparkReadinessTimes = [NSMutableDictionary dictionary];
    for (id uid in [recipients.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if (![uid isKindOfClass:NSString.class] || !DY778AutoSparkUserID([uid UTF8String], NULL) || [uid isEqual:account]) continue;
        if (DY778AutoSparkBackgroundRecipients && ![DY778AutoSparkBackgroundRecipients containsObject:uid]) continue;
        NSDictionary *recipient = DY778AutoSparkDictionary(recipients[uid]);
        NSString *text = DY778AutoSparkText(config, recipient);
        if (!DY778AutoSparkDue(![recipient[@"paused"] boolValue], YES, account.length > 0, text.length > 0,
            (int)minute, (int)DY778AutoSparkTime(config, recipient), (int)day, [DY778AutoSparkLedger(account, uid)[@"day"] intValue])) continue;
        NSArray *key = @[account, uid]; NSTimeInterval uptime = NSProcessInfo.processInfo.systemUptime;
        NSNumber *lastCheck = DY778AutoSparkReadinessTimes[key];
        if (lastCheck && uptime - lastCheck.doubleValue < 30) continue;
        DY778AutoSparkReadinessTimes[key] = @(uptime);
        DY778AutoSparkSubmit(account, uid, text, day);
        if (NSProcessInfo.processInfo.systemUptime - DY778AutoSparkLastSubmission < 3) break;
        if (++checked >= 8) break;
    }
}
static void DY778AutoSparkSchedule(void) {
    [DY778AutoSparkTimer invalidate]; DY778AutoSparkTimer = nil;
    if (DY778AutoSparkBackgroundAccount.length && (!DY778AutoSparkCanRun() || !DY778AutoSparkBackgroundWork(DY778AutoSparkBackgroundAccount).count))
        DY778AutoSparkStopBackground(@"后台处理已停止，等待回到前台");
    if (!DY778AutoSparkCanRun()) return;
    BOOL configured = NO;
    NSDictionary *accounts = DY778AutoSparkDictionary([DY778Preferences() objectForKey:DY778AutoSparkAccountsKey]);
    for (id value in accounts.allValues) if (DY778AutoSparkFlag(DY778AutoSparkDictionary(value)[@"enabled"])) { configured = YES; break; }
    if (!configured) return;
    DY778AutoSparkTimer = [NSTimer timerWithTimeInterval:3 repeats:YES block:^(__unused NSTimer *timer) { DY778AutoSparkTick(); }];
    [NSRunLoop.mainRunLoop addTimer:DY778AutoSparkTimer forMode:NSRunLoopCommonModes];
    DY778AutoSparkTick();
}
static void DY778AutoSparkInstallHooks(void) {
    static NSMutableSet *installed; if (!installed) installed = [NSMutableSet set];
    Class sender = NSClassFromString(@"IESIMMessageSender"), manager = NSClassFromString(@"TIMXOConversationManager");
    DY778RecordHook(@"spark.auto.template",DY778AutoSparkInstallTemplateHooks(NSClassFromString(@"TIMXSenderMessageTemplate")));
    for (NSUInteger index = 0; index < 2; index++) {
        Class cls = index ? manager : sender; NSString *name = index ? @"initWithRootObject:" : @"init";
        NSString *key = [NSString stringWithFormat:@"%@.%@", NSStringFromClass(cls), name];
        SEL selector = NSSelectorFromString(name);
        if ([installed containsObject:key] || !DY778AutoSparkMethod(cls, selector, '@', index ? "@" : "")) continue;
        IMP original = method_getImplementation(class_getInstanceMethod(cls, selector)); IMP replacement;
        if (index) replacement = imp_implementationWithBlock(^id(id object, id root) {
            id result = ((id (*)(id, SEL, id))original)(object, selector, root); DY778AutoSparkCapture(result, NO); return result;
        });
        else replacement = imp_implementationWithBlock(^id(id object) {
            id result = ((id (*)(id, SEL))original)(object, selector); DY778AutoSparkCapture(result, YES); return result;
        });
        class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(class_getInstanceMethod(cls, selector))); [installed addObject:key];
    }
    for (NSString *name in @[@"sendMessage:", @"asyncSendMessage:completion:"]) {
        BOOL async = [name hasPrefix:@"async"]; SEL selector = NSSelectorFromString(name);
        if ([installed containsObject:name] || !DY778AutoSparkMethod(sender, selector, async ? 'v' : '@', async ? "@@" : "@")) continue;
        IMP original = method_getImplementation(class_getInstanceMethod(sender, selector)); IMP replacement;
        if (async) replacement = imp_implementationWithBlock(^(id object, id model, id completion) {
            DY778AutoSparkLearn(object, model); ((void (*)(id, SEL, id, id))original)(object, selector, model, completion);
        });
        else replacement = imp_implementationWithBlock(^id(id object, id model) {
            DY778AutoSparkLearn(object, model); return ((id (*)(id, SEL, id))original)(object, selector, model);
        });
        class_replaceMethod(sender, selector, replacement, method_getTypeEncoding(class_getInstanceMethod(sender, selector))); [installed addObject:name];
    }
    for (NSString *name in @[@"message:inConversation:didReceiveResponse:error:", @"message:inConversation:didReceiveAsyncResponse:error:"]) {
        SEL selector = NSSelectorFromString(name);
        if ([installed containsObject:name] || !DY778AutoSparkMethod(sender, selector, 'v', "@@@@")) continue;
        IMP original = method_getImplementation(class_getInstanceMethod(sender, selector));
        IMP replacement = imp_implementationWithBlock(^(id object, id message, id conversation, id response, id error) {
            ((void (*)(id, SEL, id, id, id, id))original)(object, selector, message, conversation, response, error);
            DY778AutoSparkReceipt(object, message, conversation, error);
        });
        class_replaceMethod(sender, selector, replacement, method_getTypeEncoding(class_getInstanceMethod(sender, selector))); [installed addObject:name];
    }
    // Existing SDK managers can predate installation; capture them on their normal read path as well.
    NSString *name = @"fetchConversationsWithIdentifiers:"; SEL selector = NSSelectorFromString(name);
    if (![installed containsObject:name] && DY778AutoSparkMethod(manager, selector, '@', "@")) {
        IMP original = method_getImplementation(class_getInstanceMethod(manager, selector));
        IMP replacement = imp_implementationWithBlock(^id(id object, id identifiers) {
            DY778AutoSparkCapture(object, NO); return ((id (*)(id, SEL, id))original)(object, selector, identifiers);
        });
        class_replaceMethod(manager, selector, replacement, method_getTypeEncoding(class_getInstanceMethod(manager, selector))); [installed addObject:name];
    }
    DY778RecordHook(@"spark.auto.send", [installed containsObject:@"sendMessage:"]);
    DY778RecordHook(@"spark.auto.receipt", [installed containsObject:@"message:inConversation:didReceiveResponse:error:"] ||
        [installed containsObject:@"message:inConversation:didReceiveAsyncResponse:error:"]);
}
void DY778InstallAutoSpark(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DY778InstallAutoSpark(); }); return; }
    DY778AutoSparkInstallHooks();
    static dispatch_once_t once; dispatch_once(&once, ^{
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            [DY778AutoSparkTimer invalidate]; DY778AutoSparkTimer = nil;
            DY778AutoSparkPrepareBackground();
        }];
        [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            DY778AutoSparkEnterBackground();
        }];
        [center addObserverForName:UIApplicationWillEnterForegroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            DY778AutoSparkStopBackground(@"已返回前台");
        }];
        [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            DY778AutoSparkStopBackground(@"已返回前台"); DY778AutoSparkBackgroundAttempted = NO;
            DY778AutoSparkSchedule(); DY778AutoSparkChanged();
        }];
        for (NSNotificationName name in @[UIApplicationSignificantTimeChangeNotification, NSSystemTimeZoneDidChangeNotification]) {
            [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DY778AutoSparkSchedule(); }];
        }
        [center addObserverForName:DY778PreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key = note.userInfo[@"key"];
            if (!key.length || [key isEqual:DY778AutoSparkAccountsKey]) {
                [DY778AutoSparkReadinessTimes removeAllObjects]; DY778AutoSparkSchedule();
            }
        }];
    });
    // Poll while active, including after account changes; each tick selects the current account anew.
    if (!DY778AutoSparkTimer) DY778AutoSparkSchedule();
}
void DY778ResetAutoSpark(void) {
    DY778AutoSparkStopBackground(@"已关闭自动续火");
    DY778Set(DY778AutoSparkAccountsKey, nil); [DY778AutoSparkReadiness removeAllObjects];
    [DY778AutoSparkReadinessTimes removeAllObjects];
    [DY778AutoSparkTimer invalidate]; DY778AutoSparkTimer = nil;
}

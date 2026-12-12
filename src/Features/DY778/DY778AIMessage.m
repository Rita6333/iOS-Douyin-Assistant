#import "DY778AIMessage.h"
#import "DY778AIMessagePolicy.h"
#import "DY778AutoSpark.h"
#import "DY778AutoSparkPolicy.h"
#import "DY778SparkPolicy.h"
#import "DY778Core.h"
#import "DKLicense.h"
#import <math.h>
#include <limits.h>

static NSString *const DY778AIMessageConfigsKey = @"ai.message.configs";
static NSString *DY778AIMessageClean(NSString *value, NSUInteger limit) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSString *clean = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return clean.length <= limit ? clean : @"";
}
static NSDictionary *DY778AIMessageDictionary(id value) { return [value isKindOfClass:NSDictionary.class] ? value : @{}; }
NSDictionary *DY778AIMessageConfig(NSString *account) {
    if (!account.length) return @{};
    NSDictionary *all = DY778AIMessageDictionary([DY778Preferences() objectForKey:DY778AIMessageConfigsKey]);
    NSDictionary *saved = DY778AIMessageDictionary(all[account]);
    return @{@"enabled":@([saved[@"enabled"] boolValue]),
             @"endpoint":DY778AIMessageClean(saved[@"endpoint"] ?: @"https://api.openai.com/v1/chat/completions", 512),
             @"model":DY778AIMessageClean(saved[@"model"], 128),
             @"style":DY778AIMessageClean(saved[@"style"] ?: @"请用自然、简短、友好的中文回复。只给出一条可直接发送的消息。", 1000)};
}
BOOL DY778AIMessageSaveConfig(NSString *account, NSDictionary *config) {
    if (!NSThread.isMainThread || !account.length || ![account isEqual:DY778CurrentAccountID()] || ![config isKindOfClass:NSDictionary.class]) return NO;
    NSString *endpoint = DY778AIMessageClean(config[@"endpoint"], 512);
    NSString *model = DY778AIMessageClean(config[@"model"], 128);
    NSString *style = DY778AIMessageClean(config[@"style"], 1000);
    NSURLComponents *parts = [NSURLComponents componentsWithString:endpoint];
    if (!parts || ![parts.scheme.lowercaseString isEqual:@"https"] || !parts.host.length || parts.user || parts.password || parts.fragment ||
        !endpoint.length || ([config[@"enabled"] boolValue] && !model.length) || !style.length ||
        ![config[@"enabled"] isKindOfClass:NSNumber.class]) return NO;
    NSMutableDictionary *all = [DY778AIMessageDictionary([DY778Preferences() objectForKey:DY778AIMessageConfigsKey]) mutableCopy];
    all[account] = @{@"enabled":@([config[@"enabled"] boolValue]), @"endpoint":endpoint, @"model":model, @"style":style};
    [DY778Preferences() setObject:all forKey:DY778AIMessageConfigsKey];
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:DY778PreferencesChangedNotification object:nil
            userInfo:@{@"key":DY778AIMessageConfigsKey}];
    });
    return YES;
}

static NSError *DY778AIMessageError(NSInteger code, NSString *description) {
    return [NSError errorWithDomain:@"DY778AIMessage" code:code userInfo:@{NSLocalizedDescriptionKey:description ?: @"AI 请求失败"}];
}
static NSString *DY778AIMessageEndpoint(NSString *raw) {
    NSString *endpoint = DY778AIMessageClean(raw, 512);
    NSURLComponents *parts = [NSURLComponents componentsWithString:endpoint];
    if (!parts || ![parts.scheme.lowercaseString isEqual:@"https"] || !parts.host.length || parts.user || parts.password || parts.fragment) return nil;
    return parts.string;
}
void DY778AIMessageGenerateReply(NSString *account, NSString *incomingText, NSString *style, NSString *endpoint,
                                NSString *model, NSString *apiKey, DY778AIMessageCompletion completion) {
    NSString *text = DY778AIMessageClean(incomingText, 1500), *cleanModel = DY778AIMessageClean(model, 128);
    NSString *cleanKey = DY778AIMessageClean(apiKey, 4096), *urlText = DY778AIMessageEndpoint(endpoint);
    NSString *cleanStyle = DY778AIMessageClean(style, 1000);
    if (!DKLicenseIsAuthorized() || !account.length || ![account isEqual:DY778CurrentAccountID()] || !text.length ||
        !cleanModel.length || !cleanKey.length || !urlText.length || !cleanStyle.length || !completion) {
        if (completion) completion(nil, DY778AIMessageError(400, @"请检查 API Key、接口地址、模型和消息内容")); return;
    }
    NSString *system = [NSString stringWithFormat:@"%@\n你只收到当前这一条新私信，没有聊天历史。不要猜测用户的身份信息。不要索要或复述密码、验证码、银行卡等敏感信息，不要替用户承诺转账、借款、见面或其他重大决定。遇到垃圾、诈骗、索要验证码/密码、转账请求或无法安全回答的内容，只输出 SKIP。不要解释规则，不要添加引号。", cleanStyle];
    NSDictionary *body = @{@"model":cleanModel, @"temperature":@0.6,
        @"messages":@[@{@"role":@"system", @"content":system}, @{@"role":@"user", @"content":text}]};
    NSData *data = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    if (!data || data.length > 8192) { completion(nil, DY778AIMessageError(400, @"请求内容无效")); return; }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlText]
        cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20];
    request.HTTPMethod = @"POST"; request.HTTPBody = data;
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [request setValue:[@"Bearer " stringByAppendingString:cleanKey] forHTTPHeaderField:@"Authorization"];
    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *responseData, NSURLResponse *response, NSError *networkError) {
        NSError *error = nil; NSString *reply = nil;
        if (networkError) error = DY778AIMessageError(networkError.code, @"AI 服务连接失败");
        else if (![response isKindOfClass:NSHTTPURLResponse.class] || ((NSHTTPURLResponse *)response).statusCode < 200 || ((NSHTTPURLResponse *)response).statusCode >= 300)
            error = DY778AIMessageError(((NSHTTPURLResponse *)response).statusCode, @"AI 服务返回错误，请检查服务地址、模型和 API Key");
        else {
            id json = responseData.length <= 256 * 1024 ? [NSJSONSerialization JSONObjectWithData:responseData options:NSJSONReadingFragmentsAllowed error:nil] : nil;
            id choices = [json isKindOfClass:NSDictionary.class] ? json[@"choices"] : nil;
            id first = [choices isKindOfClass:NSArray.class] && [choices count] ? choices[0] : nil;
            id message = [first isKindOfClass:NSDictionary.class] ? first[@"message"] : nil;
            id content = [message isKindOfClass:NSDictionary.class] ? message[@"content"] : nil;
            if ([content isKindOfClass:NSString.class]) reply = [content stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (!reply.length || reply.length > 500) error = DY778AIMessageError(502, @"AI 未返回 1–500 字的文字回复");
            if ([reply caseInsensitiveCompare:@"SKIP"] == NSOrderedSame) reply = nil;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![account isEqual:DY778CurrentAccountID()] || !DKLicenseIsAuthorized()) { completion(nil, DY778AIMessageError(401, @"账号已切换，已取消自动回复")); return; }
            completion(reply, error);
        });
    }];
    [task resume];
}

static NSString *DY778AIMessageToday(void) {
    NSDateFormatter *formatter = [NSDateFormatter new]; formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone = NSTimeZone.localTimeZone; formatter.dateFormat = @"yyyyMMdd";
    return [formatter stringFromDate:NSDate.date] ?: @"";
}
static NSString *DY778AIMessageDedupeKey(NSString *cid, NSString *messageID) {
    if (!cid.length || !messageID.length) return nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:@[cid, messageID] options:0 error:nil];
    return [data base64EncodedStringWithOptions:0];
}
static NSMutableSet<NSString *> *DY778AIMessageInFlight(void) {
    static NSMutableSet *inFlight; static dispatch_once_t once;
    dispatch_once(&once, ^{ inFlight = [NSMutableSet set]; }); return inFlight;
}
static BOOL DY778AIMessageReserve(NSString *account, NSString *peer, NSString *messageID, NSString *cid, NSString **dedupeOut) {
    NSString *key = DY778AIMessageDedupeKey(cid, messageID); if (!key) return NO;
    NSMutableDictionary *allSeen = [DY778AIMessageDictionary([DY778Preferences() objectForKey:@"ai.message.seen"]) mutableCopy];
    NSMutableDictionary *seen = [DY778AIMessageDictionary(allSeen[account]) mutableCopy]; if (seen[key]) return NO;
    NSMutableDictionary *allDaily = [DY778AIMessageDictionary([DY778Preferences() objectForKey:@"ai.message.daily"]) mutableCopy];
    NSMutableDictionary *daily = [DY778AIMessageDictionary(allDaily[account]) mutableCopy];
    NSDictionary *old = DY778AIMessageDictionary(daily[peer]); NSString *today = DY778AIMessageToday();
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSTimeInterval seenCutoff = now - (7.0 * 24.0 * 60.0 * 60.0);
    for (NSString *seenKey in [seen allKeys]) {
        if ([seen[seenKey] doubleValue] < seenCutoff) [seen removeObjectForKey:seenKey];
    }
    for (NSString *peerKey in [daily allKeys]) {
        NSDictionary *record = DY778AIMessageDictionary(daily[peerKey]);
        if (![record[@"day"] isEqual:today]) [daily removeObjectForKey:peerKey];
    }
    NSUInteger count = [old[@"day"] isEqual:today] ? [old[@"count"] unsignedIntegerValue] : 0;
    NSTimeInterval last = [old[@"day"] isEqual:today] ? [old[@"last"] doubleValue] : 0;
    unsigned cappedCount = count > UINT_MAX ? UINT_MAX : (unsigned)count;
    if (!DY778AIMessageRateAllows(cappedCount, now-last)) return NO;
    seen[key] = @(now); daily[peer] = @{@"day":today, @"count":@(count+1), @"last":@(now)};
    allSeen[account] = seen; allDaily[account] = daily;
    [DY778Preferences() setObject:allSeen forKey:@"ai.message.seen"];
    [DY778Preferences() setObject:allDaily forKey:@"ai.message.daily"];
    if (dedupeOut) *dedupeOut = key;
    return YES;
}
static NSString *DY778AIMessageBody(id value) {
    if ([value isKindOfClass:NSString.class]) {
        if ([value length] > 8192) return nil;
        value = [NSJSONSerialization JSONObjectWithData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    }
    if (![value isKindOfClass:NSDictionary.class]) return nil;
    id text = value[@"text"];
    if (![text isKindOfClass:NSString.class]) return nil;
    NSString *clean = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return clean.length && clean.length <= 1500 ? clean : nil;
}
static BOOL DY778AIMessageContainsHighRiskText(NSString *text) {
    if (![text isKindOfClass:NSString.class] || !text.length) return NO;
    NSString *folded = text.lowercaseString;
    NSArray<NSString *> *terms = @[
        @"验证码", @"校验码", @"动态码", @"短信码", @"密码", @"银行卡", @"信用卡",
        @"转账", @"转帐", @"借款", @"借钱", @"私钥", @"助记词", @"seed phrase",
        @"verification code", @"one-time code", @"password", @"bank account", @"credit card",
        @"send money", @"wire transfer", @"gift card"
    ];
    for (NSString *term in terms) if ([folded containsString:term]) return YES;
    return NO;
}
void DY778AIMessageHandleIncoming(id message) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DY778AIMessageHandleIncoming(message); }); return; }
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *account = DY778CurrentAccountID(); NSDictionary *config = DY778AIMessageConfig(account);
    if (!account.length || !DKLicenseIsAuthorized()) return;
    NSString *key = DY778AIMessageAPIKey(account), *model = config[@"model"], *endpoint = config[@"endpoint"];
    NSString *cid = DY778Identifier(DY778Read(message, @"belongingConversationIdentifier")) ?: DY778Identifier(DY778Read(message, @"conversationID"));
    if (!cid.length) return;
    char peerBuffer[33] = {0};
    if (!DY778SparkSingleChatPeer(cid.UTF8String, account.UTF8String, peerBuffer, sizeof(peerBuffer))) return;
    NSString *peer = [NSString stringWithUTF8String:peerBuffer];
    NSString *from = DY778Identifier(DY778Read(message, @"sender")) ?: DY778Identifier(DY778Read(message, @"fromUid"));
    BOOL incomingPeer = peer.length && ![peer isEqual:account] && [from isEqual:peer];
    NSString *identifier = DY778Identifier(DY778Read(message, @"identifier")) ?: DY778Identifier(DY778Read(message, @"messageID"));
    NSNumber *type = DY778Read(message, @"messageType");
    // The version-specific native text type is learned from a real user send.
    NSString *versionKey = [NSString stringWithFormat:@"spark.auto.textTypes.%@.%@", NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"", NSBundle.mainBundle.infoDictionary[@"CFBundleVersion"] ?: @""];
    NSNumber *learned = DY778AIMessageDictionary([DY778Preferences() objectForKey:versionKey])[account];
    BOOL singleChat = DY778SparkSingleChatBindingMatches(cid.UTF8String,account.UTF8String,account.UTF8String,peer.UTF8String);
    BOOL knownTextType = [type isKindOfClass:NSNumber.class] && learned && [type isEqual:learned];
    double timestamp = [DY778Read(message,@"createdAt") doubleValue];
    if (timestamp <= 0) timestamp = [DY778Read(message,@"serverCreatedAt") doubleValue];
    if (timestamp > 100000000000.0) timestamp /= 1000.0;
    double age = NSDate.date.timeIntervalSince1970 - timestamp;
    BOOL recent = timestamp > 0 && DY778AIMessageIsFresh(age);
    NSString *text = DY778AIMessageBody(DY778Read(message,@"content") ?: DY778Read(message,@"messageContentDict"));
    if (DY778AIMessageContainsHighRiskText(text)) return;
    BOOL eligible = DY778AIMessageShouldRespond([config[@"enabled"] boolValue],
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive, singleChat, incomingPeer,
        identifier.length > 0, knownTextType, recent, key.length > 0, model.length > 0);
    if (!eligible || !text.length) return;
    NSMutableSet *inFlight = DY778AIMessageInFlight();
    NSString *flightKey = DY778AIMessageDedupeKey(account,cid);
    if ([inFlight containsObject:flightKey]) return;
    if (!DY778AIMessageReserve(account,peer,identifier,cid,NULL)) return;
    [inFlight addObject:flightKey];
    NSString *capturedAccount = [account copy], *capturedCID = [cid copy];
    DY778AIMessageGenerateReply(account,text,config[@"style"],endpoint,model,key,^(NSString *reply,NSError *error) {
        [inFlight removeObject:flightKey];
        NSDictionary *liveConfig = DY778AIMessageConfig(capturedAccount);
        if (error || !reply.length || [reply caseInsensitiveCompare:@"SKIP"] == NSOrderedSame ||
            ![capturedAccount isEqual:DY778CurrentAccountID()] || !DKLicenseIsAuthorized() ||
            ![liveConfig[@"enabled"] boolValue] || ![liveConfig[@"endpoint"] isEqual:endpoint] ||
            ![liveConfig[@"model"] isEqual:model] || ![liveConfig[@"style"] isEqual:config[@"style"]] ||
            ![DY778AIMessageAPIKey(capturedAccount) isEqual:key]) return;
        DY778AutoSparkSendTextToConversation(capturedAccount,capturedCID,reply);
    });
}

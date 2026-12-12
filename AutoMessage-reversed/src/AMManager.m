// AMManager.m — 每日自动发送调度

#import "AMManager.h"
#import "AMInternal.h"

#define AM_KEY_CONFIGS   @"AutoMessageConfigs"
#define AM_KEY_SENT_TODAY @"AutoMessageTodaySent"
#define AM_KEY_SENT_DATE  @"AutoMessageTodayDate"
#define AM_KEY_ENABLED    @"autoMessageEnabled"
#define AM_KEY_NO_SEND    @"AutoMessageNoSendTime"

static AMManager *gShared = nil;

@implementation AMManager {
    NSMutableArray *_configs;
    NSMutableDictionary *_sentToday;   // uid -> 时间戳字符串
    NSString *_lastDate;
    BOOL _processing;
}

+ (instancetype)shared
{
    if (!gShared) gShared = [[AMManager alloc] init];
    return gShared;
}

- (instancetype)init
{
    self = [super init];
    if (!self) return nil;
    _configs = [[NSMutableArray alloc] init];
    _sentToday = [[NSMutableDictionary alloc] init];
    [self loadConfigs];
    [self loadTodayCache];
    return self;
}

// ── 日期 ───────────────────────────────────────────────────────────
- (NSString *)getTodayDateString
{
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    [df setDateFormat:@"yyyy-MM-dd"];
    return [df stringFromDate:[NSDate date]];
}

- (NSString *)getCurrentTimestampString
{
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    [df setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
    return [df stringFromDate:[NSDate date]];
}

// ── 午夜结算窗口 ────────────────────────────────────────────────────
// 二进制 0x1a504 / 0x1a5b0：跨零点前后各留一段时间不发送，
// 避免"今天"的判定在服务端日期切换时错档。
- (BOOL)isInMidnightSettlePeriod
{
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    [df setDateFormat:@"HH"];
    NSInteger h = [[df stringFromDate:[NSDate date]] integerValue];
    [df setDateFormat:@"mm"];
    NSInteger m = [[df stringFromDate:[NSDate date]] integerValue];

    if (h == 23 && m >= 55) return YES;
    if (h == 0 && m <= 10)  return YES;
    return NO;
}

- (BOOL)isInNoSendTimePeriod
{
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSString *raw = [ud objectForKey:AM_KEY_NO_SEND];
    if (!raw || raw.length == 0) return NO;

    // 格式 "HH:mm-HH:mm"
    NSArray *parts = [raw componentsSeparatedByString:@"-"];
    if (parts.count != 2) return NO;
    NSArray *a = [[parts objectAtIndex:0] componentsSeparatedByString:@":"];
    NSArray *b = [[parts objectAtIndex:1] componentsSeparatedByString:@":"];
    if (a.count != 2 || b.count != 2) return NO;

    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    [df setDateFormat:@"HH"];
    NSInteger h = [[df stringFromDate:[NSDate date]] integerValue];
    [df setDateFormat:@"mm"];
    NSInteger m = [[df stringFromDate:[NSDate date]] integerValue];
    NSInteger now = h * 60 + m;
    NSInteger from = [[a objectAtIndex:0] integerValue] * 60 + [[a objectAtIndex:1] integerValue];
    NSInteger to   = [[b objectAtIndex:0] integerValue] * 60 + [[b objectAtIndex:1] integerValue];

    if (from <= to) return now >= from && now <= to;
    return now >= from || now <= to;   // 跨零点
}

// ── 调度 ───────────────────────────────────────────────────────────
- (void)am_scheduleAutoSendCheckWithRetry
{
    if (_processing) return;
    _processing = YES;

    dispatch_time_t when = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC));
    dispatch_after(when, dispatch_get_main_queue(), ^{
        [self checkAndSendTodayMessages];
        _processing = NO;
    });
}

- (void)checkAndSendTodayMessages
{
    if ([self isInMidnightSettlePeriod]) {
        AMLog(@"午夜结算窗口内，本次跳过，5 分钟后再试");
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(300.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [self checkAndSendTodayMessages];
        });
        return;
    }
    if ([self isInNoSendTimePeriod]) {
        AMLog(@"处于免打扰时段，跳过");
        return;
    }

    NSString *uid = AMCurrentUserId();
    if (!uid) { AMLog(@"取不到当前登录 uid，跳过本轮"); return; }

    unsigned long total = _configs.count, ok = 0;
    for (unsigned long i = 0; i < total; i++) {
        AMConfig *c = [_configs objectAtIndex:i];
        if (!c.enabled || !c.userId) continue;
        if ([self isSentTodayForUserId:c.userId]) continue;

        NSString *text = [self resolvedMessageForConfig:c];
        BOOL sent = NO;
        if (c.payloadMode != AMPayloadModeImage && text.length > 0) {
            sent = AMDeliverText(c.userId, text);
        }
        if (c.payloadMode != AMPayloadModeText && [c hasConfiguredImage]) {
            sent = AMDeliverImage(c.userId, c.imagePath) || sent;
        }
        if (sent) {
            [self markSentTodayForUserId:c.userId];
            c.sequence = c.sequence + 1;
            ok++;
        }
    }
    if (ok > 0) [self saveConfigs];
    AMLog(@"本轮自动消息完成 %lu/%lu", ok, total);
}

// ── 配置读写 ───────────────────────────────────────────────────────
- (NSArray *)allConfigs { return _configs; }

- (void)loadConfigs
{
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSArray *raw = [ud arrayForKey:AM_KEY_CONFIGS];
    [_configs removeAllObjects];
    for (unsigned long i = 0; i < raw.count; i++) {
        id item = [raw objectAtIndex:i];
        if (![item isKindOfClass:(Class)objc_getClass("NSDictionary")]) continue;
        AMConfig *c = [AMConfig fromDictionary:item];
        if (c) [_configs addObject:c];
    }
    AMLog(@"读取配置 %lu 条", (unsigned long)_configs.count);
}

- (void)saveConfigs
{
    NSMutableArray *arr = [NSMutableArray arrayWithCapacity:_configs.count];
    for (unsigned long i = 0; i < _configs.count; i++) {
        [arr addObject:[[_configs objectAtIndex:i] toDictionary]];
    }
    [[NSUserDefaults standardUserDefaults] setObject:arr forKey:AM_KEY_CONFIGS];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)addConfig:(AMConfig *)c
{
    if (!c || !c.userId) return;
    for (unsigned long i = 0; i < _configs.count; i++) {
        AMConfig *e = [_configs objectAtIndex:i];
        if ([e.userId isEqualToString:c.userId]) { [_configs removeObjectAtIndex:i]; break; }
    }
    [_configs addObject:c];
    [self saveConfigs];
}

- (void)removeConfigForUserId:(NSString *)uid
{
    for (unsigned long i = 0; i < _configs.count; i++) {
        AMConfig *e = [_configs objectAtIndex:i];
        if ([e.userId isEqualToString:uid]) { [_configs removeObjectAtIndex:i]; break; }
    }
    [self saveConfigs];
}

// ── 今日缓存 ───────────────────────────────────────────────────────
- (void)loadTodayCache
{
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSDictionary *d = [ud dictionaryForKey:AM_KEY_SENT_TODAY];
    if (d) [_sentToday setDictionary:d];

    NSString *date = [ud objectForKey:AM_KEY_SENT_DATE];
    _lastDate = date;
    if (!date || ![date isEqualToString:[self getTodayDateString]]) {
        [self clearTodayCache];      // 跨天，缓存作废
    }
}

- (void)saveTodayCache
{
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setObject:_sentToday forKey:AM_KEY_SENT_TODAY];
    [ud setObject:[self getTodayDateString] forKey:AM_KEY_SENT_DATE];
    [ud synchronize];
}

- (BOOL)isSentTodayForUserId:(NSString *)uid
{
    if (!uid) return NO;
    NSString *date = [[NSUserDefaults standardUserDefaults] objectForKey:AM_KEY_SENT_DATE];
    if (!date || ![date isEqualToString:[self getTodayDateString]]) return NO;
    return [_sentToday objectForKey:uid] != nil;
}

- (void)markSentTodayForUserId:(NSString *)uid
{
    if (!uid) return;
    [_sentToday setObject:[self getCurrentTimestampString] forKey:uid];
    [self saveTodayCache];
}

- (void)clearTodayCache
{
    [_sentToday removeAllObjects];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:AM_KEY_SENT_TODAY];
    [[NSUserDefaults standardUserDefaults] setObject:[self getTodayDateString] forKey:AM_KEY_SENT_DATE];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

// ── 内容解析 ───────────────────────────────────────────────────────
- (NSString *)resolvedMessageForConfig:(AMConfig *)c
{
    return [self resolvedMessageForConfig:c forDate:[NSDate date]];
}

- (NSString *)resolvedMessageForConfig:(AMConfig *)c forDate:(NSDate *)date
{
    if (!c) return @"";
    NSInteger dv = c.dateValue;
    if (dv <= 0) dv = AMDaysSinceAnchor(c.anchorDate, date) + 1;
    return AMExpandPlaceholders(c.message ? c.message : @"", c, c.sequence, dv, date);
}

@end

// ── 发送通道 ───────────────────────────────────────────────────────
// 原版内部走 Douyin 的 TIMXSenderMessageTemplate / TIMXOSendMessage，
// 这里用同一套运行时对象，构造失败就落日志跳过，不硬崩。
BOOL AMDeliverText(NSString *uid, NSString *text)
{
    Class tplCls = AMClass("TIMXSenderMessageTemplate");
    if (!tplCls) {
        AMLog(@"找不到 TIMXSenderMessageTemplate，无法发送 uid=%@", uid);
        return NO;
    }
    id tpl = AMSend((id)tplCls, "new", nil, nil);
    if (!tpl) return NO;

    [tpl setValue:text forKey:@"content"];
    [tpl setValue:uid forKey:@"conversationId"];
    [tpl setValue:[NSNumber numberWithInt:1] forKey:@"messageType"];

    id ok = AMSend(tpl, "sendMessage", nil, nil);
    AMLog(@"发送文本 uid=%@ ok=%@ text=%@", uid, ok ? @"YES" : @"nil", text);
    return ok != nil;
}

BOOL AMDeliverImage(NSString *uid, NSString *path)
{
    Class tplCls = AMClass("TIMXSenderMessageTemplate");
    if (!tplCls) return NO;
    id tpl = AMSend((id)tplCls, "new", nil, nil);
    if (!tpl) return NO;

    [tpl setValue:path forKey:@"imagePath"];
    [tpl setValue:uid forKey:@"conversationId"];
    [tpl setValue:[NSNumber numberWithInt:2] forKey:@"messageType"];

    id ok = AMSend(tpl, "sendMessage", nil, nil);
    AMLog(@"发送图片 uid=%@ ok=%@ path=%@", uid, ok ? @"YES" : @"nil", path);
    return ok != nil;
}

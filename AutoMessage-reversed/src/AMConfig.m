// AMConfig.m — 配置模型 + 占位符引擎

#import "AMConfig.h"

@implementation AMConfig

+ (instancetype)fromDictionary:(NSDictionary *)dict
{
    AMConfig *c = [[AMConfig alloc] init];
    if (!c) return nil;
    c.userId      = [dict objectForKey:@"userId"];
    c.displayName = [dict objectForKey:@"displayName"];
    c.message     = [dict objectForKey:@"message"];
    c.imagePath   = [dict objectForKey:@"imagePath"];
    c.anchorDate  = [dict objectForKey:@"anchorDate"];

    NSNumber *en = [dict objectForKey:@"enabled"];
    c.enabled = en ? [en boolValue] : YES;
    NSNumber *pm = [dict objectForKey:@"payloadMode"];
    c.payloadMode = pm ? [pm intValue] : AMPayloadModeText;
    NSNumber *sq = [dict objectForKey:@"sequence"];
    c.sequence = sq ? [sq intValue] : 0;
    NSNumber *dv = [dict objectForKey:@"dateValue"];
    c.dateValue = dv ? [dv intValue] : 0;
    return c;
}

- (NSDictionary *)toDictionary
{
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithCapacity:8];
    if (self.userId)      [d setObject:self.userId forKey:@"userId"];
    if (self.displayName) [d setObject:self.displayName forKey:@"displayName"];
    if (self.message)     [d setObject:self.message forKey:@"message"];
    if (self.imagePath)   [d setObject:self.imagePath forKey:@"imagePath"];
    if (self.anchorDate)  [d setObject:self.anchorDate forKey:@"anchorDate"];
    [d setObject:[NSNumber numberWithBool:self.enabled] forKey:@"enabled"];
    [d setObject:[NSNumber numberWithInt:(int)self.payloadMode] forKey:@"payloadMode"];
    [d setObject:[NSNumber numberWithLongLong:self.sequence] forKey:@"sequence"];
    [d setObject:[NSNumber numberWithLongLong:self.dateValue] forKey:@"dateValue"];
    return d;
}

- (BOOL)hasValidTextTemplate
{
    if (!self.message) return NO;
    if (self.payloadMode == AMPayloadModeImage) return NO;
    return self.message.length > 0;
}

- (BOOL)hasConfiguredImage
{
    if (!self.imagePath || self.imagePath.length == 0) return NO;
    if (self.payloadMode == AMPayloadModeText) return NO;
    return [[NSFileManager defaultManager] fileExistsAtPath:self.imagePath];
}

@end

// ── 日期工具 ────────────────────────────────────────────────────────
static NSString *AMFormat(NSDate *date, NSString *fmt)
{
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    [df setDateFormat:fmt];
    return [df stringFromDate:date];
}

NSInteger AMDaysSinceAnchor(NSString *anchorYMD, NSDate *date)
{
    if (!anchorYMD || anchorYMD.length == 0 || !date) return 0;

    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    [df setDateFormat:@"yyyy-MM-dd"];
    NSDate *anchor = [df dateFromString:anchorYMD];
    if (!anchor) return 0;

    double delta = [date timeIntervalSince1970] - [anchor timeIntervalSince1970];
    NSInteger days = (NSInteger)(delta / 86400.0);
    return days < 0 ? 0 : days;
}

// ── {format:...} / {time:...} ───────────────────────────────────────
// 二进制里是正则 \{(?:format|time):([^}]+)\}（字符串 0xce368），
// 这里手写扫描等价逻辑，避免引 NSRegularExpression。
NSString *AMReplaceInlineFormats(NSString *tpl, NSDate *date)
{
    if (!tpl || tpl.length == 0) return tpl;

    NSMutableString *out = [NSMutableString string];
    NSMutableString *buf = [NSMutableString string];
    unsigned long n = tpl.length;

    for (unsigned long i = 0; i < n; i++) {
        unichar ch = [tpl characterAtIndex:i];
        if (ch != '{') {
            [buf appendFormat:@"%C", ch];
            continue;
        }
        // 找到匹配的 }
        NSInteger close = -1;
        for (unsigned long j = i + 1; j < n && j < i + 64; j++) {
            if ([tpl characterAtIndex:j] == '}') { close = (NSInteger)j; break; }
        }
        if (close < 0) { [buf appendFormat:@"%C", ch]; continue; }

        NSString *body = [tpl substringWithRange:(NSRange){ i + 1, (unsigned long)(close - i - 1) }];
        NSRange colon = { 0, 0 };
        BOOL isFmt = NO;

        if ([body hasPrefix:@"format:"])      { isFmt = YES; colon.location = 7; }
        else if ([body hasPrefix:@"time:"])   { isFmt = YES; colon.location = 5; }

        if (isFmt) {
            NSString *pattern = [body substringFromIndex:colon.location];
            [out appendString:buf];
            [buf setString:@""];
            [out appendString:AMFormat(date, pattern)];
        } else {
            [buf appendFormat:@"%C", ch];
        }
        i = (unsigned long)close;
    }
    [out appendString:buf];
    return out;
}

// ── 主替换 ─────────────────────────────────────────────────────────
NSString *AMExpandPlaceholders(NSString *tpl,
                               AMConfig *config,
                               NSInteger sequenceValue,
                               NSInteger dateValue,
                               NSDate *date)
{
    if (!tpl) return @"";
    if (!date) date = [NSDate date];

    NSString *s = AMReplaceInlineFormats(tpl, date);

    NSString *yyyy = AMFormat(date, @"yyyy");
    NSString *yy   = AMFormat(date, @"yy");
    NSString *MM   = AMFormat(date, @"MM");
    NSString *M    = AMFormat(date, @"M");
    NSString *dd   = AMFormat(date, @"dd");
    NSString *HH   = AMFormat(date, @"HH");
    NSString *H    = AMFormat(date, @"H");
    NSString *mm   = AMFormat(date, @"mm");
    NSString *ss   = AMFormat(date, @"ss");
    NSString *wk   = AMFormat(date, @"EEEE");
    NSString *dt   = [NSString stringWithFormat:@"%@-%@-%@ %@:%@:%@", yyyy, MM, dd, HH, mm, ss];
    NSString *dstr = [NSString stringWithFormat:@"%@-%@-%@", yyyy, MM, dd];

    NSString *seq  = [NSString stringWithFormat:@"%ld", (long)sequenceValue];
    NSString *dval = [NSString stringWithFormat:@"%ld", (long)dateValue];
    NSString *name = config.displayName ? config.displayName : (config.userId ? config.userId : @"");

    // 顺序有讲究：长 token 先替，避免 {N} 吃掉 {name}
    struct { const char *tok; NSString *val; } pairs[] = {
        { "datetime",  dt   },
        { "date",      dstr },
        { "日期",      dstr },
        { "weekday",   wk   },
        { "星期",      wk   },
        { "nickname",  name },
        { "username",  name },
        { "name",      name },
        { "备注",      name },
        { "yyyy",      yyyy },
        { "yy",        yy   },
        { "MM",        MM   },
        { "M",         M    },
        { "dd",        dd   },
        { "day",       dd   },
        { "HH",        HH   },
        { "H",         H    },
        { "mm",        mm   },
        { "min",       mm   },
        { "ss",        ss   },
        { "sec",       ss   },
        { "年",        yyyy },
        { "月",        MM   },
        { "日",        dd   },
        { "时",        HH   },
        { "分",        mm   },
        { "秒",        ss   },
        { "序号",      seq  },
        { "次数",      seq  },
        { "n",         seq  },
        { "N",         seq  },
        { "c",         seq  },
        { "d",         dval },
        { "D",         dd   },
    };

    for (unsigned long k = 0; k < sizeof(pairs) / sizeof(pairs[0]); k++) {
        NSString *pattern = [NSString stringWithFormat:@"{%s}", pairs[k].tok];
        s = [s stringByReplacingOccurrencesOfString:pattern withString:pairs[k].val];
    }
    return s;
}

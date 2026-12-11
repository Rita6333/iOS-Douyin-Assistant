#import "DY778AutoSparkTemplate.h"
#import <math.h>

static NSString *DY778TemplateName(NSDictionary *recipient) {
    for (NSString *key in @[@"remark", @"name", @"uid"]) {
        id value = recipient[key];
        if ([value isKindOfClass:NSString.class] && [[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] length]) return value;
    }
    return @"好友";
}

static NSString *DY778TemplateFormat(NSString *pattern, NSDate *date, NSCalendar *calendar) {
    if (!pattern.length || pattern.length > 64 || [pattern rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound ||
        [pattern rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound ||
        [pattern rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"{}"]].location != NSNotFound) return nil;
    // Unmatched pattern quotes are malformed; preserve the user's token instead of silently altering it.
    BOOL quoted = NO;
    for (NSUInteger index = 0; index < pattern.length; index++) {
        if ([pattern characterAtIndex:index] != '\'') continue;
        if (index + 1 < pattern.length && [pattern characterAtIndex:index + 1] == '\'') { index++; continue; }
        quoted = !quoted;
    }
    if (quoted) return nil;
    @try {
        NSDateFormatter *formatter = [NSDateFormatter new]; formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.calendar = calendar; formatter.timeZone = calendar.timeZone; formatter.dateFormat = pattern;
        return [formatter stringFromDate:date];
    } @catch (__unused NSException *error) { return nil; }
}

static NSString *DY778TemplateValue(NSString *token, NSDictionary *recipient, NSInteger sequence, NSDate *date,
                                   NSCalendar *calendar, NSDateComponents *parts) {
    if ([@[@"name", @"nickname", @"username", @"备注"] containsObject:token]) return DY778TemplateName(recipient);
    if ([@[@"n", @"N", @"c", @"序号", @"次数"] containsObject:token]) return [NSString stringWithFormat:@"%ld", (long)MAX((NSInteger)1, sequence)];
    if ([token isEqualToString:@"datetime"]) return DY778TemplateFormat(@"yyyy-MM-dd HH:mm:ss", date, calendar);
    if ([@[@"date", @"日期"] containsObject:token]) return DY778TemplateFormat(@"yyyy-MM-dd", date, calendar);
    if ([@[@"yyyy", @"年"] containsObject:token]) return [NSString stringWithFormat:@"%04ld", (long)parts.year];
    if ([token isEqualToString:@"yy"]) return [NSString stringWithFormat:@"%02ld", (long)(parts.year % 100)];
    if ([@[@"MM", @"月"] containsObject:token]) return [NSString stringWithFormat:@"%02ld", (long)parts.month];
    if ([token isEqualToString:@"M"]) return [NSString stringWithFormat:@"%ld", (long)parts.month];
    if ([@[@"day", @"dd", @"D", @"日"] containsObject:token]) return [NSString stringWithFormat:@"%02ld", (long)parts.day];
    if ([@[@"HH", @"时"] containsObject:token]) return [NSString stringWithFormat:@"%02ld", (long)parts.hour];
    if ([token isEqualToString:@"H"]) return [NSString stringWithFormat:@"%ld", (long)parts.hour];
    if ([@[@"min", @"mm", @"分"] containsObject:token]) return [NSString stringWithFormat:@"%02ld", (long)parts.minute];
    if ([@[@"sec", @"ss", @"秒"] containsObject:token]) return [NSString stringWithFormat:@"%02ld", (long)parts.second];
    if ([@[@"weekday", @"星期"] containsObject:token]) {
        NSArray *weekdays = @[@"星期日", @"星期一", @"星期二", @"星期三", @"星期四", @"星期五", @"星期六"];
        return parts.weekday >= 1 && parts.weekday <= 7 ? weekdays[parts.weekday - 1] : nil;
    }
    if ([token hasPrefix:@"format:"] || [token hasPrefix:@"time:"])
        return DY778TemplateFormat([token substringFromIndex:[token hasPrefix:@"format:"] ? 7 : 5], date, calendar);
    return nil;
}

NSString *DY778AutoSparkExpandTemplateInTimeZone(NSString *text, NSDictionary *recipient, NSInteger sequence, NSDate *now, NSTimeZone *zone) {
    if (![text isKindOfClass:NSString.class] || text.length > 500 || ![now isKindOfClass:NSDate.class] || !isfinite(now.timeIntervalSince1970)) return nil;
    if (![recipient isKindOfClass:NSDictionary.class]) recipient = @{};
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian]; calendar.timeZone = zone ?: NSTimeZone.localTimeZone;
    NSDateComponents *parts = [calendar components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay |
        NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond | NSCalendarUnitWeekday fromDate:now];
    NSMutableString *output = [NSMutableString stringWithCapacity:text.length];
    NSUInteger index = 0;
    while (index < text.length) {
        NSUInteger start = index;
        if ([text characterAtIndex:index] != '{') {
            do { index++; } while (index < text.length && [text characterAtIndex:index] != '{');
            [output appendString:[text substringWithRange:NSMakeRange(start, index - start)]];
        } else {
            NSUInteger depth = 1; BOOL nested = NO; index++;
            while (index < text.length && depth) {
                unichar character = [text characterAtIndex:index++];
                if (character == '{') { depth++; nested = YES; }
                else if (character == '}') depth--;
            }
            NSRange span = NSMakeRange(start, index - start);
            NSString *replacement = nil;
            if (!depth && !nested && span.length >= 2) {
                NSString *token = [text substringWithRange:NSMakeRange(start + 1, span.length - 2)];
                replacement = DY778TemplateValue(token, recipient, sequence, now, calendar, parts);
            }
            [output appendString:replacement ?: [text substringWithRange:span]];
        }
        if (output.length > 500) return nil;
    }
    return [[output stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] length] ? output : nil;
}

NSString *DY778AutoSparkExpandTemplate(NSString *text, NSDictionary *recipient, NSInteger sequence, NSDate *now) {
    return DY778AutoSparkExpandTemplateInTimeZone(text, recipient, sequence, now, NSTimeZone.localTimeZone);
}

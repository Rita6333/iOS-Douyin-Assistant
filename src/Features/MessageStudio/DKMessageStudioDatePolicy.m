#import "DKMessageStudioDatePolicy.h"
static NSCalendar *DKStudioCalendar(NSTimeZone *zone) {
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = zone ?: NSTimeZone.localTimeZone; return calendar;
}
NSDate *DKMessageStudioParseDate(NSString *text, NSTimeZone *zone) {
    if (![text isKindOfClass:NSString.class] || text.length != 10 || [text characterAtIndex:4] != '-' || [text characterAtIndex:7] != '-') return nil;
    for (NSUInteger i = 0; i < text.length; i++) {
        if (i == 4 || i == 7) continue;
        unichar value = [text characterAtIndex:i]; if (value < '0' || value > '9') return nil;
    }
    NSInteger year = [[text substringToIndex:4] integerValue], month = [[text substringWithRange:NSMakeRange(5, 2)] integerValue], day = [[text substringFromIndex:8] integerValue];
    if (year < 1 || month < 1 || month > 12 || day < 1 || day > 31) return nil;
    NSDateComponents *parts = [NSDateComponents new]; parts.year = year; parts.month = month; parts.day = day; parts.hour = 12;
    NSCalendar *calendar = DKStudioCalendar(zone); NSDate *date = [calendar dateFromComponents:parts];
    if (!date) return nil;
    NSDateComponents *check = [calendar components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:date];
    return check.year == year && check.month == month && check.day == day ? date : nil;
}
NSInteger DKMessageStudioCalendarDays(NSDate *from, NSDate *to, NSTimeZone *zone) {
    if (!from || !to) return 0;
    NSCalendar *calendar = DKStudioCalendar(zone);
    return [calendar components:NSCalendarUnitDay fromDate:[calendar startOfDayForDate:from] toDate:[calendar startOfDayForDate:to] options:0].day;
}
NSString *DKMessageStudioAnniversaryText(NSString *start, NSDate *now, NSTimeZone *zone) {
    NSDate *date = DKMessageStudioParseDate(start, zone); if (!date) return @"设置纪念日期";
    NSInteger elapsed = DKMessageStudioCalendarDays(date, now, zone);
    if (elapsed < 0) return [NSString stringWithFormat:@"还有 %ld 天开启", (long)-elapsed];
    return [NSString stringWithFormat:@"第 %ld 天", (long)(elapsed + 1)];
}
NSString *DKMessageStudioMeetingText(NSString *text, NSDate *now, NSTimeZone *zone) {
    NSDate *date = DKMessageStudioParseDate(text, zone); if (!date) return @"设置下次见面的日期";
    NSInteger remaining = DKMessageStudioCalendarDays(now, date, zone);
    if (remaining == 0) return @"今天见面";
    if (remaining < 0) return [NSString stringWithFormat:@"约定已过 %ld 天", (long)-remaining];
    return [NSString stringWithFormat:@"距离见面还有 %ld 天", (long)remaining];
}

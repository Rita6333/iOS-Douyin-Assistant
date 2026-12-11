#import "DY778AutoSparkTemplate.h"
#import <assert.h>
#import <stdio.h>
static NSTimeZone *fixtureTimeZone;

static void Equal(NSString *text, NSDictionary *recipient, NSInteger sequence, NSDate *now, NSString *expected) {
    NSString *actual = DY778AutoSparkExpandTemplateInTimeZone(text, recipient, sequence, now, fixtureTimeZone);
    if (![actual isEqualToString:expected]) fprintf(stderr, "Template %s expected %s; got %s (zone %s)\n",
        text.UTF8String, expected.UTF8String, actual.UTF8String, fixtureTimeZone.name.UTF8String);
    assert([actual isEqualToString:expected]);
}

int main(void) {
    @autoreleasepool {
        fixtureTimeZone = [NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
        NSDate *now;
        NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
        calendar.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
        NSDateComponents *components = [NSDateComponents new]; components.year = 2027; components.month = 1; components.day = 11;
        components.hour = 16; components.minute = 27; components.second = 8; now = [calendar dateFromComponents:components];
        NSDictionary *person = @{@"uid":@"123", @"name":@"昵称", @"remark":@"备注"};
        Equal(@"{name}/{nickname}/{username}/{备注}", person, 7, now, @"备注/备注/备注/备注");
        Equal(@"{name}", @{@"name":@"昵称", @"uid":@"123"}, 7, now, @"昵称");
        Equal(@"{name}", @{@"uid":@"123"}, 7, now, @"123");
        Equal(@"{name}", @{}, 7, now, @"好友");
        Equal(@"{n},{N},{c},{序号},{次数}", person, 7, now, @"7,7,7,7,7");
        Equal(@"{n}", person, 0, now, @"1");
        Equal(@"{date}|{datetime}|{日期}", person, 1, now, @"2027-01-11|2027-01-11 16:27:08|2027-01-11");
        Equal(@"{yyyy}/{MM}/{day} {HH}:{min}:{sec} {weekday}", person, 1, now, @"2027/01/11 16:27:08 星期一");
        Equal(@"{yyyy}{MM}{dd}{HH}{mm}{ss} {年}{月}{日}{时}{分}{秒} {星期}", person, 1, now, @"20270111162708 20270111162708 星期一");
        Equal(@"{yy}/{M}/{D} {H}", person, 1, now, @"27/1/11 16");
        Equal(@"{format:yyyy/MM/dd}|{time:HH:mm}|{format:MMMM EEEE}", person, 1, now, @"2027/01/11|16:27|January Monday");
        Equal(@"{missing}{}x}左{未闭合", person, 1, now, @"{missing}{}x}左{未闭合");
        Equal(@"{{name}} {outer{name}} {name}", person, 1, now, @"{{name}} {outer{name}} 备注");
        Equal(@"{name} {date}", @{@"name":@"好友{n}"}, 2, now, @"好友{n} 2027-01-11");
        Equal(@"email@example.com {year} @{name}", person, 1, now, @"email@example.com {year} @备注");
        Equal(@"{d} {format:} {format:yyyy'bad}", person, 1, now, @"{d} {format:} {format:yyyy'bad}");
        Equal(@"{format:'{name}'} {{n}}", person, 1, now, @"{format:'{name}'} {{n}}");
        NSString *longPattern = [@"{format:" stringByAppendingFormat:@"%@}", [@"y" stringByPaddingToLength:65 withString:@"y" startingAtIndex:0]];
        Equal(longPattern, person, 1, now, longPattern);
        NSString *fiveHundred = [@"a" stringByPaddingToLength:500 withString:@"a" startingAtIndex:0];
        Equal(fiveHundred, person, 1, now, fiveHundred);
        assert(!DY778AutoSparkExpandTemplate([fiveHundred stringByAppendingString:@"a"], person, 1, now));
        NSString *longName = [@"a" stringByPaddingToLength:500 withString:@"a" startingAtIndex:0];
        assert(!DY778AutoSparkExpandTemplate(@"{name}x", @{@"name":longName}, 1, now));
        assert(!DY778AutoSparkExpandTemplate(@" \n ", person, 1, now));
        assert(!DY778AutoSparkExpandTemplate(nil, person, 1, now));
        assert(!DY778AutoSparkExpandTemplate(@"text", person, 1, nil));
        components.year = 2026; components.month = 12; components.day = 31; components.hour = 23; components.minute = 59; components.second = 58;
        NSDate *yearEnd = [calendar dateFromComponents:components];
        Equal(@"{date} {datetime} {yy}", person, 1, yearEnd, @"2026-12-31 2026-12-31 23:59:58 26");
        Equal(@"{date} {weekday}", person, 1, [yearEnd dateByAddingTimeInterval:2], @"2027-01-01 星期五");
        fixtureTimeZone = [NSTimeZone timeZoneWithName:@"UTC"];
        Equal(@"{format:yyyy-MM-dd HH:mm}", person, 1, now, @"2027-01-11 08:27");
        NSDateFormatter *local = [NSDateFormatter new]; local.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        local.calendar = calendar; local.timeZone = NSTimeZone.localTimeZone; local.dateFormat = @"yyyy-MM-dd HH:mm:ss";
        assert([DY778AutoSparkExpandTemplate(@"{datetime}", person, 1, now) isEqual:[local stringFromDate:now]]);
        puts("Auto spark template tests passed");
    }
    return 0;
}

#import <Foundation/Foundation.h>
#import "DKMessageStudioDatePolicy.h"
#include <assert.h>
int main(void) {
    @autoreleasepool {
        NSTimeZone *zone = [NSTimeZone timeZoneWithName:@"America/Los_Angeles"];
        NSDate *beforeSpring = DKMessageStudioParseDate(@"2026-03-07", zone);
        NSDate *spring = DKMessageStudioParseDate(@"2026-03-08", zone), *afterSpring = DKMessageStudioParseDate(@"2026-03-09", zone);
        assert([spring timeIntervalSinceDate:beforeSpring] == 23 * 3600 && DKMessageStudioCalendarDays(beforeSpring, spring, zone) == 1);
        assert(spring && afterSpring && DKMessageStudioCalendarDays(spring, afterSpring, zone) == 1);
        NSDate *fall = DKMessageStudioParseDate(@"2026-10-31", zone), *afterFall = DKMessageStudioParseDate(@"2026-11-02", zone);
        assert([DKMessageStudioParseDate(@"2026-11-01",zone) timeIntervalSinceDate:fall] == 25 * 3600);
        assert(DKMessageStudioCalendarDays(fall,DKMessageStudioParseDate(@"2026-11-01",zone),zone) == 1);
        assert(DKMessageStudioCalendarDays(fall, afterFall, zone) == 2);
        assert([DKMessageStudioAnniversaryText(@"2026-03-08", spring, zone) isEqual:@"第 1 天"]);
        assert([DKMessageStudioAnniversaryText(@"2026-03-08", afterSpring, zone) isEqual:@"第 2 天"]);
        assert([DKMessageStudioAnniversaryText(@"2026-03-09", spring, zone) isEqual:@"还有 1 天开启"]);
        assert([DKMessageStudioMeetingText(@"2026-03-08", spring, zone) isEqual:@"今天见面"]);
        assert([DKMessageStudioMeetingText(@"2026-03-09", spring, zone) isEqual:@"距离见面还有 1 天"]);
        assert([DKMessageStudioMeetingText(@"2026-03-08", afterSpring, zone) isEqual:@"约定已过 1 天"]);
        assert(!DKMessageStudioParseDate(@"2026-02-29", zone) && DKMessageStudioParseDate(@"2024-02-29", zone));
        assert(!DKMessageStudioParseDate(@"2026-2-01", zone) && !DKMessageStudioParseDate(@"0000-01-01", zone));
        assert(!DKMessageStudioParseDate(@"2026-04-31", zone));
        NSDateComponents *morning = [NSDateComponents new]; morning.year = 2026; morning.month = 3; morning.day = 8; morning.hour = 0; morning.minute = 5;
        NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian]; calendar.timeZone = zone;
        assert([DKMessageStudioAnniversaryText(@"2026-03-08", [calendar dateFromComponents:morning], zone) isEqual:@"第 1 天"]);
        NSTimeZone *tokyo = [NSTimeZone timeZoneWithName:@"Asia/Tokyo"];
        assert(DKMessageStudioCalendarDays(DKMessageStudioParseDate(@"2025-12-31",tokyo),DKMessageStudioParseDate(@"2026-01-01",tokyo),tokyo) == 1);
        assert([DKMessageStudioMeetingText(@"", spring, zone) isEqual:@"设置下次见面的日期"]);
        puts("Message studio dates: DST calendar days, day-one, future start, meeting today/overdue and strict dates passed");
    }
    return 0;
}

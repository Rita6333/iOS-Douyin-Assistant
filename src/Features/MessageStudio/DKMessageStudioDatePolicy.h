#ifndef DKMessageStudioDatePolicy_h
#define DKMessageStudioDatePolicy_h
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
// Strict local calendar dates. Day arithmetic deliberately ignores elapsed seconds and DST.
NSDate *DKMessageStudioParseDate(NSString *text, NSTimeZone *zone);
NSInteger DKMessageStudioCalendarDays(NSDate *from, NSDate *to, NSTimeZone *zone);
NSString *DKMessageStudioAnniversaryText(NSString *start, NSDate *now, NSTimeZone *zone);
NSString *DKMessageStudioMeetingText(NSString *date, NSDate *now, NSTimeZone *zone);
#ifdef __cplusplus
}
#endif
#endif

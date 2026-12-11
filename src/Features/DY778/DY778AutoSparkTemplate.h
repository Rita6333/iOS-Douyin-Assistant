#ifndef DY778AutoSparkTemplate_h
#define DY778AutoSparkTemplate_h
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
// Single-pass expansion. Unknown/malformed/nested tokens remain literal. Returns nil for empty/overlong output.
NSString *DY778AutoSparkExpandTemplate(NSString *text, NSDictionary *recipient, NSInteger sequence, NSDate *now);
NSString *DY778AutoSparkExpandTemplateInTimeZone(NSString *text, NSDictionary *recipient, NSInteger sequence, NSDate *now, NSTimeZone *zone);
#ifdef __cplusplus
}
#endif
#endif

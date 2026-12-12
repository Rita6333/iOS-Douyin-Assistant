#ifndef DKCompanionIntegrity_h
#define DKCompanionIntegrity_h

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

NSString *DKCompanionSHA256(NSData *data);
BOOL DKCompanionMatchesSignedPayload(NSData *data, NSUInteger signatureOffset, NSUInteger maxSize,
                                     NSString *payloadSHA256);

#ifdef __cplusplus
}
#endif
#endif

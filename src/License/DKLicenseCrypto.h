#ifndef DKLicenseCrypto_h
#define DKLicenseCrypto_h
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
NSDictionary *DKLicenseVerifyReceipt(NSString *receipt, NSString *publicKey, NSString *device, NSString *nonce, NSError **error);
BOOL DKLicenseReceiptAllowsFeatures(NSDictionary *payload, NSTimeInterval now);
#ifdef __cplusplus
}
#endif
#endif

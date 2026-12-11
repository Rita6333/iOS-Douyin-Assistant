#ifndef DKRuntimeConfigPolicy_h
#define DKRuntimeConfigPolicy_h
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
// Returns an immutable, schema-checked payload only after its RSA signature, version,
// validity window and persisted revision/identity floor have all been checked.
NSDictionary *DKRuntimeConfigVerifyManifest(NSString *manifest, NSString *publicKey, NSString *version,
    NSTimeInterval now, NSNumber *highestRevision, NSString *highestIdentity, NSError **error);
NSString *DKRuntimeConfigManifestIdentity(NSString *manifest);
BOOL DKRuntimeConfigPayloadCurrent(NSDictionary *payload, NSString *version, NSTimeInterval now);
#ifdef __cplusplus
}
#endif
#endif

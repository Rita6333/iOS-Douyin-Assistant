#import <Foundation/Foundation.h>
#import "DKRuntimeConfigPolicy.h"
#include <assert.h>
static NSString *Read(NSString *root, NSString *name) { return [NSString stringWithContentsOfFile:[root stringByAppendingPathComponent:name] encoding:NSUTF8StringEncoding error:nil]; }
int main(int argc, const char **argv) {
    @autoreleasepool {
        assert(argc == 2); NSString *root = @(argv[1]), *key = Read(root, @"public-key.txt"), *valid = Read(root, @"valid.txt");
        double now = Read(root, @"now.txt").doubleValue;
        NSDictionary *payload = DKRuntimeConfigVerifyManifest(valid, key, @"0.8.18", now, nil, nil, nil);
        assert(payload && [payload[@"revision"] intValue] == 7);
        NSString *identity = DKRuntimeConfigManifestIdentity(valid);
        assert(identity.length == 64 && DKRuntimeConfigVerifyManifest(valid, key, @"0.8.18", now, @7, identity, nil));
        assert(!DKRuntimeConfigVerifyManifest(valid, key, @"0.8.18", now, @8, @"other", nil));
        assert(!DKRuntimeConfigVerifyManifest(Read(root, @"same_revision_changed.txt"), key, @"0.8.18", now, @7, identity, nil));
        assert(DKRuntimeConfigVerifyManifest(Read(root, @"higher.txt"), key, @"0.8.18", now, @7, identity, nil));
        assert(DKRuntimeConfigVerifyManifest(Read(root, @"empty.txt"), key, @"0.8.18", now, @7, identity, nil));
        assert(!DKRuntimeConfigVerifyManifest([valid stringByAppendingString:@"a"], key, @"0.8.18", now, nil, nil, nil));
        assert(!DKRuntimeConfigPayloadCurrent(payload, @"0.8.17", now));
        assert(!DKRuntimeConfigPayloadCurrent(payload, @"0.8.18", now + 86400));
        assert(!DKRuntimeConfigPayloadCurrent(payload, @"0.8.18", now - 151));
        for (NSString *name in @[@"incompatible", @"old_minimum", @"expired", @"future", @"long_life", @"extra_payload", @"wrong_product", @"revision_bool", @"revision_unsafe",
            @"extra_content", @"wrong_type", @"out_of_range", @"unknown_default", @"unknown_text", @"control_text", @"padded_text", @"long_text", @"many_tokens", @"long_token", @"empty_token", @"wrong_rules", @"reversed_version", @"invalid_version", @"wrong_prefix"])
            assert(!DKRuntimeConfigVerifyManifest(Read(root, [name stringByAppendingString:@".txt"]), key, @"0.8.18", now, nil, nil, nil));
        puts("Runtime config: real RSA signatures, strict schema, bounds, version, expiry and rollback identity passed");
    }
    return 0;
}

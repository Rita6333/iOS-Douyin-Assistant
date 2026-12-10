#import <Foundation/Foundation.h>
#import "DKLicenseCrypto.h"
#include <assert.h>
static NSString *Read(NSString *root, NSString *name) { return [NSString stringWithContentsOfFile:[root stringByAppendingPathComponent:name] encoding:NSUTF8StringEncoding error:nil]; }
int main(int argc, const char **argv) {
    @autoreleasepool {
        assert(argc == 2);
        NSString *root = @(argv[1]), *key = Read(root, @"public-key.txt");
        NSString *device = [@"" stringByPaddingToLength:64 withString:@"a" startingAtIndex:0];
        NSString *nonce = [@"" stringByPaddingToLength:64 withString:@"b" startingAtIndex:0];
        NSString *receipt = Read(root, @"valid.txt");
        NSDictionary *payload = DKLicenseVerifyReceipt(receipt, key, device, nonce, nil);
        assert(payload != nil);
        assert(DKLicenseReceiptAllowsFeatures(payload, 1800000000));
        assert(DKLicenseReceiptAllowsFeatures(payload, 1800000900));
        assert(!DKLicenseReceiptAllowsFeatures(payload, 1800086400));
        assert(!DKLicenseReceiptAllowsFeatures(payload, 1799999800));
        assert(!DKLicenseVerifyReceipt(receipt, key, @"other-device", nonce, nil));
        assert(!DKLicenseVerifyReceipt(receipt, key, device, @"old-nonce", nil));
        assert(!DKLicenseVerifyReceipt([receipt stringByAppendingString:@"A"], key, device, nonce, nil));
        for (NSString *name in @[@"wrong_product.txt", @"too_long.txt", @"invalid_schema.txt"])
            assert(!DKLicenseVerifyReceipt(Read(root, name), key, device, nonce, nil));
        NSDictionary *expired = DKLicenseVerifyReceipt(Read(root, @"expired.txt"), key, device, nonce, nil);
        assert(expired != nil && !DKLicenseReceiptAllowsFeatures(expired, 1800000000));
        puts("License crypto: Node signatures verified by Apple Security; device binding and offline card-expiry checks passed");
    }
    return 0;
}

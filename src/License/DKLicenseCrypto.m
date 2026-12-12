#import "DKLicenseCrypto.h"
#import <Security/Security.h>
#import <CoreFoundation/CoreFoundation.h>
#include <math.h>

static NSData *DKLicenseDecode(NSString *value) {
    if (!value.length || value.length % 4 == 1) return nil;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"];
    if ([value rangeOfCharacterFromSet:allowed.invertedSet].location != NSNotFound) return nil;
    NSMutableString *base = [[value stringByReplacingOccurrencesOfString:@"-" withString:@"+"] mutableCopy];
    [base replaceOccurrencesOfString:@"_" withString:@"/" options:0 range:NSMakeRange(0, base.length)];
    while (base.length % 4) [base appendString:@"="];
    return [[NSData alloc] initWithBase64EncodedString:base options:0];
}
static BOOL DKLicenseInteger(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID()
        && isfinite([value doubleValue]) && [value doubleValue] >= 0 && [value doubleValue] <= 253402300799.0
        && floor([value doubleValue]) == [value doubleValue];
}
static NSDictionary *DKLicenseReceiptFailure(NSError **error) {
    if (error) *error = [NSError errorWithDomain:@"DKLicense" code:1 userInfo:@{NSLocalizedDescriptionKey: @"授权凭证校验失败，请重新连接验证服务"}];
    return nil;
}

NSDictionary *DKLicenseVerifyReceipt(NSString *receipt, NSString *publicKey, NSString *device, NSString *nonce, NSError **error) {
    if (![receipt isKindOfClass:NSString.class] || receipt.length > 16384 || !publicKey.length || !device.length) return DKLicenseReceiptFailure(error);
    NSArray<NSString *> *parts = [receipt componentsSeparatedByString:@"."];
    if (parts.count != 3 || ![parts[0] isEqualToString:@"DK1"]) return DKLicenseReceiptFailure(error);
    NSData *message = [[NSString stringWithFormat:@"DK1.%@", parts[1]] dataUsingEncoding:NSUTF8StringEncoding];
    NSData *signature = DKLicenseDecode(parts[2]), *json = DKLicenseDecode(parts[1]);
    NSData *keyData = [[NSData alloc] initWithBase64EncodedString:publicKey options:0];
    if (!signature || !json || !keyData) return DKLicenseReceiptFailure(error);
    NSDictionary *attributes = @{(__bridge id)kSecAttrKeyType: (__bridge id)kSecAttrKeyTypeRSA,
        (__bridge id)kSecAttrKeyClass: (__bridge id)kSecAttrKeyClassPublic};
    SecKeyRef key = SecKeyCreateWithData((__bridge CFDataRef)keyData, (__bridge CFDictionaryRef)attributes, NULL);
    if (!key) return DKLicenseReceiptFailure(error);
    BOOL valid = SecKeyVerifySignature(key, kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA256,
        (__bridge CFDataRef)message, (__bridge CFDataRef)signature, NULL);
    CFRelease(key);
    if (!valid) return DKLicenseReceiptFailure(error);
    id payload = [NSJSONSerialization JSONObjectWithData:json options:0 error:nil];
    if (![payload isKindOfClass:NSDictionary.class]) return DKLicenseReceiptFailure(error);
    if (!DKLicenseInteger(payload[@"v"]) || [payload[@"v"] integerValue] != 1
        || ![payload[@"product"] isEqual:@"Douyin-Assistant"] || ![payload[@"device"] isEqual:device]
        || ![payload[@"status"] isKindOfClass:NSString.class]
        || ![@[@"active", @"invalid", @"disabled", @"expired", @"revoked", @"device_limit"] containsObject:payload[@"status"]]
        || ![payload[@"nonce"] isKindOfClass:NSString.class] || (nonce && ![payload[@"nonce"] isEqual:nonce])) return DKLicenseReceiptFailure(error);
    for (NSString *field in @[@"issued_at", @"valid_until", @"expires_at"]) if (!DKLicenseInteger(payload[field])) return DKLicenseReceiptFailure(error);
    for (NSString *field in @[@"plan", @"message", @"license_id", @"activation_id"])
        if (![payload[field] isKindOfClass:NSString.class] || [payload[field] length] > 300) return DKLicenseReceiptFailure(error);
    NSTimeInterval issued = [payload[@"issued_at"] doubleValue], until = [payload[@"valid_until"] doubleValue], expiry = [payload[@"expires_at"] doubleValue];
    if ([payload[@"status"] isEqual:@"active"] && (until <= issued || until - issued > 900 || (expiry && until > expiry))) return DKLicenseReceiptFailure(error);
    return payload;
}
BOOL DKLicenseReceiptAllowsFeatures(NSDictionary *payload, NSTimeInterval now) {
    if (![payload[@"status"] isEqual:@"active"] || !isfinite(now)) return NO;
    NSTimeInterval issued = [payload[@"issued_at"] doubleValue], expiry = [payload[@"expires_at"] doubleValue];
    // The signed receipt is bound to this device. Keep it usable offline for the
    // card's full term; valid_until remains a short online lease for older clients.
    return issued <= now + 120 && (!expiry || expiry > now);
}

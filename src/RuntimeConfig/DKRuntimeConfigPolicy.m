#import "DKRuntimeConfigPolicy.h"
#import <Security/Security.h>
#import <CommonCrypto/CommonDigest.h>
#import <CoreFoundation/CoreFoundation.h>
#include <math.h>

static BOOL DKConfigNumber(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID()
        && isfinite([value doubleValue]);
}
static BOOL DKConfigInteger(id value, double maximum) {
    return DKConfigNumber(value) && [value doubleValue] >= 0 && [value doubleValue] <= maximum &&
        floor([value doubleValue]) == [value doubleValue];
}
static BOOL DKConfigKeys(id object, NSArray *keys, BOOL exact) {
    if (![object isKindOfClass:NSDictionary.class] || (exact && [object count] != keys.count)) return NO;
    for (id key in object) if (![keys containsObject:key]) return NO;
    return YES;
}
static NSNumber *DKConfigVersion(id text) {
    if (![text isKindOfClass:NSString.class] || [text length] > 14) return nil;
    NSArray *parts = [text componentsSeparatedByString:@"."];
    if (parts.count != 3) return nil;
    long long result = 0;
    NSCharacterSet *digits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"];
    for (NSString *part in parts) {
        if (!part.length || part.length > 4 || (part.length > 1 && [part hasPrefix:@"0"]) ||
            [part rangeOfCharacterFromSet:digits.invertedSet].location != NSNotFound) return nil;
        result = result * 10000 + part.longLongValue;
    }
    return @(result);
}
static BOOL DKConfigText(id text, NSUInteger limit) {
    if (![text isKindOfClass:NSString.class] || ![text length] || [text length] > limit ||
        ![text isEqual:[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]]) return NO;
    NSMutableCharacterSet *invalid = [NSCharacterSet.controlCharacterSet mutableCopy];
    [invalid formUnionWithCharacterSet:NSCharacterSet.newlineCharacterSet];
    return [text rangeOfCharacterFromSet:invalid].location == NSNotFound;
}
static NSData *DKConfigDecode(NSString *text) {
    NSCharacterSet *alphabet = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"];
    if (!text.length || text.length % 4 == 1 || [text rangeOfCharacterFromSet:alphabet.invertedSet].location != NSNotFound) return nil;
    NSMutableString *base = [[text stringByReplacingOccurrencesOfString:@"-" withString:@"+"] mutableCopy];
    [base replaceOccurrencesOfString:@"_" withString:@"/" options:0 range:NSMakeRange(0, base.length)];
    while (base.length % 4) [base appendString:@"="];
    NSData *data = [[NSData alloc] initWithBase64EncodedString:base options:0];
    NSString *canonical = [[[data base64EncodedStringWithOptions:0] stringByReplacingOccurrencesOfString:@"+" withString:@"-"]
        stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    canonical = [canonical stringByReplacingOccurrencesOfString:@"=" withString:@""];
    return [canonical isEqual:text] ? data : nil;
}
NSString *DKRuntimeConfigManifestIdentity(NSString *manifest) {
    if (![manifest isKindOfClass:NSString.class] || !manifest.length || manifest.length > 12288) return nil;
    NSData *data = [manifest dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH]; CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *identity = [NSMutableString stringWithCapacity:64];
    for (NSUInteger index = 0; index < sizeof(digest); index++) [identity appendFormat:@"%02x", digest[index]];
    return identity;
}
BOOL DKRuntimeConfigPayloadCurrent(NSDictionary *payload, NSString *version, NSTimeInterval now) {
    if (![payload isKindOfClass:NSDictionary.class] || !isfinite(now)) return NO;
    NSNumber *current = DKConfigVersion(version), *minimum = DKConfigVersion(payload[@"min_version"]);
    id upper = payload[@"max_version"];
    NSNumber *maximum = [upper isEqual:@""] ? nil : DKConfigVersion(upper);
    if (!current || !minimum || minimum.longLongValue < DKConfigVersion(@"0.8.18").longLongValue || (![upper isEqual:@""] && !maximum) ||
        (maximum && minimum.longLongValue > maximum.longLongValue)) return NO;
    return current.longLongValue >= minimum.longLongValue && (!maximum || current.longLongValue <= maximum.longLongValue) &&
        DKConfigInteger(payload[@"issued_at"], 253402300799.0) && [payload[@"issued_at"] doubleValue] >= 1 &&
        DKConfigInteger(payload[@"expires_at"], 253402300799.0) &&
        [payload[@"issued_at"] doubleValue] <= now + 120 && [payload[@"expires_at"] doubleValue] > now &&
        [payload[@"expires_at"] doubleValue] > [payload[@"issued_at"] doubleValue] &&
        [payload[@"expires_at"] doubleValue] - [payload[@"issued_at"] doubleValue] <= 30 * 86400;
}
NSDictionary *DKRuntimeConfigVerifyManifest(NSString *manifest, NSString *publicKey, NSString *version,
    NSTimeInterval now, NSNumber *highestRevision, NSString *highestIdentity, NSError **error) {
    NSDictionary *(^fail)(void) = ^NSDictionary *{
        if (error) *error = [NSError errorWithDomain:@"DKRuntimeConfig" code:1
            userInfo:@{NSLocalizedDescriptionKey:@"配置签名、格式、版本或有效期校验失败"}];
        return nil;
    };
    if (![manifest isKindOfClass:NSString.class] || manifest.length > 12288 || ![publicKey isKindOfClass:NSString.class]) return fail();
    NSArray *parts = [manifest componentsSeparatedByString:@"."];
    if (parts.count != 3 || ![parts[0] isEqual:@"DKC1"]) return fail();
    NSData *json = DKConfigDecode(parts[1]), *signature = DKConfigDecode(parts[2]);
    NSData *keyData = [[NSData alloc] initWithBase64EncodedString:publicKey options:0];
    if (!json || !signature || !keyData || json.length > 9216) return fail();
    NSDictionary *attributes = @{(__bridge id)kSecAttrKeyType:(__bridge id)kSecAttrKeyTypeRSA,
        (__bridge id)kSecAttrKeyClass:(__bridge id)kSecAttrKeyClassPublic};
    SecKeyRef key = SecKeyCreateWithData((__bridge CFDataRef)keyData, (__bridge CFDictionaryRef)attributes, NULL);
    if (!key) return fail();
    NSData *message = [[@"DKC1." stringByAppendingString:parts[1]] dataUsingEncoding:NSUTF8StringEncoding];
    BOOL verified = SecKeyVerifySignature(key, kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA256,
        (__bridge CFDataRef)message, (__bridge CFDataRef)signature, NULL);
    CFRelease(key);
    if (!verified) return fail();
    id payload = [NSJSONSerialization JSONObjectWithData:json options:0 error:nil];
    NSArray *fields = @[@"v", @"product", @"revision", @"issued_at", @"expires_at", @"min_version", @"max_version", @"content"];
    if (!DKConfigKeys(payload, fields, YES) || !DKConfigInteger(payload[@"v"], 1) || [payload[@"v"] intValue] != 1 ||
        ![payload[@"product"] isEqual:@"Douyin-Assistant.config"] || !DKConfigInteger(payload[@"revision"], 9007199254740991.0) ||
        [payload[@"revision"] doubleValue] < 1 || !DKRuntimeConfigPayloadCurrent(payload, version, now)) return fail();
    id content = payload[@"content"];
    if (!DKConfigKeys(content, @[@"texts", @"defaults", @"rules"], YES)) return fail();
    NSData *contentData = [NSJSONSerialization dataWithJSONObject:content options:NSJSONWritingWithoutEscapingSlashes error:nil];
    if (!contentData || contentData.length > 6144) return fail();
    id texts = content[@"texts"], defaults = content[@"defaults"], rules = content[@"rules"];
    if (!DKConfigKeys(texts, @[@"quick_menu.title", @"quick_menu.subtitle", @"quick_menu.unavailable"], NO) ||
        !DKConfigKeys(rules, @[@"filter.keywords"], NO)) return fail();
    for (NSString *name in texts) if (!DKConfigText(texts[name], 80)) return fail();
    NSDictionary *ranges = @{@"quick_menu.dimmer":@[@0.40,@0.75], @"quick_menu.surface_dark":@[@0.85,@1.0],
        @"quick_menu.surface_light":@[@0.85,@1.0], @"comment.surface_regular":@[@0.65,@0.95], @"comment.surface_clear":@[@0.45,@0.85]};
    if (!DKConfigKeys(defaults, ranges.allKeys, NO)) return fail();
    for (NSString *name in defaults) {
        id value = defaults[name]; NSArray *range = ranges[name];
        if (!DKConfigNumber(value) || [value doubleValue] < [range[0] doubleValue] || [value doubleValue] > [range[1] doubleValue]) return fail();
    }
    id keywords = rules[@"filter.keywords"];
    if (keywords && (![keywords isKindOfClass:NSArray.class] || [keywords count] > 50)) return fail();
    for (id keyword in keywords) if (!DKConfigText(keyword, 40)) return fail();
    if (highestRevision && (!DKConfigInteger(highestRevision, 9007199254740991.0) ||
        [payload[@"revision"] doubleValue] < highestRevision.doubleValue)) return fail();
    if (highestRevision.doubleValue == [payload[@"revision"] doubleValue] &&
        ![DKRuntimeConfigManifestIdentity(manifest) isEqual:highestIdentity]) return fail();
    return payload;
}

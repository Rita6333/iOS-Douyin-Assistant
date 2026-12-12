#import "DY778AIMessage.h"
#import "DY778Core.h"
#import <Security/Security.h>

static NSString *DY778AIMessageKeychainService(void) {
    return [@"com.douyin-assistant.ai-message." stringByAppendingString:NSBundle.mainBundle.bundleIdentifier ?: @"Aweme"];
}
static NSString *DY778AIMessageKeychainAccount(NSString *account) {
    if (![account isKindOfClass:NSString.class] || !account.length || account.length > 256) return nil;
    return [@"account:" stringByAppendingString:account];
}
static NSMutableDictionary *DY778AIMessageKeychainQuery(NSString *account) {
    NSString *keyAccount = DY778AIMessageKeychainAccount(account); if (!keyAccount) return nil;
    return [@{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
              (__bridge id)kSecAttrService:DY778AIMessageKeychainService(),
              (__bridge id)kSecAttrAccount:keyAccount} mutableCopy];
}
NSString *DY778AIMessageAPIKey(NSString *account) {
    NSMutableDictionary *query = DY778AIMessageKeychainQuery(account); if (!query) return nil;
    query[(__bridge id)kSecReturnData] = @YES; query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef result = NULL; OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (status != errSecSuccess) return nil;
    NSData *data = CFBridgingRelease(result);
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}
BOOL DY778AIMessageSaveAPIKey(NSString *account, NSString *key, NSError **error) {
    NSMutableDictionary *query = DY778AIMessageKeychainQuery(account);
    NSString *clean = [key isKindOfClass:NSString.class] ? [key stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
    if (!query || clean.length > 4096) {
        if (error) *error = [NSError errorWithDomain:@"DY778AIMessageCredential" code:errSecParam userInfo:nil]; return NO;
    }
    if (!clean.length) {
        OSStatus removed = SecItemDelete((__bridge CFDictionaryRef)query);
        return removed == errSecSuccess || removed == errSecItemNotFound;
    }
    NSDictionary *update = @{(__bridge id)kSecValueData:[clean dataUsingEncoding:NSUTF8StringEncoding]};
    OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)update);
    if (status == errSecItemNotFound) {
        [query addEntriesFromDictionary:update];
        query[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
        status = SecItemAdd((__bridge CFDictionaryRef)query, NULL);
    }
    if (status == errSecSuccess) return YES;
    if (error) *error = [NSError errorWithDomain:@"DY778AIMessageCredential" code:status userInfo:nil];
    return NO;
}
void DY778AIMessageReset(void) {
    NSDictionary *query = @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
                            (__bridge id)kSecAttrService:DY778AIMessageKeychainService()};
    SecItemDelete((__bridge CFDictionaryRef)query);
    [DY778Preferences() removeObjectForKey:@"ai.message.configs"];
    [DY778Preferences() removeObjectForKey:@"ai.message.seen"];
    [DY778Preferences() removeObjectForKey:@"ai.message.daily"];
}

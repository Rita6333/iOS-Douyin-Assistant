#import "DKLicense.h"
#import "DKLicenseCrypto.h"
#import "DKLicenseConfig.h"
#import "DKLicenseTransport.h"
#import <UIKit/UIKit.h>
#import <Security/Security.h>
#import <CommonCrypto/CommonDigest.h>
#include <math.h>

NSNotificationName const DKLicenseChangedNotification = @"DKLicenseChangedNotification";
static NSMutableDictionary *gState;
static NSDictionary *gPayload;
static BOOL gBusy;
static NSString *gStatus;
static NSString *gLastVerificationResult;
static OSStatus gKeychainReadResult;
static BOOL gPersistent;
static BOOL gLaunchPromptScheduled, gLaunchPromptPresented;
static NSTimeInterval gAnchorServerTime, gAnchorUptime;
static NSString *DKKeychainService(void) { return [@"com.douyin-assistant.license." stringByAppendingString:NSBundle.mainBundle.bundleIdentifier ?: @"Aweme"]; }
static NSDictionary *DKKeychainQuery(void) {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: DKKeychainService(), (__bridge id)kSecAttrAccount: @"installation-v1"};
}
static BOOL DKLicenseSave(void) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:gState options:0 error:nil];
    if (!data) return NO;
    NSDictionary *update = @{(__bridge id)kSecValueData: data};
    OSStatus result = SecItemUpdate((__bridge CFDictionaryRef)DKKeychainQuery(), (__bridge CFDictionaryRef)update);
    if (result == errSecItemNotFound) {
        NSMutableDictionary *item = [DKKeychainQuery() mutableCopy];
        [item addEntriesFromDictionary:update];
        item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
        result = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
    }
    return result == errSecSuccess;
}
static NSString *DKRandomHex(NSUInteger length) {
    NSMutableData *data = [NSMutableData dataWithLength:length];
    if (SecRandomCopyBytes(kSecRandomDefault, length, data.mutableBytes) != errSecSuccess) return nil;
    const unsigned char *bytes = data.bytes; NSMutableString *text = [NSMutableString stringWithCapacity:length * 2];
    for (NSUInteger i = 0; i < length; i++) [text appendFormat:@"%02x", bytes[i]];
    return text;
}
static void DKLicenseLoad(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *query = [DKKeychainQuery() mutableCopy];
        query[(__bridge id)kSecReturnData] = @YES;
        CFTypeRef value = NULL;
        gKeychainReadResult = SecItemCopyMatching((__bridge CFDictionaryRef)query, &value);
        NSData *data = gKeychainReadResult == errSecSuccess ? CFBridgingRelease(value) : nil;
        id saved = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        gState = [saved isKindOfClass:NSDictionary.class] ? [saved mutableCopy] : [NSMutableDictionary dictionary];
        if (gKeychainReadResult != errSecSuccess && gKeychainReadResult != errSecItemNotFound) return;
        if ([gState[@"device"] isKindOfClass:NSString.class] && [gState[@"device"] length] == 64) {
            gPersistent = YES;
        } else {
            [gState removeAllObjects];
            NSString *random = DKRandomHex(32);
            if (random) gState[@"device"] = random;
            gPersistent = random && DKLicenseSave();
        }
        if (gPersistent) gPayload = DKLicenseVerifyReceipt(gState[@"receipt"], DK_LICENSE_PUBLIC_KEY, gState[@"device"], nil, nil);
    });
}
NSString *DKLicenseDeviceCode(void) { DKLicenseLoad(); @synchronized (gState) { return gState[@"device"] ?: @""; } }
NSString *DKLicenseCurrentCard(void) {
    DKLicenseLoad();
    @synchronized (gState) { return [gState[@"card"] isKindOfClass:NSString.class] ? gState[@"card"] : @""; }
}
static NSTimeInterval DKLicenseEffectiveTime(void) {
    NSTimeInterval wall = NSDate.date.timeIntervalSince1970;
    return gAnchorServerTime ? MAX(wall, gAnchorServerTime + MAX(0, NSProcessInfo.processInfo.systemUptime - gAnchorUptime)) : wall;
}
BOOL DKLicenseIsAuthorized(void) {
    DKLicenseLoad();
    @synchronized (gState) {
        if (!gPersistent || !gPayload) return NO;
        NSTimeInterval now = DKLicenseEffectiveTime();
        // A significant backwards clock change invalidates cached authorization across launches.
        if ([gState[@"last_seen"] doubleValue] > now + 120) return NO;
        return DKLicenseReceiptAllowsFeatures(gPayload, now);
    }
}
static BOOL DKLicenseHadValidLaunchReceipt(void) {
    static dispatch_once_t once; static BOOL enabled;
    dispatch_once(&once, ^{ enabled = DKLicenseIsAuthorized(); });
    return enabled;
}
bool DKLicenseFeaturesEnabledAtLaunch(void) {
    return DKLicenseHadValidLaunchReceipt() && DKLicenseIsAuthorized();
}
NSDictionary *DKLicenseDiagnostics(void) {
    BOOL launch = DKLicenseHadValidLaunchReceipt();
    @synchronized (gState) {
        BOOL authorized = DKLicenseIsAuthorized();
        NSString *receipt = @"missing";
        if (!gPersistent) receipt = @"keychain_unavailable";
        else if (gState[@"receipt"] && !gPayload) receipt = @"signature_or_format_invalid";
        else if (gPayload) {
            if (authorized) receipt = @"authorized";
            else if ([gState[@"last_seen"] doubleValue] > DKLicenseEffectiveTime() + 120) receipt = @"clock_rollback";
            else receipt = @"receipt_inactive_or_outside_term";
        }
        return @{@"launch_valid": @(launch), @"authorized": @(authorized),
            @"features_enabled": @(launch && authorized), @"receipt": receipt,
            @"keychain_read_status": @(gKeychainReadResult), @"verification": gLastVerificationResult ?: @"not_requested"};
    }
}
NSDictionary *DKLicenseCurrentPayload(void) { DKLicenseLoad(); @synchronized (gState) { return gPayload ?: @{}; } }
NSString *DKLicenseStatusText(void) {
    DKLicenseLoad();
    if (DKLicenseIsAuthorized()) return DKLicenseFeaturesEnabledAtLaunch() ? @"已激活" : @"激活成功 · 请重启抖音";
    @synchronized (gState) {
        if (!gPersistent) return (gKeychainReadResult == errSecSuccess || gKeychainReadResult == errSecItemNotFound)
            ? @"无法保存设备凭证" : @"无法读取设备凭证 · 请解锁设备后重启抖音";
        if (!DK_LICENSE_SERVER_URL.length || !DK_LICENSE_PUBLIC_KEY.length) return @"尚未配置验证服务";
        return gStatus ?: (gPayload || gState[@"receipt"] ? @"授权需联网复验" : @"未激活");
    }
}
static void DKLicenseNotify(void) { [NSNotificationCenter.defaultCenter postNotificationName:DKLicenseChangedNotification object:nil]; }
static void DKLicenseRequest(NSString *card, void (^completion)(BOOL, NSString *)) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKLicenseRequest(card, completion); }); return; }
    DKLicenseLoad();
    if (gBusy) { if (completion) completion(NO, @"正在验证，请稍候"); return; }
    if (!gPersistent || !DK_LICENSE_SERVER_URL.length || !DK_LICENSE_PUBLIC_KEY.length) { if (completion) completion(NO, DKLicenseStatusText()); return; }
    NSString *token;
    @synchronized (gState) { token = gState[@"token"]; }
    if (!card && ![token isKindOfClass:NSString.class]) { if (completion) completion(NO, @"请先输入卡密"); return; }
    NSString *nonce = DKRandomHex(32);
    if (!nonce) { if (completion) completion(NO, @"暂时无法创建验证请求"); return; }
    NSURL *url = [NSURL URLWithString:[DK_LICENSE_SERVER_URL stringByAppendingString:card ? @"/api/v1/activate" : @"/api/v1/verify"]];
    if (![url.scheme isEqual:@"https"]) { if (completion) completion(NO, @"验证服务必须使用 HTTPS"); return; }
    NSMutableDictionary *input = [@{@"device": DKLicenseDeviceCode(), @"nonce": nonce} mutableCopy];
    if (card) { input[@"card"] = [card stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; input[@"label"] = UIDevice.currentDevice.model; }
    gBusy = YES; gStatus = @"正在连接验证服务…"; DKLicenseNotify();
    DKLicensePostJSON(url, input, card ? nil : token, ^(NSData *data, NSInteger status, NSError *networkError) {
        dispatch_async(dispatch_get_main_queue(), ^{
            gBusy = NO;
            NSDictionary *body = data.length <= 32768 && data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            if (![body isKindOfClass:NSDictionary.class]) body = nil;
            NSError *error = nil;
            NSDictionary *payload = !networkError && status == 200 ? DKLicenseVerifyReceipt(body[@"receipt"], DK_LICENSE_PUBLIC_KEY, DKLicenseDeviceCode(), nonce, &error) : nil;
            BOOL success = NO;
            NSString *message;
            @synchronized (gState) {
                if (payload) {
                    BOOL active = [payload[@"status"] isEqual:@"active"];
                    if (active && card && (![body[@"activation_token"] isKindOfClass:NSString.class] || [body[@"activation_token"] length] != 43)) {
                        gLastVerificationResult = @"invalid_response";
                        message = @"激活凭证格式有误，请稍后重试";
                    } else {
                        gAnchorServerTime = [payload[@"issued_at"] doubleValue]; gAnchorUptime = NSProcessInfo.processInfo.systemUptime;
                        if (active) {
                            if (card) {
                                gState[@"token"] = body[@"activation_token"];
                                // Keep the successfully validated card in the existing device-only Keychain item.
                                gState[@"card"] = [card stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                            }
                            gState[@"receipt"] = body[@"receipt"]; gState[@"last_seen"] = @(DKLicenseEffectiveTime());
                            gPayload = payload;
                            success = DKLicenseSave() && DKLicenseIsAuthorized();
                            gLastVerificationResult = success ? @"verified" : @"verification_or_persistence_failed";
                            message = success ? (DKLicenseFeaturesEnabledAtLaunch() ? @"验证成功" : @"激活成功，请完全退出后重新打开抖音") : @"设备凭证保存失败或系统时间不正确，请重试";
                        } else {
                            // A failed replacement card must not destroy an existing valid license.
                            if (!card) { [gState removeObjectForKey:@"receipt"]; gPayload = nil; DKLicenseSave(); }
                            message = payload[@"message"];
                            gLastVerificationResult = @"not_active";
                        }
                    }
                } else {
                    gLastVerificationResult = networkError ? @"network_error" : status == 429 ? @"rate_limited" : @"invalid_response";
                    message = error.localizedDescription ?: (status == 429 ? @"验证过于频繁，请稍后重试" : @"无法连接验证服务，请检查网络后重试");
                }
                gStatus = message;
            }
            DKLicenseNotify(); if (completion) completion(success, message);
        });
    });
}
void DKLicenseActivate(NSString *card, void (^completion)(BOOL, NSString *)) { DKLicenseRequest(card, completion); }
void DKLicenseRefresh(void (^completion)(BOOL, NSString *)) { DKLicenseRequest(nil, completion); }
static UIViewController *DKLicenseTopController(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState != UISceneActivationStateForegroundActive) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (!window.isKeyWindow) continue;
            UIViewController *vc = window.rootViewController;
            while (YES) {
                if (vc.presentedViewController) vc = vc.presentedViewController;
                else if ([vc isKindOfClass:UINavigationController.class]) vc = ((UINavigationController *)vc).visibleViewController;
                else if ([vc isKindOfClass:UITabBarController.class]) vc = ((UITabBarController *)vc).selectedViewController;
                else return vc;
                if (!vc) return nil;
            }
        }
    }
    return nil;
}
static void DKLicenseTryPresentLaunchPrompt(NSUInteger remainingAttempts) {
    if (gLaunchPromptPresented || DKLicenseFeaturesEnabledAtLaunch()) {
        gLaunchPromptScheduled = NO;
        return;
    }
    UIViewController *host = UIApplication.sharedApplication.applicationState == UIApplicationStateActive ? DKLicenseTopController() : nil;
    if ([host isKindOfClass:UIAlertController.class]) {
        if ([((UIAlertController *)host).title isEqualToString:@"卡密验证"]) {
            gLaunchPromptPresented = YES;
            gLaunchPromptScheduled = NO;
            return;
        }
        if (remainingAttempts) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                DKLicenseTryPresentLaunchPrompt(remainingAttempts - 1);
            });
        } else {
            gLaunchPromptScheduled = NO;
        }
        return;
    }
    if (host && host.viewIfLoaded.window && !host.presentedViewController) {
        gLaunchPromptPresented = YES;
        gLaunchPromptScheduled = NO;
        DKLicensePresentActivationPrompt(host);
        return;
    }
    if (!remainingAttempts) { gLaunchPromptScheduled = NO; return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DKLicenseTryPresentLaunchPrompt(remainingAttempts - 1);
    });
}
void DKLicenseStart(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary *diagnostics = DKLicenseDiagnostics();
        NSLog(@"[DYKiller] license launch_valid=%@ authorized=%@ receipt=%@ keychain_read_status=%@",
            diagnostics[@"launch_valid"], diagnostics[@"authorized"], diagnostics[@"receipt"], diagnostics[@"keychain_read_status"]);
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                if (!gLaunchPromptPresented && !gLaunchPromptScheduled) {
                    gLaunchPromptScheduled = YES;
                    DKLicenseTryPresentLaunchPrompt(60);
                }
            }];
            [NSTimer scheduledTimerWithTimeInterval:30 repeats:YES block:^(__unused NSTimer *timer) {
                @synchronized (gState) { if (DKLicenseIsAuthorized()) { gState[@"last_seen"] = @(DKLicenseEffectiveTime()); DKLicenseSave(); } }
            }];
            if (!gLaunchPromptScheduled && !gLaunchPromptPresented) {
                gLaunchPromptScheduled = YES;
                DKLicenseTryPresentLaunchPrompt(60);
            }
        });
    });
}

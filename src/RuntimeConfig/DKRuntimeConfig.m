#import "DKRuntimeConfig.h"
#import "DKRuntimeConfigPolicy.h"
#import "DKLicense.h"
#import "DKLicenseConfig.h"
#import "DKLicenseTransport.h"
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#include <math.h>

#ifndef DK_VERSION
#define DK_VERSION @"0.8.18"
#endif

NSNotificationName const DKRuntimeConfigChangedNotification = @"DKRuntimeConfigChanged";
static NSUserDefaults *DKConfigPreferences;
static NSMutableDictionary *DKConfigRecord;
static NSDictionary *DKConfigPayload;
static NSString *DKConfigMessage;
static BOOL DKConfigPending, DKConfigLoaded, DKConfigStorageValid = YES;
static NSUInteger DKConfigGeneration;
static NSTimeInterval DKConfigLastRequest, DKConfigLastFailure, DKConfigLastSuccess;
static NSTimeInterval DKConfigClockAnchor, DKConfigUptimeAnchor;
static NSTimer *DKConfigTimer;
static BOOL DKConfigLastUsable;
static BOOL DKConfigUsableLocked(void);

static NSObject *DKConfigLock(void) { static NSObject *lock; static dispatch_once_t once; dispatch_once(&once, ^{ lock = [NSObject new]; }); return lock; }
static NSTimeInterval DKConfigWall(void) { return NSDate.date.timeIntervalSince1970; }
static NSTimeInterval DKConfigUptime(void) { return NSProcessInfo.processInfo.systemUptime; }
static BOOL DKConfigStoredNumber(id value, double maximum) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() &&
        isfinite([value doubleValue]) && [value doubleValue] >= 0 && [value doubleValue] <= maximum && floor([value doubleValue]) == [value doubleValue];
}
static BOOL DKConfigRecordValid(id saved) {
    if (![saved isKindOfClass:NSDictionary.class] || [saved count] > 6 ||
        !DKConfigStoredNumber(saved[@"lastSeen"], 253402300799.0)) return NO;
    for (NSString *key in saved) if (![@[@"revision", @"identity", @"lastSeen", @"manifest", @"updatedAt", @"checkedAt"] containsObject:key]) return NO;
    if (saved[@"revision"] || saved[@"identity"] || saved[@"manifest"]) {
        if (!DKConfigStoredNumber(saved[@"revision"], 9007199254740991.0) || [saved[@"revision"] doubleValue] < 1 ||
            ![saved[@"identity"] isKindOfClass:NSString.class] || [saved[@"identity"] length] != 64 ||
            [saved[@"identity"] rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet].location != NSNotFound) return NO;
    }
    for (NSString *key in @[@"updatedAt", @"checkedAt"]) if (saved[key] && !DKConfigStoredNumber(saved[key], 253402300799.0)) return NO;
    return !saved[@"manifest"] || ([saved[@"manifest"] isKindOfClass:NSString.class] && [saved[@"manifest"] length] <= 12288);
}
static NSString *DKConfigCachePath(void) {
    NSString *library = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject;
    return [[library stringByAppendingPathComponent:@"Application Support/DouyinAssistantRuntimeConfig"] stringByAppendingPathComponent:@"signed-cache-v1.plist"];
}
static void DKConfigExcludeBackup(NSString *path) {
    if (path.length) [[NSURL fileURLWithPath:path] setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
}
static void DKConfigExcludeFilesFromBackup(void) {
    DKConfigExcludeBackup(DKConfigCachePath().stringByDeletingLastPathComponent);
    NSString *library = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject;
    DKConfigExcludeBackup([library stringByAppendingPathComponent:@"Preferences/com.douyin-assistant.runtime-config.plist"]);
}
static BOOL DKConfigSave(NSDictionary *record) {
    NSString *path = DKConfigCachePath();
    if (!path.length) return NO;
    if (![NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:record format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    BOOL saved = data && [data writeToFile:path options:NSDataWritingAtomic error:nil];
    if (saved) DKConfigExcludeFilesFromBackup();
    return saved;
}
static void DKConfigNotify(void) {
    @synchronized (DKConfigLock()) { if (DKConfigLoaded) DKConfigLastUsable = DKConfigUsableLocked(); }
    dispatch_async(dispatch_get_main_queue(), ^{ [NSNotificationCenter.defaultCenter postNotificationName:DKRuntimeConfigChangedNotification object:nil]; });
}
static BOOL DKConfigClockValidLocked(void) {
    NSTimeInterval wall = DKConfigWall(), uptime = DKConfigUptime();
    double floor = [DKConfigRecord[@"lastSeen"] doubleValue];
    if (!isfinite(wall) || wall < floor - 120 || (DKConfigClockAnchor && wall < DKConfigClockAnchor + MAX(0, uptime - DKConfigUptimeAnchor) - 120)) return NO;
    // Advance the monotonic wall anchor when the clock moves forward, too.
    if (!DKConfigClockAnchor || wall > DKConfigClockAnchor + MAX(0, uptime - DKConfigUptimeAnchor)) {
        DKConfigClockAnchor = wall; DKConfigUptimeAnchor = uptime;
    }
    return YES;
}
static BOOL DKConfigUsableLocked(void) {
    return DKConfigStorageValid && [DKConfigPreferences boolForKey:@"enabled"] && DKLicenseIsAuthorized() &&
        DKConfigClockValidLocked() && DKRuntimeConfigPayloadCurrent(DKConfigPayload, DK_VERSION, DKConfigWall());
}
static void DKConfigLoadLocked(void) {
    if (DKConfigLoaded) return;
    DKConfigLoaded = YES;
    DKConfigPreferences = [[NSUserDefaults alloc] initWithSuiteName:@"com.douyin-assistant.runtime-config"];
    DKConfigExcludeFilesFromBackup();
    DKConfigRecord = [NSMutableDictionary dictionary];
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:DKConfigCachePath() error:nil];
    if ([attributes fileSize] > 24576) { DKConfigStorageValid = NO; DKConfigMessage = @"本地配置记录损坏，已使用内置配置"; return; }
    NSData *data = [NSData dataWithContentsOfFile:DKConfigCachePath()];
    if (attributes && !data) { DKConfigStorageValid = NO; DKConfigMessage = @"本地配置无法读取，已使用内置配置"; return; }
    if (data) {
        id saved = data.length <= 24576 ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:nil] : nil;
        if (!DKConfigRecordValid(saved)) {
            DKConfigStorageValid = NO; DKConfigMessage = @"本地配置记录损坏，已使用内置配置"; return;
        }
        DKConfigRecord = [saved mutableCopy];
    }
    DKConfigClockAnchor = DKConfigWall(); DKConfigUptimeAnchor = DKConfigUptime();
    if (!DKConfigClockValidLocked()) { DKConfigMessage = @"系统时间已回拨，已使用内置配置"; return; }
    NSString *manifest = DKConfigRecord[@"manifest"];
    if (manifest) DKConfigPayload = DKRuntimeConfigVerifyManifest(manifest, DK_LICENSE_PUBLIC_KEY, DK_VERSION,
        DKConfigWall(), DKConfigRecord[@"revision"], DKConfigRecord[@"identity"], nil);
    DKConfigLastSuccess = [DKConfigRecord[@"checkedAt"] doubleValue] > 0 ? DKConfigUptime() - MAX(0, DKConfigWall() - [DKConfigRecord[@"checkedAt"] doubleValue]) : 0;
    DKConfigMessage = DKConfigPayload ? @"已载入已验证的缓存配置" : @"正在使用内置配置";
}
static void DKConfigComplete(void (^completion)(BOOL, NSString *), BOOL success, NSString *message) {
    if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(success, message); });
}
static void DKConfigInvalidateAuthorization(void) {
    @synchronized (DKConfigLock()) {
        if (!DKLicenseIsAuthorized()) { ++DKConfigGeneration; DKConfigPending = NO; DKConfigMessage = @"授权无效，正在使用内置配置"; }
    }
}
static void DKConfigFetch(BOOL manual, void (^completion)(BOOL, NSString *)) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKConfigFetch(manual, completion); }); return; }
    __block NSUInteger generation = 0;
    NSString *reason = nil;
    @synchronized (DKConfigLock()) {
        DKConfigLoadLocked(); NSTimeInterval uptime = DKConfigUptime();
        if (![DKConfigPreferences boolForKey:@"enabled"]) reason = @"请先开启在线配置";
        else if (!DKLicenseIsAuthorized()) reason = @"授权有效后才可获取在线配置";
        else if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) reason = @"请回到前台后检查配置";
        else if (!DKConfigStorageValid) reason = @"本地配置记录损坏，已停止在线更新";
        else if (!DKConfigClockValidLocked()) reason = @"请校正系统时间后再试";
        else if (DKConfigPending) reason = @"正在检查配置";
        else if (DKConfigLastRequest && uptime - DKConfigLastRequest < 30) reason = @"请稍后再检查";
        else if (!manual && DKConfigLastFailure && uptime - DKConfigLastFailure < 15 * 60) reason = @"等待下次自动检查";
        else if (!manual && DKConfigLastSuccess && uptime - DKConfigLastSuccess < 6 * 3600) reason = @"配置已是最近检查的版本";
        else { DKConfigPending = YES; DKConfigLastRequest = uptime; generation = DKConfigGeneration; DKConfigMessage = @"正在检查配置"; }
    }
    if (reason) { DKConfigComplete(completion, NO, reason); return; }
    DKConfigNotify();
    NSURL *url = [NSURL URLWithString:[DK_LICENSE_SERVER_URL stringByAppendingString:@"/api/v1/runtime-config"]];
    DKLicensePostJSON(url, @{@"version":DK_VERSION}, nil, ^(NSData *data, NSInteger status, NSError *error) {
        BOOL accepted = NO; NSString *message = nil;
        @synchronized (DKConfigLock()) {
            if (generation != DKConfigGeneration || ![DKConfigPreferences boolForKey:@"enabled"]) message = @"本次检查已取消";
            else {
                DKConfigPending = NO;
                id response = !error && status == 200 && data.length <= 20000 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
                BOOL validResponse = [response isKindOfClass:NSDictionary.class] && [response count] == 1 && response[@"manifest"];
                if (validResponse && response[@"manifest"] == NSNull.null && DKLicenseIsAuthorized() && DKConfigClockValidLocked()) {
                    NSMutableDictionary *record = [DKConfigRecord mutableCopy];
                    record[@"checkedAt"] = @(floor(DKConfigWall())); record[@"lastSeen"] = @(MAX([record[@"lastSeen"] doubleValue], floor(DKConfigWall())));
                    if (DKConfigSave(record)) { DKConfigRecord = record; accepted = YES; message = @"服务器暂无可用配置，继续使用当前配置"; }
                    else message = @"检查记录保存失败，继续使用当前配置";
                } else {
                    NSDictionary *payload = validResponse && DKLicenseIsAuthorized() && DKConfigClockValidLocked() ?
                        DKRuntimeConfigVerifyManifest(response[@"manifest"], DK_LICENSE_PUBLIC_KEY, DK_VERSION, DKConfigWall(),
                            DKConfigRecord[@"revision"], DKConfigRecord[@"identity"], nil) : nil;
                    if (payload) {
                        NSMutableDictionary *record = [DKConfigRecord mutableCopy];
                        record[@"manifest"] = response[@"manifest"]; record[@"revision"] = payload[@"revision"];
                        record[@"identity"] = DKRuntimeConfigManifestIdentity(response[@"manifest"]);
                        record[@"lastSeen"] = @(MAX([record[@"lastSeen"] doubleValue], floor(DKConfigWall())));
                        record[@"updatedAt"] = record[@"checkedAt"] = @(floor(DKConfigWall()));
                        if (DKConfigSave(record)) { DKConfigRecord = record; DKConfigPayload = payload; accepted = YES; message = @"在线配置已更新"; }
                        else message = @"配置保存失败，继续使用当前配置";
                    } else message = @"配置检查失败，继续使用当前配置";
                }
                if (accepted) { DKConfigLastSuccess = DKConfigUptime(); DKConfigLastFailure = 0; }
                else DKConfigLastFailure = DKConfigUptime();
                DKConfigMessage = message;
            }
        }
        DKConfigNotify(); DKConfigComplete(completion, accepted, message);
    });
}
BOOL DKRuntimeConfigEnabled(void) { @synchronized (DKConfigLock()) { DKConfigLoadLocked(); return [DKConfigPreferences boolForKey:@"enabled"]; } }
BOOL DKRuntimeConfigRulesEnabled(void) { @synchronized (DKConfigLock()) { DKConfigLoadLocked(); return [DKConfigPreferences boolForKey:@"rules"]; } }
void DKRuntimeConfigSetEnabled(BOOL enabled) {
    @synchronized (DKConfigLock()) {
        DKConfigLoadLocked(); [DKConfigPreferences setBool:enabled forKey:@"enabled"]; [DKConfigPreferences synchronize];
        DKConfigExcludeFilesFromBackup();
        ++DKConfigGeneration; DKConfigPending = NO; DKConfigMessage = enabled ? @"已允许在线配置" : @"已停用在线配置，正在使用内置配置";
    }
    DKConfigNotify(); if (enabled) DKConfigFetch(NO, nil);
}
void DKRuntimeConfigSetRulesEnabled(BOOL enabled) {
    @synchronized (DKConfigLock()) { DKConfigLoadLocked(); [DKConfigPreferences setBool:enabled forKey:@"rules"]; [DKConfigPreferences synchronize]; DKConfigExcludeFilesFromBackup(); }
    DKConfigNotify();
}
void DKRuntimeConfigRefresh(void (^completion)(BOOL, NSString *)) { DKConfigFetch(YES, completion); }
void DKRuntimeConfigRestoreBuiltin(void) {
    @synchronized (DKConfigLock()) {
        DKConfigLoadLocked(); ++DKConfigGeneration; DKConfigPending = NO;
        [DKConfigPreferences setBool:NO forKey:@"enabled"]; [DKConfigPreferences setBool:NO forKey:@"rules"]; [DKConfigPreferences synchronize];
        DKConfigLastSuccess = DKConfigLastFailure = 0;
        DKConfigExcludeFilesFromBackup();
        NSMutableDictionary *record = [DKConfigRecord mutableCopy]; [record removeObjectForKey:@"manifest"]; [record removeObjectForKey:@"updatedAt"];
        [record removeObjectForKey:@"checkedAt"];
        BOOL saved = !record.count || DKConfigSave(record);
        if (!saved) DKConfigStorageValid = NO; else DKConfigRecord = record;
        DKConfigPayload = nil;
        DKConfigMessage = saved ? @"已恢复内置配置，保留版本防回滚记录" : @"已停用在线配置，但缓存清理失败，在线更新已暂停";
    }
    DKConfigNotify();
}
NSDictionary *DKRuntimeConfigStatus(void) {
    @synchronized (DKConfigLock()) {
        DKConfigLoadLocked(); BOOL usable = DKConfigUsableLocked();
        NSMutableDictionary *status = [@{@"enabled":@([DKConfigPreferences boolForKey:@"enabled"]), @"rulesEnabled":@([DKConfigPreferences boolForKey:@"rules"]),
            @"pending":@(DKConfigPending), @"message":DKConfigMessage ?: @"正在使用内置配置"} mutableCopy];
        if (usable) { status[@"revision"] = DKConfigPayload[@"revision"]; status[@"expiresAt"] = DKConfigPayload[@"expires_at"]; }
        else if ([DKConfigPreferences boolForKey:@"enabled"] && DKConfigPayload) status[@"message"] = @"配置已过期或当前不可用，正在使用内置配置";
        if (DKConfigRecord[@"checkedAt"]) status[@"updatedAt"] = DKConfigRecord[@"checkedAt"];
        return [status copy];
    }
}
NSString *DKRuntimeConfigText(NSString *key, NSString *fallback) {
    @synchronized (DKConfigLock()) { DKConfigLoadLocked(); return key && DKConfigUsableLocked() ? DKConfigPayload[@"content"][@"texts"][key] ?: fallback : fallback; }
}
double DKRuntimeConfigNumber(NSString *key, double fallback) {
    @synchronized (DKConfigLock()) { DKConfigLoadLocked(); id value = key && DKConfigUsableLocked() ? DKConfigPayload[@"content"][@"defaults"][key] : nil; return value ? [value doubleValue] : fallback; }
}
NSArray<NSString *> *DKRuntimeConfigKeywords(void) {
    @synchronized (DKConfigLock()) { DKConfigLoadLocked(); return DKConfigUsableLocked() && [DKConfigPreferences boolForKey:@"rules"] ? DKConfigPayload[@"content"][@"rules"][@"filter.keywords"] ?: @[] : @[]; }
}
void DKRuntimeConfigStart(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKRuntimeConfigStart(); }); return; }
    @synchronized (DKConfigLock()) { DKConfigLoadLocked(); DKConfigLastUsable = DKConfigUsableLocked(); }
    static dispatch_once_t once; dispatch_once(&once, ^{
        for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification, DKLicenseChangedNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                if ([note.name isEqual:DKLicenseChangedNotification]) DKConfigInvalidateAuthorization();
                DKConfigNotify(); if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) DKConfigFetch(NO, nil);
            }];
        DKConfigTimer = [NSTimer scheduledTimerWithTimeInterval:60 repeats:YES block:^(__unused NSTimer *timer) {
            BOOL expired = NO;
            @synchronized (DKConfigLock()) {
                if (DKConfigStorageValid && DKConfigClockValidLocked() && DKConfigRecord.count) {
                    NSMutableDictionary *record = [DKConfigRecord mutableCopy]; record[@"lastSeen"] = @(MAX([record[@"lastSeen"] doubleValue], floor(DKConfigWall())));
                    if (DKConfigSave(record)) DKConfigRecord = record;
                    else { DKConfigStorageValid = NO; DKConfigMessage = @"配置记录保存失败，已使用内置配置并暂停在线更新"; }
                }
                BOOL usable = DKConfigUsableLocked(); expired = usable != DKConfigLastUsable; DKConfigLastUsable = usable;
            }
            if (expired) DKConfigNotify();
            if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) DKConfigFetch(NO, nil);
        }];
    });
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) DKConfigFetch(NO, nil);
}

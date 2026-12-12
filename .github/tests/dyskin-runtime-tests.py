#!/usr/bin/env python3
"""Exercise the real page bridge's runtime signatures and migration policy.

Run on macOS with Foundation. --emit-only PATH also supports iOS syntax checks.
The original device library is never loaded by this fixture.
"""
import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

SOURCE = Path(__file__).resolve().parents[2] / "src/Features/DySkinBridge/DKDySkinRuntime.m"


def function(source, name):
    start = source.rfind("\n", 0, source.index(name + "(")) + 1
    # Each selected helper is a standalone function with balanced braces.
    begin = source.index("{", source.index(name + "(", start))
    depth = 1
    end = begin + 1
    while depth:
        depth += (source[end] == "{") - (source[end] == "}")
        end += 1
    return source[start:end]


PREAMBLE = r'''
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <assert.h>
#include <string.h>
#include <stdio.h>
#include <unistd.h>
static id DKDySkinConfiguration;
static NSString *DKDySkinMigrationKey;
static NSString *DKDySkinChatMigrationKey;
static NSString *DKDySkinSuspensionKey;
static NSString *DKDySkinLoadStatus;
static BOOL DKDySkinApplyingLicense;
static BOOL DKFixtureThrowOnEnable;
static BOOL DKFixtureAuthorized = YES;
static BOOL DKLicenseIsAuthorized(void) { return DKFixtureAuthorized; }
static void DKDySkinNotify(void) {}

@interface _C7d3b1001 : NSObject
+ (instancetype)shared;
@property(nonatomic) BOOL enabled, profileGlassEnabled;
@property(nonatomic) NSInteger profileMode;
@property(nonatomic) BOOL inAppBannerGlassEnabled, chatGlassEnabled, chatMessageStyleEnabled;
@property(nonatomic) BOOL homeRailAutoCollapse, homeRailGlassEnabled, homeGlassEnabled;
@property(nonatomic) BOOL homeDockEnabled, floatingTabBarEnabled;
@property(nonatomic) signed char alternateBool;
- (NSInteger)integerValue;
- (void)setIntegerValue:(NSInteger)value;
@end
@implementation _C7d3b1001
@synthesize enabled = _enabled;
- (void)setEnabled:(BOOL)value {
    if (value && DKFixtureThrowOnEnable)
        @throw [NSException exceptionWithName:@"FixtureEnableFailure" reason:nil userInfo:nil];
    _enabled = value;
}
+ (instancetype)shared {
    static _C7d3b1001 *config;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ config = [self new]; });
    return config;
}
- (NSInteger)integerValue { return 123; }
- (void)setIntegerValue:(NSInteger)value { assert(!"incorrect ABI was invoked"); }
@end
@interface WrongSingleton : NSObject
+ (id)shared;
@end
@implementation WrongSingleton
+ (id)shared { return @42; }
@end
'''

RUNNER = r'''
int main(void) {
    @autoreleasepool {
        DKDySkinMigrationKey = [NSString stringWithFormat:@"bridge.fixture.%d", getpid()];
        DKDySkinChatMigrationKey = [DKDySkinMigrationKey stringByAppendingString:@".chat"];
        DKDySkinSuspensionKey = [DKDySkinMigrationKey stringByAppendingString:@".suspended"];
        NSUserDefaults *preferences = NSUserDefaults.standardUserDefaults;
        [preferences removeObjectForKey:DKDySkinMigrationKey];
        [preferences removeObjectForKey:DKDySkinChatMigrationKey];
        [preferences removeObjectForKey:DKDySkinSuspensionKey];
        @try {
            _C7d3b1001 *config = [_C7d3b1001 shared];
            assert(DKDySkinShared(@"_C7d3b1001") == config);
            assert(!DKDySkinShared(@"WrongSingleton"));
            assert(!DKDySkinShared(@"MissingNativePageConfiguration"));
            BOOL value = NO;
            assert(!DKDySkinReadBool(config, @"integerValue", &value));
            assert(!DKDySkinWriteBool(config, @"setIntegerValue:", YES));
            assert(!DKDySkinWriteBool(nil, @"setEnabled:", YES));
            assert(DKDySkinWriteBool(config, @"setAlternateBool:", YES));
            assert(DKDySkinReadBool(config, @"alternateBool", &value) && value);

            config.inAppBannerGlassEnabled = YES;
            config.chatGlassEnabled = config.chatMessageStyleEnabled = NO;
            config.homeRailAutoCollapse = config.homeRailGlassEnabled = config.homeGlassEnabled = YES;
            config.homeDockEnabled = config.floatingTabBarEnabled = YES;
            config.profileMode = 1;
            DKDySkinConfiguration = config;
            assert(DKDySkinMigrate());
            assert(config.enabled && config.profileGlassEnabled);
            assert(config.chatGlassEnabled && config.chatMessageStyleEnabled);
            assert(config.profileMode == 0);
            assert(!config.inAppBannerGlassEnabled);
            assert(!config.homeRailAutoCollapse && !config.homeRailGlassEnabled && !config.homeGlassEnabled);
            assert(!config.homeDockEnabled && !config.floatingTabBarEnabled);
            assert([preferences integerForKey:DKDySkinMigrationKey] == 1);
            assert([preferences integerForKey:DKDySkinChatMigrationKey] == 1);
            assert(DKDySkinChatGlassEnabled() && DKDySkinChatMessageStyleEnabled());
            config.enabled = NO;
            assert(DKDySkinChatGlassEnabled() && !DKDySkinChatMessageStyleEnabled());
            DKFixtureAuthorized = NO;
            assert(!DKDySkinChatGlassEnabled() && !DKDySkinChatMessageStyleEnabled());
            DKFixtureAuthorized = YES;

            // A user can disable the pages or opt into another original feature.
            // Re-entering the bridge must preserve both choices.
            config.enabled = NO; config.profileGlassEnabled = NO; config.homeGlassEnabled = YES;
            config.chatGlassEnabled = config.chatMessageStyleEnabled = NO;
            config.profileMode = 1;
            assert(DKDySkinMigrate());
            assert(!config.enabled && !config.profileGlassEnabled && config.homeGlassEnabled);
            assert(config.profileMode == 1);
            assert(!config.chatGlassEnabled && !config.chatMessageStyleEnabled);

            // Previously migrated page installs receive the formerly omitted chat
            // integration once, without changing page choices or profile layout.
            [preferences removeObjectForKey:DKDySkinChatMigrationKey];
            assert(DKDySkinMigrate());
            assert(config.chatGlassEnabled && config.chatMessageStyleEnabled);
            assert(!config.enabled && !config.profileGlassEnabled && config.homeGlassEnabled);
            assert(config.profileMode == 1);
            config.chatGlassEnabled = NO;
            assert(DKDySkinMigrate() && !config.chatGlassEnabled && config.chatMessageStyleEnabled);

            DKDySkinLoadStatus = @"loaded";
            assert([DKDySkinStatus() isEqual:@"页面装扮已关闭"]);
            config.chatGlassEnabled = YES;
            assert([DKDySkinStatus() isEqual:@"loaded"]);

            // Reset before first load must survive deferred library loading.
            DKDySkinConfiguration = nil;
            DKDySkinReset();
            assert([preferences integerForKey:DKDySkinMigrationKey] == 2);
            assert([preferences integerForKey:DKDySkinChatMigrationKey] == 2);
            DKDySkinConfiguration = config;
            config.enabled = config.profileGlassEnabled = config.chatGlassEnabled = config.chatMessageStyleEnabled = YES;
            assert(DKDySkinMigrate());
            assert(!config.enabled && !config.profileGlassEnabled && !config.homeGlassEnabled);
            assert(!config.chatGlassEnabled && !config.chatMessageStyleEnabled);

            // A pending reset written by the earlier two-page bridge also keeps
            // newly introduced chat disabled when its migration marker is absent.
            [preferences setInteger:2 forKey:DKDySkinMigrationKey];
            [preferences removeObjectForKey:DKDySkinChatMigrationKey];
            config.chatGlassEnabled = config.chatMessageStyleEnabled = YES;
            assert(DKDySkinMigrate() && !config.chatGlassEnabled && !config.chatMessageStyleEnabled);

            [preferences removeObjectForKey:DKDySkinMigrationKey];
            [preferences removeObjectForKey:DKDySkinChatMigrationKey];
            DKDySkinConfiguration = [NSObject new];
            assert(!DKDySkinMigrate());
            assert(![preferences integerForKey:DKDySkinMigrationKey]);

            // Initialization failures must release the partially prepared
            // configuration so the next install can retry.
            DKFixtureThrowOnEnable = YES;
            assert(!DKDySkinPrepareConfiguration() && !DKDySkinConfiguration);
            assert(!config.enabled && !config.profileGlassEnabled);
            assert(!config.chatGlassEnabled && !config.chatMessageStyleEnabled);
            assert(![preferences integerForKey:DKDySkinMigrationKey]);
            assert(![preferences integerForKey:DKDySkinChatMigrationKey]);
            DKFixtureThrowOnEnable = NO;
            assert(DKDySkinPrepareConfiguration() && DKDySkinConfiguration == config);
            assert(config.enabled && config.profileGlassEnabled);
            assert(config.chatGlassEnabled && config.chatMessageStyleEnabled);

            // The profile library uses its own gate. Both independent choices
            // must survive a process restart while authorization is suspended.
            config.enabled = NO; config.profileGlassEnabled = YES;
            config.chatGlassEnabled = YES; config.chatMessageStyleEnabled = NO;
            DKDySkinSuspendForLicense();
            assert(!config.enabled && !config.profileGlassEnabled);
            assert(!config.chatGlassEnabled && !config.chatMessageStyleEnabled);
            assert([preferences dictionaryForKey:DKDySkinSuspensionKey]);
            DKDySkinConfiguration = nil;
            assert(DKDySkinPrepareConfiguration());
            DKDySkinResumeAfterLicense();
            assert(!config.enabled && config.profileGlassEnabled);
            assert(config.chatGlassEnabled && !config.chatMessageStyleEnabled);
            assert(![preferences objectForKey:DKDySkinSuspensionKey]);

            config.enabled = config.profileGlassEnabled = config.chatGlassEnabled = config.chatMessageStyleEnabled = YES;
            DKDySkinSuspendForLicense();
            // Repeated config changes during suspension keep the first saved
            // user preference instead of replacing it with the disabled state.
            DKDySkinSuspendForLicense();
            assert(!config.enabled && !config.profileGlassEnabled);
            assert(!config.chatGlassEnabled && !config.chatMessageStyleEnabled);
            DKDySkinResumeAfterLicense();
            assert(config.enabled && config.profileGlassEnabled);
            assert(config.chatGlassEnabled && config.chatMessageStyleEnabled);

            // Upgrade an existing two-field suspended snapshot before disabling
            // chat, and keep its distinct choices across the next restore.
            [preferences setObject:@{@"enabled":@NO, @"profile":@YES} forKey:DKDySkinSuspensionKey];
            config.chatGlassEnabled = NO; config.chatMessageStyleEnabled = YES;
            DKDySkinSuspendForLicense();
            assert(!config.enabled && !config.profileGlassEnabled && !config.chatGlassEnabled && !config.chatMessageStyleEnabled);
            DKDySkinResumeAfterLicense();
            assert(!config.enabled && config.profileGlassEnabled && !config.chatGlassEnabled && config.chatMessageStyleEnabled);

            // A legacy snapshot restored directly never overwrites unsuspended chat.
            [preferences setObject:@{@"enabled":@YES, @"profile":@NO} forKey:DKDySkinSuspensionKey];
            config.chatGlassEnabled = YES; config.chatMessageStyleEnabled = NO;
            DKDySkinResumeAfterLicense();
            assert(config.enabled && !config.profileGlassEnabled && config.chatGlassEnabled && !config.chatMessageStyleEnabled);

            DKDySkinReset();
            assert(!config.enabled && !config.profileGlassEnabled && !config.chatGlassEnabled && !config.chatMessageStyleEnabled);
            assert(DKDySkinMigrate() && !config.chatGlassEnabled && !config.chatMessageStyleEnabled);

            NSDictionary *style = @{@"fixture-font":@17};
            NSAttributedString *branded = [[NSAttributedString alloc] initWithString:@"DySkin v1.8.1" attributes:style];
            NSAttributedString *renamed = DKDySkinSettingsText(branded, @"个人主页装扮");
            assert([renamed.string isEqual:@"个人主页装扮 v1.8.1"]);
            assert([[renamed attribute:@"fixture-font" atIndex:0 effectiveRange:NULL] isEqual:@17]);
            NSAttributedString *plain = [[NSAttributedString alloc] initWithString:@"消息页装扮"];
            assert(DKDySkinSettingsText(plain,@"个人主页装扮") == plain);
            NSAttributedString *lowercase = [[NSAttributedString alloc] initWithString:@"dyskin"];
            assert([DKDySkinSettingsText(lowercase,@"消息页装扮").string isEqual:@"消息页装扮"]);
        } @finally {
            [preferences removeObjectForKey:DKDySkinMigrationKey];
            [preferences removeObjectForKey:DKDySkinChatMigrationKey];
            [preferences removeObjectForKey:DKDySkinSuspensionKey];
        }
        puts("Native page and chat bridge ABI, migration, reset, suspension and title regressions passed");
    }
    return 0;
}
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--emit-only", type=Path)
    args = parser.parse_args()
    source = SOURCE.read_text(encoding="utf-8")
    helpers = ["DKDySkinMethod", "DKDySkinObject", "DKDySkinShared", "DKDySkinReadBool",
               "DKDySkinWriteBool", "DKDySkinDisablePages", "DKDySkinMigrate", "DKDySkinPrepareConfiguration",
               "DKDySkinChatGlassEnabled", "DKDySkinChatMessageStyleEnabled", "DKDySkinReset", "DKDySkinStatus",
               "DKDySkinSuspendForLicense", "DKDySkinResumeAfterLicense", "DKDySkinSettingsText"]
    fixture = PREAMBLE + "\n".join(function(source, name) for name in helpers) + RUNNER
    if args.emit_only:
        args.emit_only.write_text(fixture, encoding="utf-8")
        return
    if sys.platform != "darwin":
        parser.error("Foundation execution requires macOS; use --emit-only PATH for a syntax check")
    with tempfile.TemporaryDirectory(prefix="native-page-bridge-") as directory:
        path = Path(directory)
        (path / "fixture.m").write_text(fixture, encoding="utf-8")
        subprocess.run(["clang", "-fobjc-arc", "-fblocks", "-Wall", "-Wextra", "-Werror",
                        "-Wno-unused-parameter", "-framework", "Foundation", str(path / "fixture.m"),
                        "-o", str(path / "fixture")], check=True)
        subprocess.run([str(path / "fixture")], check=True)


if __name__ == "__main__":
    main()

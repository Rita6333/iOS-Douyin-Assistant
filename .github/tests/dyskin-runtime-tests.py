#!/usr/bin/env python3
"""Exercise the original DySkin bridge and shared companion integrity checks.

Run on macOS with Foundation. --emit-only PATH also supports iOS syntax checks.
The original device library is never loaded by this fixture.
"""
import argparse
from pathlib import Path
import re
import subprocess
import sys
import tempfile

SOURCE = Path(__file__).resolve().parents[2] / "src/Features/DySkinBridge/DKDySkinRuntime.m"
ROOT = SOURCE.parents[3]
SHARED = ROOT / "src/Shared"
DYLIB = ROOT / "layout/Library/MobileSubstrate/DynamicLibraries/Douyin-Assistant/DySkin_v1.8.1.dylib"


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
#import <CommonCrypto/CommonDigest.h>
#import <mach-o/loader.h>
#import "DKHookCoverage.h"
#import "DKCompanionIntegrity.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <assert.h>
#include <string.h>
#include <stdio.h>
#include <unistd.h>
static id DKDySkinConfiguration;
static NSString *DKDySkinSuspensionKey;
static NSString *DKDySkinConfigError;
static BOOL DKDySkinApplyingLicense, DKDySkinInitialized, DKDySkinConfigReady;
static DKHookCoverageCounter DKDySkinConfigCounter, DKDySkinInitializerCounter;
static DKHookCoverageCounter DKDySkinProfileCounter, DKDySkinUserDetailCounter;
static BOOL DKFixtureAuthorized = YES;
static BOOL DKLicenseIsAuthorized(void) { return DKFixtureAuthorized; }
static BOOL DKDySkinNotify(void) { return YES; }

@interface _C7d3b1001 : NSObject
+ (instancetype)shared;
@property(nonatomic) BOOL enabled, profileGlassEnabled;
@property(nonatomic) NSInteger profileMode, userDetailStyle;
@property(nonatomic) BOOL inAppBannerGlassEnabled, chatGlassEnabled, chatMessageStyleEnabled;
@property(nonatomic) BOOL homeRailAutoCollapse, homeRailGlassEnabled, homeGlassEnabled;
@property(nonatomic) BOOL homeDockEnabled, floatingTabBarEnabled;
@property(nonatomic) signed char alternateBool;
- (NSInteger)integerValue;
- (void)setIntegerValue:(NSInteger)value;
@end
@implementation _C7d3b1001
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
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        assert(argc == 2);
        NSData *original = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]];
        assert(original && DKCompanionMatchesSignedPayload(original, DKDySkinSignatureOffset, DKDySkinMaximumSize, DKDySkinPayloadSHA256));
        NSMutableData *resigned = [original mutableCopy];
        resigned.length += 32;
        uint8_t *bytes = resigned.mutableBytes;
        struct mach_header_64 *header = (void *)bytes;
        NSUInteger offset = sizeof(*header);
        for (uint32_t index = 0; index < header->ncmds; index++) {
            struct load_command *command = (void *)(bytes + offset);
            if (command->cmd == LC_CODE_SIGNATURE) {
                ((struct linkedit_data_command *)command)->datasize += 32;
            } else if (command->cmd == LC_SEGMENT_64) {
                struct segment_command_64 *segment = (void *)command;
                if (strcmp(segment->segname, SEG_LINKEDIT) == 0) {
                    segment->filesize += 32;
                    segment->vmsize = (segment->filesize + 16383) & ~16383u;
                }
            }
            offset += command->cmdsize;
        }
        bytes[resigned.length - 1] = 17;
        assert(![DKCompanionSHA256(resigned) isEqual:DKCompanionSHA256(original)]);
        assert(DKCompanionMatchesSignedPayload(resigned, DKDySkinSignatureOffset, DKDySkinMaximumSize, DKDySkinPayloadSHA256));
        bytes[0x4000] ^= 1;
        assert(!DKCompanionMatchesSignedPayload(resigned, DKDySkinSignatureOffset, DKDySkinMaximumSize, DKDySkinPayloadSHA256));

        DKDySkinSuspensionKey = [NSString stringWithFormat:@"bridge.fixture.%d.suspended", getpid()];
        NSUserDefaults *preferences = NSUserDefaults.standardUserDefaults;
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

            config.profileMode = 1;
            config.profileGlassEnabled = YES;
            config.userDetailStyle = 3;
            config.inAppBannerGlassEnabled = YES;
            config.homeRailAutoCollapse = config.homeGlassEnabled = YES;
            config.homeDockEnabled = config.floatingTabBarEnabled = YES;
            config.chatGlassEnabled = NO;
            config.chatMessageStyleEnabled = YES;
            IMP savedProfile = class_getMethodImplementation(config.class, @selector(profileGlassEnabled));
            IMP savedDetail = class_getMethodImplementation(config.class, @selector(userDetailStyle));
            assert(DKDySkinPrepareConfiguration() && DKDySkinConfiguration == config);
            assert(DKDySkinInitialized && DKDySkinConfigReady);
            assert(!config.profileGlassEnabled && config.userDetailStyle == 0 && config.profileMode == 1);
            assert(((BOOL (*)(id, SEL))savedProfile)(config, @selector(profileGlassEnabled)));
            assert(((NSInteger (*)(id, SEL))savedDetail)(config, @selector(userDetailStyle)) == 3);
            assert(config.inAppBannerGlassEnabled && config.homeGlassEnabled && config.homeDockEnabled);
            assert(!config.enabled && !config.chatGlassEnabled && config.chatMessageStyleEnabled);

            config.enabled = YES;
            assert(!DKDySkinChatGlassEnabled() && DKDySkinChatMessageStyleEnabled());
            DKFixtureAuthorized = NO;
            assert(!DKDySkinChatGlassEnabled() && !DKDySkinChatMessageStyleEnabled());
            DKDySkinSuspendForLicense();
            DKDySkinSuspendForLicense();
            assert(!config.enabled && !config.chatGlassEnabled && !config.chatMessageStyleEnabled);
            assert(!config.inAppBannerGlassEnabled && !config.homeGlassEnabled && !config.homeDockEnabled);
            DKFixtureAuthorized = YES;
            DKDySkinResumeAfterLicense();
            assert(config.enabled && !config.chatGlassEnabled && config.chatMessageStyleEnabled);
            assert(config.inAppBannerGlassEnabled && config.homeGlassEnabled && config.homeDockEnabled);
            assert(![preferences objectForKey:DKDySkinSuspensionKey]);

            [preferences setObject:@{@"enabled":@NO, @"profile":@YES} forKey:DKDySkinSuspensionKey];
            DKDySkinResumeAfterLicense();
            assert(!config.enabled && !config.profileGlassEnabled && config.chatMessageStyleEnabled);
            assert([[preferences dictionaryForKey:DKDySkinSuspensionKey] isEqual:@{@"profile":@YES}]);
        } @finally {
            [preferences removeObjectForKey:DKDySkinSuspensionKey];
        }
        puts("DySkin bridge ABI, native layout, authorization suspension and signature payload tests passed");
    }
    return 0;
}
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--emit-only", type=Path)
    args = parser.parse_args()
    source = SOURCE.read_text(encoding="utf-8")
    constants = ["DKDySkinConfigClass", "DKDySkinModule", "DKDySkinPayloadSHA256",
                 "DKDySkinSignatureOffset", "DKDySkinMaximumSize"]
    declarations = [re.search(rf"^static .*\b{name}\s*=.*;$", source, re.MULTILINE).group() for name in constants]
    helpers = ["DKDySkinMethod", "DKDySkinObject", "DKDySkinShared", "DKDySkinReadBool",
               "DKDySkinWriteBool", "DKDySkinSwitches", "DKDySkinSetter", "DKDySkinDisablePages",
               "DKDySkinNativeProfile", "DKDySkinNativeUserDetail", "DKDySkinInstallNativeProfileGate",
               "DKDySkinConfigurationInterfaces", "DKDySkinPrepareConfiguration",
               "DKDySkinChatGlassEnabled", "DKDySkinChatMessageStyleEnabled",
               "DKDySkinSuspendForLicense", "DKDySkinResumeAfterLicense"]
    fixture = PREAMBLE + "\n".join(declarations + [function(source, name) for name in helpers]) + RUNNER
    if args.emit_only:
        args.emit_only.write_text(fixture, encoding="utf-8")
        return
    if sys.platform != "darwin":
        parser.error("Foundation execution requires macOS; use --emit-only PATH for a syntax check")
    with tempfile.TemporaryDirectory(prefix="native-page-bridge-") as directory:
        path = Path(directory)
        (path / "fixture.m").write_text(fixture, encoding="utf-8")
        subprocess.run(["clang", "-fobjc-arc", "-fblocks", "-Wall", "-Wextra", "-Werror",
                        "-Wno-unused-parameter", "-framework", "Foundation", "-I", str(SHARED),
                        str(path / "fixture.m"), str(SHARED / "DKHookCoverage.m"), str(SHARED / "DKCompanionIntegrity.m"),
                        "-o", str(path / "fixture")], check=True)
        subprocess.run([str(path / "fixture"), str(DYLIB)], check=True)


if __name__ == "__main__":
    main()

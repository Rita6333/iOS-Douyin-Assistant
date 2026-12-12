#!/usr/bin/env python3
"""Run Message Studio config, row, count and host-theme regressions with Foundation fixtures.

Requires macOS and clang. --emit-only [path] emits the generated Objective-C
without compiling, so source extraction can also be inspected on Windows.
"""
import argparse
import pathlib
import subprocess
import sys
import tempfile


ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'src/Features/MessageStudio/DKMessageStudio.m'

PREAMBLE = r'''
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <string.h>
#import "DKMessageStudioRowPolicy.h"
#import "DKMessageStudioDatePolicy.h"

static NSNotificationName const DKMessageStudioChangedNotification = @"DKMessageStudioChanged";
static NSString *const DKStudioAccountsKey = @"message.studio.accounts";
static NSMutableDictionary *DKFixturePreferences;
static NSString *DKFixtureAccount = @"fixture-account";
static NSUInteger DKFixtureRefreshes;
static NSMutableDictionary *DY778Preferences(void) { return DKFixturePreferences; }
static NSString *DY778CurrentAccountID(void) { return DKFixtureAccount; }
static void DY778Set(NSString *key, id value) { DKFixturePreferences[key] = [value copy]; }
static void DKMessageStudioRefresh(void) { DKFixtureRefreshes++; }

typedef NS_ENUM(NSInteger, UIUserInterfaceStyle) {
    UIUserInterfaceStyleUnspecified = 0,
    UIUserInterfaceStyleLight = 1,
    UIUserInterfaceStyleDark = 2,
};
@interface UITraitCollection : NSObject
@property(nonatomic) UIUserInterfaceStyle userInterfaceStyle;
@end
@implementation UITraitCollection @end
@interface UIView : NSObject
@property(nonatomic, strong) UITraitCollection *traitCollection;
@property(nonatomic) UIUserInterfaceStyle overrideUserInterfaceStyle;
@end
@implementation UIView
- (instancetype)init {
    if ((self = [super init])) _traitCollection = [UITraitCollection new];
    return self;
}
@end

// Replace only private-class discovery. The production signature checks and
// objc_msgSend calls still run against real Objective-C runtime classes below.
static Class DKFixtureThemeManager;
static BOOL DKFixtureHostLight, DKFixtureThemeThrows;
static NSUInteger DKFixtureThemeCalls;
static Class DKFixtureClassFromString(NSString *name) {
    return [name isEqualToString:@"AWEUIThemeManager"] ? DKFixtureThemeManager : NSClassFromString(name);
}
#define NSClassFromString DKFixtureClassFromString
static BOOL DKFixtureIsLight(id object, SEL selector) {
    DKFixtureThemeCalls++;
    if (DKFixtureThemeThrows)
        @throw [NSException exceptionWithName:@"FixtureThemeFailure" reason:@"host theme unavailable" userInfo:nil];
    return DKFixtureHostLight;
}
static signed char DKFixtureIsLightChar(id object, SEL selector) {
    return (signed char)DKFixtureIsLight(object, selector);
}
static id DKFixtureWrongTheme(id object, SEL selector) {
    DKFixtureThemeCalls++;
    return @YES;
}
static BOOL DKStudioFilterHooksReady = YES;

// Use NSObject fixtures, not UIKit. Every metadata query can synchronously
// reenter the production height-filter decision, as row-data rebuilding can.
#define NSIndexPath DKFixtureIndexPath
@interface DKFixtureIndexPath : NSObject
@property(nonatomic) NSInteger section, row;
@end
@implementation DKFixtureIndexPath @end

@interface UITableView : UIView
@property(nonatomic, weak) id dataSource, delegate;
@property(nonatomic) NSInteger sectionCount, rowCount;
@property(nonatomic) NSUInteger queries, callbacks, throwOnQuery;
@property(nonatomic, copy) void (^metadataCallback)(void);
- (NSInteger)numberOfSections;
- (NSInteger)numberOfRowsInSection:(NSInteger)section;
@end
@implementation UITableView
- (void)probeMetadata {
    self.queries++;
    if (self.queries > 4)
        @throw [NSException exceptionWithName:@"FixtureReentrySentinel" reason:@"recursive metadata queries" userInfo:nil];
    if (self.throwOnQuery == self.queries)
        @throw [NSException exceptionWithName:@"FixtureMetadataFailure" reason:@"native query failed" userInfo:nil];
    if (self.metadataCallback) { self.callbacks++; self.metadataCallback(); }
}
- (NSInteger)numberOfSections { [self probeMetadata]; return self.sectionCount; }
- (NSInteger)numberOfRowsInSection:(NSInteger)section { [self probeMetadata]; return self.rowCount; }
@end

@interface DKFixtureChat : NSObject
@property(nonatomic) long long unreadCount;
@property(nonatomic) BOOL stickOnTop, isGroupChat;
@end
@implementation DKFixtureChat @end
@interface DKFixtureOwner : NSObject
@property(nonatomic, copy) NSArray *chatList;
@property(nonatomic, strong) UIView *viewIfLoaded;
@end
@implementation DKFixtureOwner @end
@interface DKStudioNativeState : NSObject
@property(nonatomic, strong) DKFixtureOwner *owner;
@property(nonatomic, strong) UITableView *table;
@property(nonatomic, strong) UIView *background, *header, *wrapper, *originalHeader;
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) NSArray *models;
@property(nonatomic, copy) NSArray<NSNumber *> *matches, *counts;
@property(nonatomic, strong) NSMapTable *verifiedRows;
@property(nonatomic) NSInteger filter;
@property(nonatomic) NSUInteger available;
@property(nonatomic) BOOL attached, refreshing, verifying, heightRouteVerified;
@end
@implementation DKStudioNativeState @end
static BOOL DKStudioEnabled(void) { return YES; }
'''

RUNNER = r'''
static unsigned failures;
#define CHECK(condition, message) do { if (!(condition)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, message); failures++; \
} } while (0)

static DKFixtureIndexPath *Path(NSInteger row) {
    DKFixtureIndexPath *path = [DKFixtureIndexPath new]; path.row = row; return path;
}
static DKStudioNativeState *State(void) {
    DKStudioNativeState *state = [DKStudioNativeState new];
    state.owner = [DKFixtureOwner new]; state.table = [UITableView new];
    state.owner.viewIfLoaded = [UIView new];
    state.background = [UIView new]; state.header = [UIView new];
    state.wrapper = [UIView new]; state.originalHeader = [UIView new];
    state.table.dataSource = state.table.delegate = state.owner;
    state.table.sectionCount = 1; state.table.rowCount = 2;
    state.account = DY778CurrentAccountID(); state.attached = YES;
    state.available = 15; state.filter = 1;
    DKFixtureChat *read = [DKFixtureChat new], *unread = [DKFixtureChat new];
    unread.unreadCount = 3; unread.stickOnTop = YES; unread.isGroupChat = YES;
    state.owner.chatList = @[read, unread]; state.models = state.owner.chatList;
    state.matches = @[@1, @15]; state.verifiedRows = [NSMapTable strongToWeakObjectsMapTable];
    [state.verifiedRows setObject:read forKey:@0]; [state.verifiedRows setObject:unread forKey:@1];
    return state;
}
static void ExpectKeep(DKStudioNativeState *state, NSInteger row, BOOL expected) {
    state.table.queries = state.table.callbacks = 0;
    @try { CHECK(DKStudioKeep(state, Path(row)) == expected, "wrong row visibility"); }
    @catch (NSException *exception) {
        fprintf(stderr, "unexpected exception: %s\n", exception.name.UTF8String); failures++;
    }
}
static void ReenterOnMetadata(DKStudioNativeState *state) {
    __weak DKStudioNativeState *weakState = state;
    state.table.metadataCallback = ^{
        DKStudioNativeState *live = weakState;
        NSUInteger before = live.table.queries;
        CHECK(live.verifying, "metadata query must be guarded before invoking native code");
        CHECK(DKStudioKeep(live, Path(0)), "reentrant decision must keep native row");
        CHECK(live.table.queries == before, "reentrant decision queried metadata again");
    };
}

static Class ThemeClass(NSString *name, IMP implementation, const char *types) {
    Class cls = objc_allocateClassPair(NSObject.class, name.UTF8String, 0);
    if (implementation) class_addMethod(object_getClass(cls), NSSelectorFromString(@"isLightTheme"), implementation, types);
    objc_registerClassPair(cls);
    return cls;
}
static void TestHostTheme(void) {
    Class boolean = ThemeClass(@"DKFixtureBooleanTheme", (IMP)DKFixtureIsLight, "B@:");
    Class character = ThemeClass(@"DKFixtureCharacterTheme", (IMP)DKFixtureIsLightChar, "c@:");
    Class wrongResult = ThemeClass(@"DKFixtureObjectTheme", (IMP)DKFixtureWrongTheme, "@@:");
    Class wrongArguments = ThemeClass(@"DKFixtureArgumentTheme", (IMP)DKFixtureIsLight, "B@:@");
    Class missingMethod = ThemeClass(@"DKFixtureMissingTheme", NULL, NULL);
    DKStudioNativeState *state = State();
    UIView *source = state.table;
    for (Class manager in @[boolean, character]) {
        DKFixtureThemeManager = manager;
        DKFixtureHostLight = NO; source.traitCollection.userInterfaceStyle = UIUserInterfaceStyleLight;
        CHECK(DKStudioInterfaceStyle(source) == UIUserInterfaceStyleDark, "host dark must override UIKit light");
        DKStudioApplyTheme(state);
        CHECK(state.background.overrideUserInterfaceStyle == UIUserInterfaceStyleDark &&
              state.header.overrideUserInterfaceStyle == UIUserInterfaceStyleDark,
              "background and owned header must share host dark theme");
        DKFixtureHostLight = YES; source.traitCollection.userInterfaceStyle = UIUserInterfaceStyleDark;
        CHECK(DKStudioInterfaceStyle(source) == UIUserInterfaceStyleLight, "host light must override UIKit dark");
        DKStudioApplyTheme(state);
        CHECK(state.background.overrideUserInterfaceStyle == UIUserInterfaceStyleLight &&
              state.header.overrideUserInterfaceStyle == UIUserInterfaceStyleLight,
              "changing host theme must refresh both owned views");
        CHECK(state.table.overrideUserInterfaceStyle == UIUserInterfaceStyleUnspecified &&
              state.wrapper.overrideUserInterfaceStyle == UIUserInterfaceStyleUnspecified &&
              state.originalHeader.overrideUserInterfaceStyle == UIUserInterfaceStyleUnspecified &&
              state.owner.viewIfLoaded.overrideUserInterfaceStyle == UIUserInterfaceStyleUnspecified,
              "owned theme must not override native table, wrapper or header traits");
    }
    for (Class manager in @[wrongResult, wrongArguments, missingMethod]) {
        DKFixtureThemeManager = manager; DKFixtureThemeCalls = 0;
        source.traitCollection.userInterfaceStyle = UIUserInterfaceStyleDark;
        CHECK(DKStudioInterfaceStyle(source) == UIUserInterfaceStyleDark, "invalid host API must fall back to UIKit dark");
        source.traitCollection.userInterfaceStyle = UIUserInterfaceStyleLight;
        CHECK(DKStudioInterfaceStyle(source) == UIUserInterfaceStyleLight, "invalid host API must fall back to UIKit light");
        CHECK(DKFixtureThemeCalls == 0, "invalid host method must never be invoked");
    }
    DKFixtureThemeManager = Nil;
    source.traitCollection.userInterfaceStyle = UIUserInterfaceStyleDark;
    CHECK(DKStudioInterfaceStyle(source) == UIUserInterfaceStyleDark, "missing host class must use UIKit theme");
    source.traitCollection.userInterfaceStyle = UIUserInterfaceStyleUnspecified;
    CHECK(DKStudioInterfaceStyle(source) == UIUserInterfaceStyleLight, "unspecified fallback must choose light");
    DKFixtureThemeManager = boolean; DKFixtureThemeThrows = YES;
    source.traitCollection.userInterfaceStyle = UIUserInterfaceStyleDark;
    CHECK(DKStudioInterfaceStyle(source) == UIUserInterfaceStyleDark, "host exception must safely fall back to UIKit theme");
    DKFixtureThemeThrows = NO; DKFixtureThemeManager = Nil;
}
static void TestCounts(void) {
    DKStudioNativeState *known = State();
    DKStudioCollect(known);
    CHECK(([known.counts isEqual:@[@2, @1, @1, @1]]), "verified counts must reflect real native conversations");
    CHECK(known.available == 15, "verified fixture must retain all supported filters");

    DKStudioNativeState *missing = State(); missing.owner.chatList = nil;
    DKStudioCollect(missing);
    CHECK(missing.counts.count == 0 && missing.models == nil, "unknown models must omit counts instead of showing zero");
    CHECK(missing.available == 1 && missing.filter == 0, "unknown models must retain all native rows");

    DKStudioNativeState *empty = State(); empty.owner.chatList = @[]; empty.table.rowCount = 0;
    DKStudioCollect(empty);
    CHECK(([empty.counts isEqual:@[@0, @0, @0, @0]]), "verified empty list must still report true zero counts");

    DKStudioNativeState *mismatch = State(); mismatch.table.rowCount = 3;
    DKStudioCollect(mismatch);
    CHECK(mismatch.counts.count == 0 && mismatch.available == 1, "unmatched native rows must not produce a misleading zero");
    DKStudioNativeState *delegate = State(); delegate.table.delegate = nil;
    DKStudioCollect(delegate);
    CHECK(delegate.counts.count == 0 && delegate.available == 1, "unverified delegate must not enable filtering");

    // Douyin 41+ routes the delegate through an optimization proxy. Counts and
    // filters stay off until the real height hook proves the routed enforcement.
    NSObject *standIn = [NSObject new];
    DKStudioNativeState *proxy = State(); proxy.table.delegate = standIn;
    DKStudioCollect(proxy);
    CHECK(proxy.counts.count == 0 && proxy.available == 1, "an unproven delegate proxy must not enable filtering");
    proxy.heightRouteVerified = YES;
    DKStudioCollect(proxy);
    CHECK(([proxy.counts isEqual:@[@2, @1, @1, @1]]), "a proven delegate proxy must report real counts");
    CHECK(proxy.available == 15, "a proven delegate proxy must enable supported filters");
    proxy.heightRouteVerified = NO; proxy.table.delegate = proxy.owner;
    DKStudioCollect(proxy);
    CHECK(proxy.available == 15, "the native delegate must keep filtering without routing proof");
    proxy.table.delegate = standIn;
    DKStudioCollect(proxy);
    CHECK(proxy.counts.count == 0 && proxy.available == 1, "losing the routing proof must fail closed again");
}

static void RejectConfigValue(NSMutableDictionary *config, NSString *key, id value) {
    NSMutableDictionary *invalid = [config mutableCopy]; invalid[key] = value;
    NSDictionary *before = [DKFixturePreferences copy]; NSUInteger refreshes = DKFixtureRefreshes;
    CHECK(!DKMessageStudioSaveConfig(invalid), "invalid material or wallpaper must be rejected");
    CHECK([DKFixturePreferences isEqual:before] && DKFixtureRefreshes == refreshes,
          "rejected config must not mutate preferences or refresh the page");
}
static void TestConfigMigrationAndSave(void) {
    NSDictionary *other = @{@"title":@"Other account", @"wallpaper":@"preserved-other-account"};
    DKFixturePreferences = [@{DKStudioAccountsKey:@{DKFixtureAccount:@{@"enabled":@YES, @"title":@"Existing title"},
                                                   @"other-account":other}} mutableCopy];
    NSMutableDictionary *config = [DKMessageStudioConfig() mutableCopy];
    CHECK([config[@"glassStyle"] isEqual:@"clear"] && [config[@"wallpaper"] isEqual:@""],
          "old account config must default to clear glass and an empty wallpaper");
    CHECK([config[@"enabled"] boolValue] && [config[@"title"] isEqual:@"Existing title"],
          "new defaults must preserve existing account options");

    NSFileManager *files = NSFileManager.defaultManager;
    NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    CHECK([files createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil], "fixture directory creation failed");
    NSString *wallpaper = [directory stringByAppendingPathComponent:@"wallpaper.dat"];
    CHECK([@"fixture wallpaper" writeToFile:wallpaper atomically:YES encoding:NSUTF8StringEncoding error:nil], "fixture wallpaper creation failed");
    config[@"glassStyle"] = @"regular"; config[@"wallpaper"] = wallpaper;
    CHECK(DKMessageStudioSaveConfig(config), "regular glass with an existing absolute wallpaper must save");
    NSDictionary *saved = DKFixturePreferences[DKStudioAccountsKey][DKFixtureAccount];
    CHECK([saved[@"glassStyle"] isEqual:@"regular"] && [saved[@"wallpaper"] isEqual:wallpaper], "new config keys must persist");
    CHECK([saved[@"title"] isEqual:@"Existing title"] && [DKFixturePreferences[DKStudioAccountsKey][@"other-account"] isEqual:other],
          "saving new keys must preserve existing options and other accounts");
    config[@"glassStyle"] = @"clear";
    CHECK(DKMessageStudioSaveConfig(config) && [DKMessageStudioConfig()[@"glassStyle"] isEqual:@"clear"], "clear glass must save and reload");

    RejectConfigValue(config, @"glassStyle", @"arbitrary");
    RejectConfigValue(config, @"glassStyle", @1);
    RejectConfigValue(config, @"wallpaper", @1);
    RejectConfigValue(config, @"wallpaper", directory);
    RejectConfigValue(config, @"wallpaper", @"relative-wallpaper.png");
    RejectConfigValue(config, @"wallpaper", [directory stringByAppendingPathComponent:@"missing.png"]);

    CHECK([files removeItemAtPath:wallpaper error:nil], "fixture wallpaper removal failed");
    config[@"enabled"] = @NO; config[@"glassStyle"] = @"regular";
    CHECK(DKMessageStudioSaveConfig(config) && ![DKMessageStudioConfig()[@"enabled"] boolValue] &&
          [DKMessageStudioConfig()[@"glassStyle"] isEqual:@"regular"],
          "a deleted existing wallpaper must not block saving unrelated options");
    config[@"wallpaper"] = @"";
    CHECK(DKMessageStudioSaveConfig(config) && [DKMessageStudioConfig()[@"wallpaper"] isEqual:@""],
          "removing wallpaper must persist an empty path");
    NSDictionary *beforeSwitch = [DKFixturePreferences copy];
    DKFixtureAccount = @"other-account";
    CHECK(!DKMessageStudioSaveConfig(config) && [DKFixturePreferences isEqual:beforeSwitch],
          "stale account config must not overwrite the newly active account");
    DKFixtureAccount = @"fixture-account";
    CHECK([files removeItemAtPath:directory error:nil], "fixture cleanup failed");
}

int main(void) {
    @autoreleasepool {
        TestConfigMigrationAndSave(); TestHostTheme(); TestCounts();
        DKStudioNativeState *all = State(); all.filter = 0;
        all.table.throwOnQuery = 1;
        ExpectKeep(all, 0, YES);
        CHECK(all.table.queries == 0, "default All filter must not query row metadata");

        DKStudioNativeState *refreshing = State(); refreshing.refreshing = YES;
        refreshing.table.throwOnQuery = 1;
        ExpectKeep(refreshing, 0, YES);
        CHECK(refreshing.table.queries == 0, "attach/refresh must retain native height without queries");

        DKStudioNativeState *verifying = State(); verifying.verifying = YES;
        verifying.table.throwOnQuery = 1;
        ExpectKeep(verifying, 0, YES);
        CHECK(verifying.table.queries == 0 && verifying.verifying, "nested guard must preserve caller's flag");

        // Exercise queries made by DKStudioModels itself, outside DKStudioKeep.
        DKStudioNativeState *collecting = State(); ReenterOnMetadata(collecting);
        @try { CHECK(DKStudioModels(collecting) == collecting.owner.chatList, "model alignment changed"); }
        @catch (NSException *exception) { failures++; }
        CHECK(collecting.table.callbacks == 2, "direct model validation must exercise both native queries");
        CHECK(!collecting.verifying, "model validation left its guard enabled");

        // Includes the second pair of queries in DKStudioKeep's final policy call.
        DKStudioNativeState *nested = State(); ReenterOnMetadata(nested);
        ExpectKeep(nested, 0, NO);
        CHECK(nested.table.queries > 0 && nested.table.queries <= 4, "metadata reentry did not stay bounded");
        CHECK(nested.table.callbacks == nested.table.queries, "all metadata queries must exercise reentry");
        CHECK(!nested.verifying, "filter decision left its guard enabled");

        DKStudioNativeState *modelsFailure = State(); modelsFailure.table.throwOnQuery = 1;
        CHECK(DKStudioModels(modelsFailure) == nil, "failed metadata must leave models unverified");
        CHECK(!modelsFailure.verifying, "model exception failed to restore guard");
        modelsFailure.verifying = YES; modelsFailure.table.queries = 0;
        CHECK(DKStudioModels(modelsFailure) == nil, "nested failed validation must stay unverified");
        CHECK(modelsFailure.verifying, "model exception cleared outer caller's guard");

        DKStudioNativeState *policyFailure = State(); policyFailure.table.throwOnQuery = 3;
        @try { CHECK(DKStudioKeep(policyFailure, Path(0)), "policy query failure must keep native row"); }
        @catch (NSException *exception) {
            fprintf(stderr, "unexpected policy exception: %s\n", exception.name.UTF8String); failures++;
        }
        CHECK(!policyFailure.verifying, "final policy query exception failed to restore guard");
        policyFailure.table.throwOnQuery = 0;
        ExpectKeep(policyFailure, 0, NO);

        DKStudioNativeState *filter = State();
        for (NSInteger selection = 1; selection <= 3; selection++) {
            filter.filter = selection;
            ExpectKeep(filter, 0, NO); ExpectKeep(filter, 1, YES);
        }
        // Cached flags cannot override changes in a still-verified native model.
        DKFixtureChat *chat = filter.owner.chatList[1];
        chat.unreadCount = 0; chat.stickOnTop = NO; chat.isGroupChat = NO;
        for (NSInteger selection = 1; selection <= 3; selection++) {
            filter.filter = selection; ExpectKeep(filter, 1, NO);
        }
        [filter.verifiedRows removeObjectForKey:@0];
        ExpectKeep(filter, 0, YES);
        filter.owner.chatList = @[filter.models[1], filter.models[0]];
        ExpectKeep(filter, 1, YES);
        filter.owner.chatList = filter.models; filter.table.rowCount = 3;
        ExpectKeep(filter, 1, YES);
    }
    if (failures) return 1;
    puts("Message Studio regressions passed: config migration, materials, wallpapers, account isolation, host themes, unknown counts, row guards");
    return 0;
}
'''


def extract_function(source, signature):
    """Extract a production function, including one-line helpers, without copying it."""
    start = source.index(signature)
    opening = source.index('{', start)
    depth = 0
    quote = None
    comment = None
    index = opening
    while index < len(source):
        char, pair = source[index], source[index:index + 2]
        if comment == '//':
            if char == '\n':
                comment = None
        elif comment == '/*':
            if pair == '*/':
                comment = None
                index += 1
        elif quote:
            if char == '\\':
                index += 1
            elif char == quote:
                quote = None
        elif pair in ('//', '/*'):
            comment = pair
            index += 1
        elif char in ('"', "'"):
            quote = char
        elif char == '{':
            depth += 1
        elif char == '}':
            depth -= 1
            if depth == 0:
                return source[start:index + 1]
        index += 1
    raise ValueError('Unclosed production function: ' + signature)


def generated_source(path=SOURCE):
    source = path.read_text(encoding='utf-8')
    signatures = [
        'static NSDictionary *DKStudioDictionary(', 'static NSDictionary *DKStudioDefaults(',
        'NSDictionary *DKMessageStudioConfig(', 'BOOL DKMessageStudioSaveConfig(',
        'static BOOL DKStudioMethod(', 'static id DKStudioObject(', 'static NSNumber *DKStudioNumber(',
        'static UIUserInterfaceStyle DKStudioInterfaceStyle(', 'static void DKStudioApplyTheme(',
        'static NSArray *DKStudioModels(', 'static BOOL DKStudioGroup(',
        'static BOOL DKStudioSameModels(', 'static BOOL DKStudioCollect(', 'static BOOL DKStudioKeep(',
    ]
    pieces = [extract_function(source, signature) for signature in signatures]
    return PREAMBLE + '\n'.join(pieces) + RUNNER


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=pathlib.Path, default=SOURCE,
                        help='Message Studio implementation to extract (defaults to production source)')
    parser.add_argument('--emit-only', nargs='?', const='-', metavar='PATH',
                        help='emit Objective-C to PATH (stdout if omitted), without compiling')
    args = parser.parse_args()
    source = generated_source(args.source)
    if args.emit_only is not None:
        if args.emit_only == '-':
            sys.stdout.buffer.write(source.encode('utf-8'))
        else:
            pathlib.Path(args.emit_only).write_text(source, encoding='utf-8')
        return
    if sys.platform != 'darwin':
        parser.error('runtime execution requires macOS Foundation; use --emit-only to inspect extraction')
    with tempfile.TemporaryDirectory(prefix='douyin-assistant-message-reentrancy-') as directory:
        temp = pathlib.Path(directory)
        fixture = temp / 'fixture.m'
        fixture.write_text(source, encoding='utf-8')
        executable = temp / 'fixture'
        subprocess.run(['clang', '-fobjc-arc', '-fblocks', '-fmodules', '-framework', 'Foundation',
                        '-I' + str(ROOT / 'src/Features/MessageStudio'), str(fixture),
                        str(ROOT / 'src/Features/MessageStudio/DKMessageStudioDatePolicy.m'),
                        '-o', str(executable)], check=True)
        subprocess.run([str(executable)], check=True)


if __name__ == '__main__':
    main()

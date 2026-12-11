#!/usr/bin/env python3
"""Run the real Message Studio row guards against reentrant Foundation fixtures.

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

// Use NSObject fixtures, not UIKit. Every metadata query can synchronously
// reenter the production height-filter decision, as row-data rebuilding can.
#define NSIndexPath DKFixtureIndexPath
@interface DKFixtureIndexPath : NSObject
@property(nonatomic) NSInteger section, row;
@end
@implementation DKFixtureIndexPath @end

@interface UITableView : NSObject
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
@end
@implementation DKFixtureOwner @end
@interface DKStudioNativeState : NSObject
@property(nonatomic, strong) DKFixtureOwner *owner;
@property(nonatomic, strong) UITableView *table;
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) NSArray *models;
@property(nonatomic, copy) NSArray<NSNumber *> *matches;
@property(nonatomic, strong) NSMapTable *verifiedRows;
@property(nonatomic) NSInteger filter;
@property(nonatomic) NSUInteger available;
@property(nonatomic) BOOL attached, refreshing, verifying;
@end
@implementation DKStudioNativeState @end
static BOOL DKStudioEnabled(void) { return YES; }
static NSString *DY778CurrentAccountID(void) { return @"fixture-account"; }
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

int main(void) {
    @autoreleasepool {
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
    puts("Message Studio reentrancy tests passed: attach, nested queries, exceptions, live filters, reordered rows");
    return 0;
}
'''


def extract(source, signature, next_boundary):
    """Use source boundaries rather than a copied implementation of the guards."""
    start = source.index(signature)
    end = source.index(next_boundary, start + len(signature))
    return source[start:end]


def generated_source(path=SOURCE):
    source = path.read_text(encoding='utf-8')
    pieces = [
        extract(source, 'static BOOL DKStudioMethod(', '@interface DKStudioCellState'),
        extract(source, 'static NSArray *DKStudioModels(', 'static BOOL DKStudioGroup('),
        extract(source, 'static BOOL DKStudioGroup(', 'static BOOL DKStudioSameModels('),
        extract(source, 'static BOOL DKStudioSameModels(', 'static BOOL DKStudioCollect('),
        extract(source, 'static BOOL DKStudioKeep(', 'static void DKStudioRestoreCell('),
    ]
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
                        '-I' + str(ROOT / 'src/Features/MessageStudio'), str(fixture), '-o', str(executable)], check=True)
        subprocess.run([str(executable)], check=True)


if __name__ == '__main__':
    main()

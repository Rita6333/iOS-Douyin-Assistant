#!/usr/bin/env python3
"""Exercise the production size bridge with Foundation/CoreGraphics fixtures.

Requires macOS for execution; --emit-only PATH permits source/SDK validation.
"""
import argparse
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'src/Features/ProfileStudio/DKProfileStudioLayout.xm'

PREAMBLE = r'''
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <math.h>
#include <string.h>
typedef struct { CGFloat top, left, bottom, right; } UIEdgeInsets;
@interface DKFixtureTraits : NSObject
@property(nonatomic) CGFloat displayScale;
@end
@implementation DKFixtureTraits @end
@interface UIView : NSObject
@property(nonatomic, weak) UIView *parent;
@property(nonatomic, readonly) UIView *superview;
@property(nonatomic, strong) id window;
@property(nonatomic) CGRect bounds;
@property(nonatomic, strong) DKFixtureTraits *traitCollection;
- (BOOL)isDescendantOfView:(UIView *)view;
@end
@implementation UIView
- (UIView *)superview { return self.parent; }
- (BOOL)isDescendantOfView:(UIView *)view {
    for (UIView *node = self; node; node = node.parent) if (node == view) return YES;
    return NO;
}
@end
@interface UICollectionViewCell : UIView
@property(nonatomic, strong) UIView *contentView;
@end
@implementation UICollectionViewCell @end
@interface UICollectionViewLayout : NSObject @end
@implementation UICollectionViewLayout @end
@interface UICollectionViewFlowLayout : UICollectionViewLayout
@property(nonatomic) UIEdgeInsets sectionInset;
@end
@implementation UICollectionViewFlowLayout @end
@interface UICollectionView : UIView
@property(nonatomic, strong) UICollectionViewLayout *collectionViewLayout;
@property(nonatomic, strong) id dataSource, delegate;
@property(nonatomic) UIEdgeInsets adjustedContentInset;
@property(nonatomic, strong) NSMutableDictionary *paths;
@property(nonatomic, copy) void (^onIndexQuery)(void);
- (NSIndexPath *)indexPathForCell:(UICollectionViewCell *)cell;
@end
@implementation UICollectionView
- (NSIndexPath *)indexPathForCell:(UICollectionViewCell *)cell {
    if (self.onIndexQuery) self.onIndexQuery();
    return self.paths[[NSValue valueWithNonretainedObject:cell]];
}
@end
@interface DKFixtureDelegate : NSObject
@property(nonatomic) CGSize nativeSize;
@property(nonatomic) UIEdgeInsets nativeInsets;
- (CGSize)collectionView:(UICollectionView *)view layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)path;
- (UIEdgeInsets)collectionView:(UICollectionView *)view layout:(UICollectionViewLayout *)layout insetForSectionAtIndex:(NSInteger)section;
@end
@implementation DKFixtureDelegate
- (CGSize)collectionView:(UICollectionView *)view layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)path { return self.nativeSize; }
- (UIEdgeInsets)collectionView:(UICollectionView *)view layout:(UICollectionViewLayout *)layout insetForSectionAtIndex:(NSInteger)section { return self.nativeInsets; }
@end
@interface NSIndexPath (DKFixtureItems)
@property(nonatomic, readonly) NSInteger section;
@end
@implementation NSIndexPath (DKFixtureItems)
- (NSInteger)section { return [self indexAtPosition:0]; }
@end
static char DKPSLCollectionKey, DKPSLAvatarKey;
static NSHashTable *DKPSLAvatarCells;
static NSMutableSet *DKPSLHooks;
static BOOL fixtureAuthorized = YES;
static BOOL DKLicenseIsAuthorized(void) { return fixtureAuthorized; }
static NSString *DY778CurrentAccountID(void) { return @"account"; }
static BOOL DKProfileStudioIsOwnHeader(UIView *header) { return header.window != nil; }
@class DKPSLTextAlignment, DKPSLEditButton;
@interface DKFixtureContext : NSObject
@property(nonatomic) BOOL isCurrentUser;
@end
@implementation DKFixtureContext @end
@interface DKFixtureAvatarOwner : NSObject
@property(nonatomic, strong) DKFixtureContext *profileContext;
@end
@implementation DKFixtureAvatarOwner @end
'''

RUNNER = r'''
static unsigned failures;
#define CHECK(value, message) do { if (!(value)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, message); failures++; } } while (0)
static NSIndexPath *Path(NSUInteger item) { NSUInteger indexes[] = {0, item}; return [NSIndexPath indexPathWithIndexes:indexes length:2]; }
static CGSize BridgeSize(DKPSLState *state, NSIndexPath *path) {
    return [(DKFixtureDelegate *)state.delegate collectionView:state.collection layout:state.layout sizeForItemAtIndexPath:path];
}
static DKPSLState *State(void) {
    // Properties match production weak ownership. Retain native fixtures for the
    // autorelease-pool lifetime just as the native hierarchy retains its views.
    static NSMutableArray *nativeOwners; if (!nativeOwners) nativeOwners = [NSMutableArray array];
    DKPSLState *state = [DKPSLState new];
    UIView *header = [UIView new]; header.window = [NSObject new];
    UICollectionView *collection = [UICollectionView new]; collection.parent = header;
    collection.bounds = CGRectMake(0, 0, 390, 600); collection.traitCollection = [DKFixtureTraits new];
    collection.traitCollection.displayScale = 3; collection.adjustedContentInset = (UIEdgeInsets){0, 4, 0, 6};
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new]; collection.collectionViewLayout = layout;
    DKFixtureDelegate *delegate = [DKFixtureDelegate new]; delegate.nativeSize = CGSizeMake(120, 98);
    delegate.nativeInsets = (UIEdgeInsets){0, 12, 0, 18}; collection.delegate = delegate;
    collection.dataSource = [NSObject new]; collection.paths = [NSMutableDictionary dictionary];
    UICollectionViewCell *avatar = [UICollectionViewCell new], *name = [UICollectionViewCell new];
    avatar.parent = name.parent = collection;
    state.header = header; state.collection = collection; state.layout = layout;
    state.source = collection.dataSource; state.delegate = delegate; state.avatarCell = avatar; state.nameCell = name;
    state.avatarPath = Path(0); state.namePath = Path(1); state.account = @"account"; state.enabled = state.active = YES;
    collection.paths[[NSValue valueWithNonretainedObject:avatar]] = state.avatarPath;
    collection.paths[[NSValue valueWithNonretainedObject:name]] = state.namePath;
    [nativeOwners addObjectsFromArray:@[header, collection, layout, delegate, avatar, name]];
    objc_setAssociatedObject(collection, &DKPSLCollectionKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CHECK(DKPSLHookSize(delegate), "native size ABI must be accepted"); return state;
}
static void TestAnchorOnlyBinding(void) {
    DKPSLAvatarCells = [NSHashTable weakObjectsHashTable];
    DKFixtureAvatarOwner *owner = [DKFixtureAvatarOwner new]; owner.profileContext = [DKFixtureContext new];
    owner.profileContext.isCurrentUser = YES;
    UICollectionViewCell *cell = [UICollectionViewCell new]; cell.contentView = [UIView new]; cell.contentView.parent = cell;
    UIView *avatar = [UIView new], *badge = [UIView new]; avatar.parent = badge.parent = cell.contentView;
    CHECK(DKPSLCaptureAvatar(owner, avatar, badge), "verified story anchor must bind without section configCell callback");
    DKPSLAvatar *info = objc_getAssociatedObject(cell, &DKPSLAvatarKey);
    CHECK(info.controller == owner && info.anchor == avatar && info.button == badge && info.target == cell.contentView,
          "anchor binding must preserve controller, avatar, badge and their real native target");
    CHECK([info.account isEqual:@"account"] && [DKPSLAvatarCells containsObject:cell], "anchor-only binding must be tracked for the current account");
    UIView *outside = [UIView new];
    CHECK(!DKPSLCaptureAvatar(owner, avatar, outside), "an unrelated badge cannot widen the movable target outside the native cell");
    owner.profileContext.isCurrentUser = NO;
    CHECK(!DKPSLCaptureAvatar(owner, avatar, badge), "another user's avatar must not be captured");
    CHECK(!DKPSLCaptureAvatar(owner, outside, nil), "a detached avatar must not be captured");
}
int main(void) {
    @autoreleasepool {
        DKPSLHooks = [NSMutableSet set];
        TestAnchorOnlyBinding();
        DKPSLState *state = State();
        CHECK(CGSizeEqualToSize(BridgeSize(state, Path(0)), CGSizeMake(350, 98)), "avatar must get available line width and retain native height");
        CHECK(CGSizeEqualToSize(BridgeSize(state, Path(1)), CGSizeMake(350, 98)), "name must get the same line width");
        CHECK(CGSizeEqualToSize(BridgeSize(state, Path(2)), CGSizeMake(120, 98)), "unrelated rows must retain native size");
        state.collection.traitCollection.displayScale = 0;
        CHECK(BridgeSize(state, Path(0)).width == 350, "zero display scale must use one for multiplication and division");
        state.collection.paths[[NSValue valueWithNonretainedObject:state.avatarCell]] = Path(4);
        CHECK(BridgeSize(state, Path(0)).width == 120, "reused/reordered cells must fail open");
        state.collection.paths[[NSValue valueWithNonretainedObject:state.avatarCell]] = Path(0);
        state.enabled = NO; CHECK(BridgeSize(state, Path(0)).width == 120, "disabled bridge must return native size"); state.enabled = YES;
        fixtureAuthorized = NO; CHECK(BridgeSize(state, Path(0)).width == 120, "expired authorization must return native size"); fixtureAuthorized = YES;
        id originalSource = state.collection.dataSource; state.collection.dataSource = [NSObject new];
        CHECK(BridgeSize(state, Path(0)).width == 120, "changed native source must fail open"); state.collection.dataSource = originalSource;
        __block NSUInteger reentries = 0;
        __weak DKPSLState *weakState = state;
        state.collection.onIndexQuery = ^{
            reentries++; CHECK(reentries <= 2, "metadata reentry must stay bounded");
            CHECK(BridgeSize(weakState, Path(0)).width == 120, "nested sizing must retain native result");
        };
        CHECK(BridgeSize(state, Path(0)).width == 350, "outer sizing should still succeed after metadata reentry");
        CHECK(reentries == 2 && !state.sizing, "sizing guard must be restored");
        state.collection.onIndexQuery = ^{ @throw [NSException exceptionWithName:@"Fixture" reason:nil userInfo:nil]; };
        CHECK(BridgeSize(state, Path(0)).width == 120 && !state.sizing, "metadata exceptions must restore guard and native size");
        state.collection.onIndexQuery = nil;
        ((DKFixtureDelegate *)state.delegate).nativeSize = CGSizeMake(120, -1);
        CHECK(BridgeSize(state, Path(0)).height == -1, "self-sizing/native sentinel must remain untouched");
        DKPSLState *other = State(); other.active = NO;
        CHECK(BridgeSize(other, Path(0)).width == 120, "another inactive collection on the same hooked delegate class must remain native");
    }
    if (failures) return 1;
    puts("Profile layout bridge passed: anchor-only identity binding, native heights, exact identities, insets, disable, reuse, recursion and exceptions"); return 0;
}
'''

def extract(source, start, end):
    return source[source.index(start):source.index(end, source.index(start) + len(start))]

def generated_source():
    source = SOURCE.read_text(encoding='utf-8')
    # Only state declarations participate in the size bridge. In particular,
    # do not accidentally extract the edit UIButton's executable implementation
    # when new profile presentation classes are inserted between these states.
    avatar = extract(source, '@interface DKPSLAvatar', '@interface DKPSLTextAlignment')
    state = extract(source, '@interface DKPSLState', 'static BOOL DKPSLMethod(')
    method = extract(source, 'static BOOL DKPSLMethod(', 'static id DKPSLObject(')
    object_access = extract(source, 'static id DKPSLObject(', 'static BOOL DKPSLFiniteRect(')
    ancestors = extract(source, 'static UIView *DKPSLAncestor(', 'static NSArray<UIView *> *DKPSLSubtree(')
    anchor_binding = extract(source, 'static BOOL DKPSLCaptureAvatar(', 'static void DKPSLRestorePlacement(')
    bridge = extract(source, 'static BOOL DKPSLIdentity(', '// The moved original container')
    return PREAMBLE + avatar + state + method + object_access + ancestors + anchor_binding + bridge + RUNNER

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--emit-only', type=pathlib.Path)
    args = parser.parse_args()
    source = generated_source()
    if args.emit_only:
        args.emit_only.write_text(source, encoding='utf-8'); return
    if sys.platform != 'darwin':
        parser.error('runtime execution requires macOS; use --emit-only PATH for source validation')
    with tempfile.TemporaryDirectory(prefix='profile-layout-tests-') as directory:
        path = pathlib.Path(directory); fixture = path / 'fixture.m'; executable = path / 'fixture'
        fixture.write_text(source, encoding='utf-8')
        subprocess.run(['clang', '-fobjc-arc', '-fblocks', '-framework', 'Foundation', '-framework', 'CoreGraphics', str(fixture), '-o', str(executable)], check=True)
        subprocess.run([str(executable)], check=True)

if __name__ == '__main__':
    main()

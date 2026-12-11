#!/usr/bin/env python3
"""Exercise the production public-layout adapter with Foundation/CoreGraphics.

Requires macOS at runtime. --emit-only PATH supports iOS SDK syntax validation.
"""
import argparse
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'src/Features/ProfileStudio/DKProfileStudioStackLayout.m'
PREAMBLE = r'''
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#include <stdio.h>
typedef struct { CGFloat top, left, bottom, right; } UIEdgeInsets;
typedef NS_ENUM(NSInteger, UICollectionElementCategory) {
    UICollectionElementCategoryCell, UICollectionElementCategorySupplementaryView, UICollectionElementCategoryDecorationView
};
@interface UIView : NSObject
@property(nonatomic, weak) UIView *superview;
@property(nonatomic, strong) id window;
@property(nonatomic) CGRect bounds, frame;
@property(nonatomic) BOOL clipsToBounds;
- (BOOL)isDescendantOfView:(UIView *)view;
- (void)setNeedsLayout;
@end
@implementation UIView
- (BOOL)isDescendantOfView:(UIView *)view {
    for (UIView *parent = self; parent; parent = parent.superview) if (parent == view) return YES;
    return NO;
}
- (void)setNeedsLayout {}
@end
@interface UICollectionViewCell : UIView @end
@implementation UICollectionViewCell @end
@interface UICollectionViewLayoutAttributes : NSObject <NSCopying>
@property(nonatomic, copy) NSIndexPath *indexPath;
@property(nonatomic) CGRect frame;
@property(nonatomic) UICollectionElementCategory representedElementCategory;
@end
@implementation UICollectionViewLayoutAttributes
- (id)copyWithZone:(NSZone *)zone {
    UICollectionViewLayoutAttributes *copy = [UICollectionViewLayoutAttributes new];
    copy.indexPath = self.indexPath; copy.frame = self.frame; copy.representedElementCategory = self.representedElementCategory;
    return copy;
}
@end
@class UICollectionView;
@interface UICollectionViewLayout : NSObject
@property(nonatomic, weak) UICollectionView *collectionView;
@property(nonatomic) NSUInteger invalidations;
- (NSArray *)layoutAttributesForElementsInRect:(CGRect)rect;
- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path;
- (UICollectionViewLayoutAttributes *)layoutAttributesForSupplementaryViewOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)path;
- (UICollectionViewLayoutAttributes *)layoutAttributesForDecorationViewOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)path;
- (CGSize)collectionViewContentSize;
- (BOOL)shouldInvalidateLayoutForBoundsChange:(CGRect)bounds;
- (void)invalidateLayout;
@end
@implementation UICollectionViewLayout
- (NSArray *)layoutAttributesForElementsInRect:(CGRect)rect { return @[]; }
- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path { return nil; }
- (UICollectionViewLayoutAttributes *)layoutAttributesForSupplementaryViewOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)path { return nil; }
- (UICollectionViewLayoutAttributes *)layoutAttributesForDecorationViewOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)path { return nil; }
- (CGSize)collectionViewContentSize { return CGSizeZero; }
- (BOOL)shouldInvalidateLayoutForBoundsChange:(CGRect)bounds { return NO; }
- (void)invalidateLayout { self.invalidations++; }
@end
@interface UICollectionView : UIView
@property(nonatomic, strong) UICollectionViewLayout *collectionViewLayout;
@property(nonatomic, strong) id dataSource, delegate;
@property(nonatomic) UIEdgeInsets adjustedContentInset;
@property(nonatomic) BOOL scrollEnabled, applyFrames;
@property(nonatomic, strong) NSMutableDictionary<NSIndexPath *, UICollectionViewCell *> *cells;
@property(nonatomic, copy) void (^onIndexLookup)(void);
- (NSIndexPath *)indexPathForCell:(UICollectionViewCell *)cell;
- (void)layoutIfNeeded;
@end
@implementation UICollectionView
- (NSIndexPath *)indexPathForCell:(UICollectionViewCell *)cell {
    if (self.onIndexLookup) self.onIndexLookup();
    for (NSIndexPath *path in self.cells) if (self.cells[path] == cell) return path;
    return nil;
}
- (void)layoutIfNeeded {
    if (!self.applyFrames) return;
    for (UICollectionViewLayoutAttributes *attribute in [self.collectionViewLayout layoutAttributesForElementsInRect:CGRectMake(0,0,390,3000)])
        if (attribute.representedElementCategory == UICollectionElementCategoryCell) self.cells[attribute.indexPath].frame = attribute.frame;
}
@end
@interface DKFixtureNativeLayout : UICollectionViewLayout
@property(nonatomic, copy) NSArray<UICollectionViewLayoutAttributes *> *nativeAttributes;
@property(nonatomic) CGRect lastQuery;
@property(nonatomic) CGSize nativeSize;
@end
@implementation DKFixtureNativeLayout
- (NSArray *)layoutAttributesForElementsInRect:(CGRect)rect {
    self.lastQuery = rect; NSMutableArray *result = [NSMutableArray array];
    for (UICollectionViewLayoutAttributes *a in self.nativeAttributes) if (CGRectIntersectsRect(rect,a.frame)) [result addObject:a];
    return result;
}
- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path {
    for (UICollectionViewLayoutAttributes *a in self.nativeAttributes)
        if (a.representedElementCategory == UICollectionElementCategoryCell && [a.indexPath isEqual:path]) return a;
    return nil;
}
- (UICollectionViewLayoutAttributes *)layoutAttributesForSupplementaryViewOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)path {
    for (UICollectionViewLayoutAttributes *a in self.nativeAttributes)
        if (a.representedElementCategory == UICollectionElementCategorySupplementaryView && [a.indexPath isEqual:path]) return a;
    return nil;
}
- (CGSize)collectionViewContentSize { return self.nativeSize; }
@end
static BOOL fixtureAuthorized = YES;
static NSString *fixtureAccount = @"account";
static BOOL DKLicenseIsAuthorized(void) { return fixtureAuthorized; }
static NSString *DY778CurrentAccountID(void) { return fixtureAccount; }
BOOL DKProfileStudioStackApply(UICollectionView *, UICollectionViewCell *, UICollectionViewCell *, CGFloat);
void DKProfileStudioStackRestore(UICollectionView *);
NSString *DKProfileStudioStackStatus(UICollectionView *);
CGRect DKProfileStudioStackNativeFrame(UICollectionView *, UICollectionViewCell *);
CGFloat DKProfileStudioStackAddedHeight(UICollectionView *);
'''
RUNNER = r'''
static unsigned failures;
#define CHECK(value, message) do { if (!(value)) { fprintf(stderr,"FAIL %d: %s\n",__LINE__,message); failures++; } } while (0)
static NSIndexPath *Path(NSUInteger index) { return [NSIndexPath indexPathWithIndex:index]; }
static UICollectionViewLayoutAttributes *Attribute(NSUInteger index, CGRect rect, UICollectionElementCategory category) {
    UICollectionViewLayoutAttributes *a = [UICollectionViewLayoutAttributes new]; a.indexPath = Path(index); a.frame = rect; a.representedElementCategory = category; return a;
}
static UICollectionView *Collection(void) {
    UICollectionView *c = [UICollectionView new]; c.window = [NSObject new]; c.bounds = CGRectMake(0,0,390,600);
    c.scrollEnabled = c.applyFrames = YES; c.dataSource = [NSObject new]; c.delegate = [NSObject new];
    c.cells = [NSMutableDictionary dictionary];
    DKFixtureNativeLayout *layout = [DKFixtureNativeLayout new]; c.collectionViewLayout = layout; layout.collectionView = c; layout.nativeSize = CGSizeMake(390,600);
    layout.nativeAttributes = @[
        Attribute(0,CGRectMake(16,120,100,100),UICollectionElementCategoryCell),
        Attribute(1,CGRectMake(136,120,238,100),UICollectionElementCategoryCell),
        Attribute(2,CGRectMake(0,220,390,80),UICollectionElementCategoryCell),
        Attribute(3,CGRectMake(0,300,390,44),UICollectionElementCategorySupplementaryView),
        Attribute(4,CGRectMake(0,0,390,80),UICollectionElementCategorySupplementaryView)];
    for (NSUInteger i=0;i<3;i++) { UICollectionViewCell *cell = [UICollectionViewCell new]; cell.superview = c; c.cells[Path(i)] = cell; }
    [c layoutIfNeeded]; return c;
}
int main(void) {
    @autoreleasepool {
        UICollectionView *c = Collection(); DKFixtureNativeLayout *native = (id)c.collectionViewLayout;
        CHECK(DKProfileStudioStackApply(c,c.cells[Path(0)],c.cells[Path(1)],0),"side-by-side native layout must reserve and apply both rows");
        CHECK(c.collectionViewLayout == native && native.nativeAttributes[0].frame.size.width == 100,"adapter must preserve layout instance and cached native attributes");
        CHECK(c.cells[Path(0)].frame.size.width == 390 && c.cells[Path(1)].frame.origin.y == 232,"identity cells must have real full-width stacked frames");
        CHECK(c.cells[Path(2)].frame.origin.y == 332 && native.collectionViewContentSize.height == 712,"later cells and content size must move together");
        CHECK([native layoutAttributesForSupplementaryViewOfKind:@"header" atIndexPath:Path(3)].frame.origin.y == 412,"direct supplementary queries must share shifted coordinates");
        CHECK([native layoutAttributesForSupplementaryViewOfKind:@"header" atIndexPath:Path(4)].frame.origin.y == 0,"refresh/top headers must stay native");
        [native layoutAttributesForElementsInRect:CGRectMake(0,330,390,100)];
        CHECK(native.lastQuery.origin.y == 218 && native.lastQuery.size.height == 212,"visible queries must include native rows shifted in from above");
        __block NSUInteger callbacks = 0; __weak UICollectionView *weak = c;
        c.onIndexLookup = ^{ callbacks++; CHECK(callbacks <= 2,"identity recursion must be bounded"); CHECK(weak.collectionViewLayout.collectionViewContentSize.height == 600,"nested layout query must retain native size"); };
        CHECK(DKProfileStudioStackAddedHeight(c) == 112 && callbacks == 2,"outer identity may still succeed after bounded native reentry");
        c.onIndexLookup = nil;
        fixtureAccount = @"other"; CHECK(native.collectionViewContentSize.height == 600,"account change must fail open"); fixtureAccount = @"account";
        id source = c.dataSource; c.dataSource = [NSObject new]; CHECK(native.collectionViewContentSize.height == 600,"source change must fail open"); c.dataSource = source;
        DKProfileStudioStackRestore(c); [c layoutIfNeeded];
        CHECK(native.collectionViewContentSize.height == 600 && c.cells[Path(1)].frame.origin.y == 120,"restore must remove extra space and native frame changes");
        UICollectionView *other = Collection();
        CHECK(other.collectionViewLayout.collectionViewContentSize.height == 600,"unbound collection sharing the hooked class must remain native");
        DKFixtureNativeLayout *same = (id)other.collectionViewLayout;
        same.nativeAttributes = @[Attribute(0,CGRectMake(0,120,390,100),UICollectionElementCategoryCell),
            Attribute(2,CGRectMake(0,220,390,80),UICollectionElementCategoryCell)];
        [other layoutIfNeeded];
        CHECK(DKProfileStudioStackApply(other,other.cells[Path(0)],other.cells[Path(0)],250),"same-cell layout must reserve requested height");
        CHECK(other.cells[Path(0)].frame.size.height == 250,"same-cell reservation must be applied to the actual native cell");
        UICollectionView *clipped = Collection(); clipped.scrollEnabled = NO; clipped.clipsToBounds = YES;
        CHECK(!DKProfileStudioStackApply(clipped,clipped.cells[Path(0)],clipped.cells[Path(1)],0),"clipped nested container must not report success before it expands");
        CHECK(DKProfileStudioStackAddedHeight(clipped) == 112,"pending space must remain available for verified native height forwarding");
        clipped.bounds = CGRectMake(0,0,390,712);
        CHECK(DKProfileStudioStackApply(clipped,clipped.cells[Path(0)],clipped.cells[Path(1)],0),"native parent height propagation must complete pending layout");
        UICollectionView *ignored = Collection(); ignored.applyFrames = NO;
        CHECK(!DKProfileStudioStackApply(ignored,ignored.cells[Path(0)],ignored.cells[Path(1)],0),"attributes alone cannot claim success when native cell frames did not change");
    }
    if (failures) return 1;
    puts("Profile public layout regressions passed: native attributes, actual frames, pending height, same-cell reservation, identities and reentry"); return 0;
}
'''

def generated_source():
    source = SOURCE.read_text(encoding='utf-8')
    # UIKit and host dependencies are replaced by Foundation fixtures. Every
    # adapter method, state guard and geometry function remains production code.
    source = '\n'.join(line for line in source.splitlines()
                       if not line.startswith('#import "') or 'StackGeometry.h' in line)
    return PREAMBLE + source + RUNNER

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--emit-only', type=pathlib.Path)
    args = parser.parse_args()
    source = generated_source()
    if args.emit_only:
        args.emit_only.write_text(source,encoding='utf-8'); return
    if sys.platform != 'darwin':
        parser.error('runtime execution requires macOS; use --emit-only PATH for source validation')
    with tempfile.TemporaryDirectory(prefix='profile-stack-layout-') as directory:
        temp = pathlib.Path(directory); fixture = temp / 'fixture.m'; executable = temp / 'fixture'
        fixture.write_text(source,encoding='utf-8')
        subprocess.run(['clang','-fobjc-arc','-fblocks','-framework','Foundation','-framework','CoreGraphics',
                        '-I' + str(ROOT / 'src/Features/ProfileStudio'),str(fixture),'-o',str(executable)],check=True)
        subprocess.run([str(executable)],check=True)

if __name__ == '__main__':
    main()

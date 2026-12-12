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
@property(nonatomic) BOOL hidden;
@property(nonatomic) CGFloat alpha;
@property(nonatomic) CGAffineTransform transform;
@property(nonatomic, copy) NSArray<UIView *> *subviews;
- (BOOL)isDescendantOfView:(UIView *)view;
- (void)setNeedsLayout;
@end
@implementation UIView
- (instancetype)init {
    if ((self = [super init])) { _alpha = 1; _transform = CGAffineTransformIdentity; _subviews = @[]; }
    return self;
}
- (void)setFrame:(CGRect)frame { _frame = frame; _bounds.size = frame.size; }
- (BOOL)isDescendantOfView:(UIView *)view {
    for (UIView *parent = self; parent; parent = parent.superview) if (parent == view) return YES;
    return NO;
}
- (void)setNeedsLayout {}
@end
@interface AWEProfileHeaderMyProfileView : UIView
@property(nonatomic) BOOL fixtureMine;
@end
@implementation AWEProfileHeaderMyProfileView @end
// Native hierarchies retain their headers for as long as a collection is live.
static NSMutableArray<AWEProfileHeaderMyProfileView *> *fixtureHeaders;
static BOOL DKProfileStudioIsOwnHeader(UIView *header) {
    return [header isKindOfClass:AWEProfileHeaderMyProfileView.class] && ((AWEProfileHeaderMyProfileView *)header).fixtureMine;
}
static BOOL DKProfileStudioSamePage(UIView *scope, UIView *view) { return [view isDescendantOfView:scope]; }
@interface UIScrollView : UIView @end
@implementation UIScrollView @end
@interface UIControl : UIView @end
@implementation UIControl @end
@interface UICollectionViewCell : UIView
@property(nonatomic, strong) UIView *contentView;
@end
@implementation UICollectionViewCell
- (void)setFrame:(CGRect)frame { [super setFrame:frame]; self.contentView.frame = self.bounds; }
@end
@interface AWEProfileBaseHeaderCell : UICollectionViewCell @end
@implementation AWEProfileBaseHeaderCell @end
@interface UICollectionViewLayoutAttributes : NSObject <NSCopying>
@property(nonatomic, copy) NSIndexPath *indexPath;
@property(nonatomic) CGRect frame;
@property(nonatomic) UICollectionElementCategory representedElementCategory;
@property(nonatomic) NSInteger zIndex;
@end
@implementation UICollectionViewLayoutAttributes
- (id)copyWithZone:(NSZone *)zone {
    UICollectionViewLayoutAttributes *copy = [UICollectionViewLayoutAttributes new];
    copy.indexPath = self.indexPath; copy.frame = self.frame; copy.representedElementCategory = self.representedElementCategory; copy.zIndex = self.zIndex;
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
@interface UICollectionView : UIScrollView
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
@interface AWEProfileHeaderCollectionView : UICollectionView @end
@implementation AWEProfileHeaderCollectionView @end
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
CGRect DKProfileStudioStackBaseFrame(UICollectionView *, UICollectionViewCell *);
CGFloat DKProfileStudioStackAddedHeight(UICollectionView *);
BOOL DKProfileStudioStackSetAccessoryFrames(UICollectionView *, NSDictionary<NSIndexPath *, NSValue *> *);
CGFloat DKProfileStudioStackNativeHeight(UICollectionView *, CGFloat (^)(void));
'''
RUNNER = r'''
static unsigned failures;
#define CHECK(value, message) do { if (!(value)) { fprintf(stderr,"FAIL %d: %s\n",__LINE__,message); failures++; } } while (0)
static NSIndexPath *Path(NSUInteger index) { return [NSIndexPath indexPathWithIndex:index]; }
static UICollectionViewLayoutAttributes *Attribute(NSUInteger index, CGRect rect, UICollectionElementCategory category) {
    UICollectionViewLayoutAttributes *a = [UICollectionViewLayoutAttributes new]; a.indexPath = Path(index); a.frame = rect; a.representedElementCategory = category; return a;
}
static UICollectionView *DKFixtureCollectionOfClass(Class cls) {
    UICollectionView *c = [cls new]; c.window = [NSObject new]; c.bounds = CGRectMake(0,0,390,600);
    AWEProfileHeaderMyProfileView *header = [AWEProfileHeaderMyProfileView new]; header.fixtureMine = YES;
    if (!fixtureHeaders) fixtureHeaders = [NSMutableArray array]; [fixtureHeaders addObject:header];
    header.subviews = @[c]; c.superview = header;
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
static UICollectionView *DKFixtureCollection(void) { return DKFixtureCollectionOfClass(UICollectionView.class); }
static UICollectionView *DKFixtureOuterCollection(UICollectionView *inner, BOOL wrapper, BOOL sibling) {
    UICollectionView *outer = DKFixtureCollection();
    DKFixtureNativeLayout *layout = (id)outer.collectionViewLayout;
    layout.nativeAttributes = @[Attribute(0,CGRectMake(0,0,390,600),UICollectionElementCategoryCell),
        Attribute(2,CGRectMake(0,600,390,80),UICollectionElementCategoryCell)];
    layout.nativeSize = CGSizeMake(390,900);
    UICollectionViewCell *cell = outer.cells[Path(0)];
    cell.contentView = [UIView new]; cell.contentView.superview = cell; cell.subviews = @[cell.contentView];
    [outer layoutIfNeeded];
    inner.frame = CGRectMake(0,0,390,600); inner.scrollEnabled = NO; inner.clipsToBounds = YES;
    UIView *body = inner;
    if (wrapper) {
        body = [UIView new]; body.frame = inner.frame; body.subviews = @[inner]; inner.superview = body;
    }
    body.superview = cell.contentView; cell.contentView.subviews = @[body];
    if (sibling) {
        UIView *other = [UIView new]; other.frame = CGRectMake(0,0,10,10); other.superview = cell.contentView;
        cell.contentView.subviews = @[body,other];
    }
    return outer;
}
static NSValue *Frame(CGRect rect) { return [NSValue valueWithBytes:&rect objCType:@encode(CGRect)]; }
static void TestNonClippingHeader(void) {
    UICollectionView *inner = DKFixtureCollectionOfClass(AWEProfileHeaderCollectionView.class);
    UIView *header = inner.superview;
    UICollectionView *outer = DKFixtureOuterCollection(inner,NO,NO);
    UICollectionViewCell *cell = [AWEProfileBaseHeaderCell new]; cell.superview = outer; outer.cells[Path(0)] = cell;
    cell.contentView = [UIView new]; cell.contentView.superview = cell; [outer layoutIfNeeded];
    header.superview = cell.contentView; header.frame = cell.bounds; cell.contentView.subviews = @[header];
    UIView *cover = [UIView new]; cover.superview = header; cover.frame = CGRectMake(0,0,390,220);
    header.subviews = @[cover,inner]; inner.superview = header; inner.clipsToBounds = NO;
    inner.frame = CGRectMake(0,100,390,500);
    ((DKFixtureNativeLayout *)inner.collectionViewLayout).nativeSize = CGSizeMake(390,500);
    for (NSUInteger pass=0;pass<3;pass++) {
        if (pass == 2) header.frame = CGRectMake(0,0,390,600);
        CHECK(DKProfileStudioStackApply(inner,inner.cells[Path(0)],inner.cells[Path(1)],0),
              "non-clipping profile header with a cover must reserve its outer section");
        CHECK(inner.frame.size.height == 612 && inner.frame.origin.y == 100 && header.frame.size.height == 712 &&
              cell.frame.size.height == 712 && outer.cells[Path(2)].frame.origin.y == 712 && cover.frame.size.height == 220,
              "propagate only missing height through the cover offset, without accumulating or stretching the cover");
    }
    DKProfileStudioStackRestore(inner); [outer layoutIfNeeded];
    CHECK(inner.frame.size.height == 500 && header.frame.size.height == 600 && cell.frame.size.height == 600 &&
          outer.cells[Path(2)].frame.origin.y == 600,"restore all owned profile heights on disable");
    UIView *row = [UIView new]; row.superview = header; row.frame = CGRectMake(0,600,390,40);
    header.subviews = @[cover,inner,row];
    CHECK(!DKProfileStudioStackApply(inner,inner.cells[Path(0)],inner.cells[Path(1)],0) && cell.frame.size.height == 600,
          "an independent row below the native profile body cannot be overdrawn");
}
static UICollectionViewLayoutAttributes *Find(NSArray *attributes, NSUInteger index) {
    for (UICollectionViewLayoutAttributes *attribute in attributes)
        if (attribute.representedElementCategory == UICollectionElementCategoryCell && [attribute.indexPath isEqual:Path(index)]) return attribute;
    return nil;
}
static void TestAccessoryFrames(void) {
    UICollectionView *c = DKFixtureCollection(); DKFixtureNativeLayout *layout = (id)c.collectionViewLayout;
    UICollectionViewLayoutAttributes *stats = Attribute(2,CGRectMake(16,220,260,60),UICollectionElementCategoryCell);
    UICollectionViewLayoutAttributes *edit = Attribute(5,CGRectMake(284,480,90,60),UICollectionElementCategoryCell);
    layout.nativeAttributes = @[layout.nativeAttributes[0],layout.nativeAttributes[1],stats,edit];
    UICollectionViewCell *editCell = [UICollectionViewCell new]; editCell.superview = c; c.cells[Path(5)] = editCell;
    CHECK(DKProfileStudioStackApply(c,c.cells[Path(0)],c.cells[Path(1)],0),"accessory fixture must start with an active verified stack");
    CHECK(CGRectEqualToRect(DKProfileStudioStackBaseFrame(c,c.cells[Path(2)]),CGRectMake(16,332,260,60)),
          "statistics must start below the stacked nickname before their width is expanded");
    CGRect statFrame = CGRectMake(16,332,358,60), editFrame = CGRectMake(245,240,60,28);
    NSDictionary *frames = @{Path(2):Frame(statFrame),Path(5):Frame(editFrame)};
    CHECK(DKProfileStudioStackSetAccessoryFrames(c,frames),"verified stats/edit cells must accept bounded frame overrides");
    [c layoutIfNeeded];
    CHECK(CGRectEqualToRect(c.cells[Path(2)].frame,statFrame),"stats cell must receive its actual full-width native cell frame");
    CHECK(CGRectEqualToRect(DKProfileStudioStackBaseFrame(c,c.cells[Path(2)]),CGRectMake(16,332,260,60)),
          "a refreshed statistics row must not accumulate previous width or vertical offsets");
    CHECK(CGRectEqualToRect([layout layoutAttributesForItemAtIndexPath:Path(5)].frame,editFrame),"direct cell query must expose relocated edit frame");
    CHECK([layout layoutAttributesForItemAtIndexPath:Path(5)].zIndex >= 1,"relocated edit must remain above its underlying identity row");
    CHECK(CGRectEqualToRect(stats.frame,CGRectMake(16,220,260,60)) &&
        CGRectEqualToRect(edit.frame,CGRectMake(284,480,90,60)),"overrides must never mutate cached native attributes");
    NSArray *visible = [layout layoutAttributesForElementsInRect:CGRectMake(240,240,70,28)];
    CHECK(CGRectEqualToRect(Find(visible,5).frame,editFrame),"visible query must discover a mapped edit moved into the nickname band");
    CHECK(CGRectContainsRect(layout.lastQuery,edit.frame),"native query must include the original rectangle of a visible relocated accessory");
    CHECK(layout.collectionViewContentSize.height == 712,"accessory maps must not alter main stack geometry or content size");
    CHECK(DKProfileStudioStackNativeHeight(c,^CGFloat{ return layout.collectionViewContentSize.height; }) == 600,
        "native height bridge must suppress added content size exactly during its callback");
    CHECK(layout.collectionViewContentSize.height == 712,"native height bridge must restore interception after callback returns");
    @try { DKProfileStudioStackNativeHeight(c,^CGFloat{ @throw [NSException exceptionWithName:@"fixture" reason:nil userInfo:nil]; }); }
    @catch (__unused NSException *exception) {}
    CHECK(layout.collectionViewContentSize.height == 712,"native height bridge must restore interception after an exception");
    CHECK(!DKProfileStudioStackSetAccessoryFrames(c,@{Path(0):Frame(editFrame)}),"identity cell overrides must be rejected");
    CHECK(!DKProfileStudioStackSetAccessoryFrames(c,@{Path(99):Frame(editFrame)}),"missing native cells must be rejected");
    CHECK(!DKProfileStudioStackSetAccessoryFrames(c,@{Path(2):Frame(CGRectMake(-20,332,358,60))}),"accessories outside content width must be rejected");
    CHECK(!DKProfileStudioStackSetAccessoryFrames(c,@{Path(2):Frame(CGRectMake(16,700,358,60))}),"accessories outside full header content must be rejected");
    CHECK(!DKProfileStudioStackSetAccessoryFrames(c,@{Path(2):@42}),"non-rectangle values must be rejected");
    CHECK(!DKProfileStudioStackSetAccessoryFrames(c,@{Path(2):Frame(statFrame),Path(5):Frame(editFrame),Path(6):Frame(editFrame),Path(7):Frame(editFrame)}),
        "accessory map must remain bounded to three exact cells");
    CHECK(DKProfileStudioStackSetAccessoryFrames(c,@{}),"empty map must clear overrides");
    CHECK(CGRectEqualToRect([layout layoutAttributesForItemAtIndexPath:Path(2)].frame,CGRectMake(16,332,260,60)),
        "clearing must retain only the base stack movement of the original stats cell");
    CHECK(DKProfileStudioStackSetAccessoryFrames(c,frames),"accessories may reapply after explicit clear");
    fixtureAccount = @"other";
    CHECK(CGRectEqualToRect([layout layoutAttributesForItemAtIndexPath:Path(5)].frame,edit.frame),"different account must see completely native cell attributes");
    fixtureAccount = @"account";
    CHECK(CGRectEqualToRect([layout layoutAttributesForItemAtIndexPath:Path(5)].frame,CGRectMake(284,592,90,60)),
        "failed identity must discard accessory maps rather than resurrect them when the account returns");
    CHECK(DKProfileStudioStackSetAccessoryFrames(c,frames),"current identity may explicitly rebind accessory maps");
    id previousSource = c.dataSource; c.dataSource = [NSObject new];
    CHECK(CGRectEqualToRect([layout layoutAttributesForItemAtIndexPath:Path(5)].frame,edit.frame),"changed native data source must fail open and discard maps");
    c.dataSource = previousSource;
    CHECK(CGRectEqualToRect([layout layoutAttributesForItemAtIndexPath:Path(5)].frame,CGRectMake(284,592,90,60)),
        "restored data source must not silently revive an invalidated map");
    CHECK(DKProfileStudioStackSetAccessoryFrames(c,frames),"accessories can explicitly bind after data-source identity is restored");
    c.cells[Path(0)] = [UICollectionViewCell new]; c.cells[Path(0)].superview = c;
    CHECK(DKProfileStudioStackApply(c,c.cells[Path(0)],c.cells[Path(1)],0),"reused identity cell must permit stack rebinding");
    CHECK(CGRectEqualToRect([layout layoutAttributesForItemAtIndexPath:Path(5)].frame,CGRectMake(284,592,90,60)),
        "new native identity binding must clear prior accessory cells");
    CHECK(DKProfileStudioStackSetAccessoryFrames(c,frames),"new verified binding can explicitly request accessory frames");
    DKProfileStudioStackRestore(c);
    CHECK(CGRectEqualToRect([layout layoutAttributesForItemAtIndexPath:Path(5)].frame,edit.frame),"restore must remove mapped and stack attribute changes");
    CHECK(!DKProfileStudioStackSetAccessoryFrames(c,frames),"inactive restored stack must reject accessory writes");
    UICollectionView *unbound = DKFixtureCollection();
    CHECK(!DKProfileStudioStackSetAccessoryFrames(unbound,frames),"unbound collection sharing the hooked class must reject accessory writes");
    CHECK(CGRectEqualToRect([unbound.collectionViewLayout layoutAttributesForItemAtIndexPath:Path(2)].frame,CGRectMake(0,220,390,80)),
        "unbound collection must preserve native cell attributes");
}
static void TestSameCollectionReusedForAnotherProfile(void) {
    UICollectionView *c = DKFixtureCollection(); DKFixtureNativeLayout *layout = (id)c.collectionViewLayout;
    CHECK(DKProfileStudioStackApply(c,c.cells[Path(0)],c.cells[Path(1)],0),"own header fixture must initially stack");
    CHECK(DKProfileStudioStackSetAccessoryFrames(c,@{Path(2):Frame(CGRectMake(16,332,358,60))}),
        "own fixture must initially permit its stats accessory override");
    AWEProfileHeaderMyProfileView *header = (id)c.superview;
    header.fixtureMine = NO;
    CHECK(layout.collectionViewContentSize.height == 600 &&
        CGRectEqualToRect([layout layoutAttributesForItemAtIndexPath:Path(1)].frame,layout.nativeAttributes[1].frame),
        "same collection/source/cells reused for another user must immediately expose native size and frames before explicit restore");
    CHECK(!DKProfileStudioStackSetAccessoryFrames(c,@{Path(2):Frame(CGRectMake(16,332,358,60))}),
        "other-user reuse must reject fresh accessory writes despite unchanged account and cell binding");
    CHECK(!DKProfileStudioStackApply(c,c.cells[Path(0)],c.cells[Path(1)],0),
        "other-user reuse must reject subsequent stack reservation");
    header.fixtureMine = YES;
    CHECK(DKProfileStudioStackApply(c,c.cells[Path(0)],c.cells[Path(1)],0),"own page may explicitly reserve rows again after rebinding");
    CHECK(CGRectEqualToRect([layout layoutAttributesForItemAtIndexPath:Path(2)].frame,CGRectMake(0,332,390,80)),
        "returning to own page must not revive another presentation's discarded accessory map");
    UIView *replacement = [UIView new]; c.superview = replacement;
    CHECK(layout.collectionViewContentSize.height == 600,"moving a collection outside its bound own header must fail open immediately");
}
int main(void) {
    @autoreleasepool {
        TestAccessoryFrames();
        TestSameCollectionReusedForAnotherProfile();
        UICollectionView *c = DKFixtureCollection(); DKFixtureNativeLayout *native = (id)c.collectionViewLayout;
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
        UICollectionView *other = DKFixtureCollection();
        CHECK(other.collectionViewLayout.collectionViewContentSize.height == 600,"unbound collection sharing the hooked class must remain native");
        DKFixtureNativeLayout *same = (id)other.collectionViewLayout;
        same.nativeAttributes = @[Attribute(0,CGRectMake(0,120,390,100),UICollectionElementCategoryCell),
            Attribute(2,CGRectMake(0,220,390,80),UICollectionElementCategoryCell)];
        [other layoutIfNeeded];
        CHECK(DKProfileStudioStackApply(other,other.cells[Path(0)],other.cells[Path(0)],250),"same-cell layout must reserve requested height");
        CHECK(other.cells[Path(0)].frame.size.height == 250,"same-cell reservation must be applied to the actual native cell");
        UICollectionView *clipped = DKFixtureCollection(); clipped.scrollEnabled = NO; clipped.clipsToBounds = YES;
        CHECK(!DKProfileStudioStackApply(clipped,clipped.cells[Path(0)],clipped.cells[Path(1)],0),"clipped nested container must not report success before it expands");
        CHECK(DKProfileStudioStackAddedHeight(clipped) == 112,"pending space must remain available for verified native height forwarding");
        clipped.bounds = CGRectMake(0,0,390,712);
        CHECK(DKProfileStudioStackApply(clipped,clipped.cells[Path(0)],clipped.cells[Path(1)],0),"native parent height propagation must complete pending layout");

        // A top-level non-clipping header sized from a cached container height
        // never reserves the stacked rows, and the shifted rows would render
        // over the works area below. Waiting passes keep the space pending; a
        // container that never reserves must end in the native layout.
        UICollectionView *frozen = DKFixtureCollection(); frozen.scrollEnabled = NO;
        for (NSUInteger pass = 0; pass < 6; pass++)
            CHECK(!DKProfileStudioStackApply(frozen,frozen.cells[Path(0)],frozen.cells[Path(1)],0),
                  "a missing reservation must keep waiting instead of claiming success");
        CHECK(DKProfileStudioStackAddedHeight(frozen) == 112,"waiting passes must keep the pending height available");
        CHECK(!DKProfileStudioStackApply(frozen,frozen.cells[Path(0)],frozen.cells[Path(1)],0),
              "a container that never reserves must fall back to the native layout");
        CHECK(DKProfileStudioStackAddedHeight(frozen) == 0,"the rejected reservation must stop shifting native rows");
        [frozen layoutIfNeeded];
        CHECK(frozen.cells[Path(1)].frame.origin.y == 120,"the rejected reservation must restore native frames");
        CHECK([DKProfileStudioStackStatus(frozen) isEqualToString:@"原生页面未保留资料新增高度，保留原布局"],
              "the adapter must explain why the native layout was kept");
        CHECK(!DKProfileStudioStackApply(frozen,frozen.cells[Path(0)],frozen.cells[Path(1)],0) &&
              [DKProfileStudioStackStatus(frozen) isEqualToString:@"原生页面未保留资料新增高度，保留原布局"],
              "the rejected binding must not restart the broken reservation");
        // A changed native binding (reused collection, new identity cells) may
        // verify again and completes once the container actually reserves.
        frozen.cells[Path(0)] = [UICollectionViewCell new]; frozen.cells[Path(0)].superview = frozen;
        frozen.cells[Path(1)] = [UICollectionViewCell new]; frozen.cells[Path(1)].superview = frozen;
        frozen.cells[Path(2)] = [UICollectionViewCell new]; frozen.cells[Path(2)].superview = frozen;
        CHECK(!DKProfileStudioStackApply(frozen,frozen.cells[Path(0)],frozen.cells[Path(1)],0),
              "a changed binding may retry the reservation after a rejection");
        frozen.bounds = CGRectMake(0,0,390,712);
        CHECK(DKProfileStudioStackApply(frozen,frozen.cells[Path(0)],frozen.cells[Path(1)],0),
              "a changed binding that reserves must complete the stacked layout");
        CHECK(DKProfileStudioStackAddedHeight(frozen) == 112,"the retried binding must keep the stacked height");

        TestNonClippingHeader();
        UICollectionView *late = DKFixtureCollection(); late.scrollEnabled = NO;
        CHECK(!DKProfileStudioStackApply(late,late.cells[Path(0)],late.cells[Path(1)],0),
              "the first pass may still wait for the page container");
        late.bounds = CGRectMake(0,0,390,712);
        CHECK(DKProfileStudioStackApply(late,late.cells[Path(0)],late.cells[Path(1)],0),
              "a reservation that arrives during the wait must complete the stacked layout");
        CHECK(DKProfileStudioStackAddedHeight(late) == 112,"the completed reservation must keep the stacked height");
        UICollectionView *delayed = DKFixtureCollection(); delayed.scrollEnabled = NO;
        for (NSUInteger pass=0;pass<8;pass++)
            CHECK(!DKProfileStudioStackApply(delayed,delayed.cells[Path(0)],delayed.cells[Path(1)],0),"late page still lacks real bounds");
        delayed.bounds = CGRectMake(0,0,390,712);
        CHECK(DKProfileStudioStackApply(delayed,delayed.cells[Path(0)],delayed.cells[Path(1)],0),
              "native height arriving after rejection must recover without replacing either cell");
        UICollectionView *ignored = DKFixtureCollection(); ignored.applyFrames = NO;
        CHECK(!DKProfileStudioStackApply(ignored,ignored.cells[Path(0)],ignored.cells[Path(1)],0),"attributes alone cannot claim success when native cell frames did not change");
        UICollectionView *nested = DKFixtureCollection();
        UICollectionView *outer = DKFixtureOuterCollection(nested,YES,NO);
        CHECK(DKProfileStudioStackApply(nested,nested.cells[Path(0)],nested.cells[Path(1)],0),"verified single-body nested profile must reserve outer cell height before growing inner list");
        CHECK(nested.frame.size.height == 712 && nested.superview.frame.size.height == 712 &&
            outer.cells[Path(0)].frame.size.height == 712 && outer.cells[Path(2)].frame.origin.y == 712,
            "inner list, wrapper, outer cell and following rows must grow together exactly once");
        CHECK(DKProfileStudioStackApply(nested,nested.cells[Path(0)],nested.cells[Path(1)],0) && nested.frame.size.height == 712,
            "repeated native layout must not accumulate nested height");
        DKProfileStudioStackRestore(nested); [outer layoutIfNeeded]; [nested layoutIfNeeded];
        CHECK(nested.frame.size.height == 600 && nested.superview.frame.size.height == 600 && outer.cells[Path(0)].frame.size.height == 600,
            "restore must release owned parent reservation and wrapper heights");
        UICollectionView *mixed = DKFixtureCollection(); UICollectionView *mixedOuter = DKFixtureOuterCollection(mixed,NO,YES);
        CHECK(!DKProfileStudioStackApply(mixed,mixed.cells[Path(0)],mixed.cells[Path(1)],0) &&
            mixed.frame.size.height == 600 && mixedOuter.cells[Path(0)].frame.size.height == 600,
            "mixed native siblings cannot be resized as a single profile body");
        UICollectionView *deferred = DKFixtureCollection(); UICollectionView *deferredOuter = DKFixtureOuterCollection(deferred,NO,NO);
        deferredOuter.applyFrames = NO;
        CHECK(!DKProfileStudioStackApply(deferred,deferred.cells[Path(0)],deferred.cells[Path(1)],0) && deferred.frame.size.height == 600,
            "inner frame cannot grow before parent cell attributes are actually applied");
        deferredOuter.applyFrames = YES;
        CHECK(DKProfileStudioStackApply(deferred,deferred.cells[Path(0)],deferred.cells[Path(1)],0),
            "a pending owned parent can finish on a later native layout pass");
        UICollectionView *deep = DKFixtureCollection(); UICollectionView *middle = DKFixtureOuterCollection(deep,NO,NO);
        UICollectionView *grand = DKFixtureOuterCollection(middle,NO,NO);
        CHECK(DKProfileStudioStackApply(deep,deep.cells[Path(0)],deep.cells[Path(1)],0),
            "verified single-body height must propagate through multiple native collection cells");
        CHECK(deep.frame.size.height == 712 && middle.frame.size.height == 1012 && grand.cells[Path(0)].frame.size.height == 1012,
            "each nested layout must reserve its own complete shifted content exactly once");
        DKProfileStudioStackRestore(deep); [grand layoutIfNeeded]; [middle layoutIfNeeded];
        CHECK(deep.frame.size.height == 600 && middle.frame.size.height == 600 && grand.cells[Path(0)].frame.size.height == 600,
            "restoring the inner reservation must release only its owned ancestor reservations");
        UICollectionView *moved = DKFixtureCollection(); UICollectionView *oldOuter = DKFixtureOuterCollection(moved,YES,NO);
        CHECK(DKProfileStudioStackApply(moved,moved.cells[Path(0)],moved.cells[Path(1)],0),"initial parent reservation must apply before reparenting");
        UIView *oldWrapper = moved.superview;
        // Keep the same inner cells/source but put the whole collection in a
        // different real parent cell, as a native recycled header can do.
        UICollectionView *newOuter = DKFixtureOuterCollection(moved,NO,NO);
        oldWrapper.subviews = @[];
        CHECK(DKProfileStudioStackApply(moved,moved.cells[Path(0)],moved.cells[Path(1)],0),"reparented inner collection must bind the new height chain");
        [oldOuter layoutIfNeeded];
        CHECK(oldOuter.cells[Path(0)].frame.size.height == 600 && oldWrapper.frame.size.height == 600 &&
            newOuter.cells[Path(0)].frame.size.height == 712 && moved.frame.size.height == 712,
            "reparenting must release old parent frames and reserve only the new parent cell");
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

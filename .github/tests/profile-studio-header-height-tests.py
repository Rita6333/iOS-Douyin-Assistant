#!/usr/bin/env python3
"""Exercise the exact native header-section height bridge and native suppression.

Runtime requires macOS Foundation/CoreGraphics. --emit-only supports SDK checks.
"""
import argparse
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'src/Features/ProfileStudio/DKProfileStudioHeaderHeight.m'
PREAMBLE = r'''
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>
@interface UIResponder : NSObject
@property(nonatomic, weak) UIResponder *nextResponder;
@end
@implementation UIResponder @end
@interface UIView : UIResponder
@property(nonatomic, weak) UIView *superview;
@property(nonatomic, strong) NSMutableArray<UIView *> *subviews;
@property(nonatomic, strong) id window;
@property(nonatomic) CGRect frame, bounds;
- (BOOL)isDescendantOfView:(UIView *)view;
- (void)addSubview:(UIView *)view;
- (void)setNeedsLayout;
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view;
@end
@implementation UIView
- (instancetype)init { if ((self = [super init])) _subviews = [NSMutableArray array]; return self; }
- (id)window { return _window ?: self.superview.window; }
- (void)addSubview:(UIView *)view { [view.superview.subviews removeObjectIdenticalTo:view]; view.superview = self; if (!view.nextResponder) view.nextResponder = self; [self.subviews addObject:view]; }
- (BOOL)isDescendantOfView:(UIView *)view { for (UIView *node = self; node; node = node.superview) if (node == view) return YES; return NO; }
- (void)setNeedsLayout {}
- (CGPoint)origin { CGPoint p = CGPointZero; for (UIView *n = self; n; n = n.superview) { p.x += n.frame.origin.x - n.bounds.origin.x; p.y += n.frame.origin.y - n.bounds.origin.y; } return p; }
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view { CGPoint a = self.origin, b = view.origin; return CGRectOffset(rect,a.x-b.x,a.y-b.y); }
@end
@interface UIViewController : UIResponder
@property(nonatomic, strong) UIView *viewIfLoaded;
@property(nonatomic, weak) UIViewController *parentViewController;
@end
@implementation UIViewController @end
@interface UICollectionViewLayout : NSObject
@property(nonatomic) CGSize collectionViewContentSize;
@property(nonatomic) NSUInteger invalidations;
- (void)invalidateLayout;
@end
@implementation UICollectionViewLayout
- (void)invalidateLayout { self.invalidations++; }
@end
@interface UICollectionView : UIView
@property(nonatomic, strong) id dataSource, delegate;
@property(nonatomic, strong) UICollectionViewLayout *collectionViewLayout;
@end
@implementation UICollectionView @end
@interface UICollectionViewCell : UIView @end
@implementation UICollectionViewCell @end
@interface AWEProfileBaseHeaderCell : UICollectionViewCell @end
@implementation AWEProfileBaseHeaderCell @end
@interface AWEProfileBaseHeaderSectionController : NSObject
@property(nonatomic, strong) AWEProfileBaseHeaderCell *currentCell;
@end
@implementation AWEProfileBaseHeaderSectionController @end
static NSUInteger fixtureNativeDepth;
static BOOL fixtureOwn = YES, fixtureAuthorized = YES, fixtureThrows;
static CGFloat fixtureCachedHeight = -1;
static NSString *fixtureAccount = @"account";
static CGFloat DKProfileStudioStackNativeHeight(UICollectionView *inner, CGFloat (^query)(void)) { fixtureNativeDepth++; @try { return query(); } @finally { fixtureNativeDepth--; } }
static BOOL DKProfileStudioIsOwnHeader(UIView *header) { return fixtureOwn && header.window; }
static BOOL DKProfileStudioSamePage(UIView *scope, UIView *view) { return [view isDescendantOfView:scope]; }
static BOOL DKLicenseIsAuthorized(void) { return fixtureAuthorized; }
static NSString *DY778CurrentAccountID(void) { return fixtureAccount; }
@interface AWEProfileBaseContainerViewController : UIViewController
@property(nonatomic, strong) AWEProfileBaseHeaderSectionController *headerSectionController;
@property(nonatomic, strong) UICollectionView *awe_baseCollectionView;
@property(nonatomic) NSUInteger nativeCalls;
- (double)heightForSectionController:(id)section;
@end
@implementation AWEProfileBaseContainerViewController
- (double)heightForSectionController:(id)section {
    self.nativeCalls++;
    if (fixtureThrows) @throw [NSException exceptionWithName:@"fixture" reason:@"native" userInfo:nil];
    if (section != self.headerSectionController) return 333;
    return fixtureCachedHeight > 0 ? fixtureCachedHeight : 200 + (fixtureNativeDepth ? 0 : 80);
}
@end
'''
RUNNER = r'''
static unsigned failures;
#define CHECK(c,m) do { if (!(c)) { fprintf(stderr,"FAIL %d: %s\n",__LINE__,m); failures++; } } while (0)
int main(void) {
    @autoreleasepool {
        AWEProfileBaseContainerViewController *owner = [AWEProfileBaseContainerViewController new];
        owner.viewIfLoaded = [UIView new]; owner.viewIfLoaded.window = [NSObject new]; owner.viewIfLoaded.nextResponder = owner;
        UICollectionView *outer = [UICollectionView new]; outer.collectionViewLayout = [UICollectionViewLayout new];
        outer.dataSource = [NSObject new]; outer.delegate = [NSObject new]; [owner.viewIfLoaded addSubview:outer]; owner.awe_baseCollectionView = outer;
        AWEProfileBaseHeaderCell *cell = [AWEProfileBaseHeaderCell new]; cell.bounds = CGRectMake(0,0,390,200); [outer addSubview:cell];
        owner.headerSectionController = [AWEProfileBaseHeaderSectionController new]; owner.headerSectionController.currentCell = cell;
        UIView *header = [UIView new]; header.bounds = CGRectMake(0,0,390,200); [cell addSubview:header];
        UICollectionView *inner = [UICollectionView new]; inner.bounds = CGRectMake(0,0,390,200); inner.collectionViewLayout = [UICollectionViewLayout new];
        inner.collectionViewLayout.collectionViewContentSize = CGSizeMake(390,280); [header addSubview:inner];
        CHECK(!DKProfileStudioHeaderHeightReserve(header,inner,80),"first reservation must wait for native section height");
        CHECK(fabs([owner heightForSectionController:owner.headerSectionController]-280)<.001,"native height suppression must avoid adding the extra height twice");
        CHECK(fixtureNativeDepth == 0,"native size suppression depth must unwind");
        CHECK(!DKProfileStudioHeaderHeightReserve(header,inner,80),"a returned height alone cannot claim bounds were expanded");
        CHECK(fabs([owner heightForSectionController:owner.headerSectionController]-280)<.001,"native-height recache must not add the reservation twice");
        CHECK(fabs([owner heightForSectionController:owner.headerSectionController]-280)<.001,"repeated cached native height must remain stable");
        fixtureCachedHeight = 280;
        CHECK(fabs([owner heightForSectionController:owner.headerSectionController]-280)<.001,"already-augmented UIKit cache must not receive a second height addition");
        fixtureCachedHeight = -1;
        cell.bounds = header.bounds = inner.bounds = CGRectMake(0,0,390,280);
        CHECK(DKProfileStudioHeaderHeightReserve(header,inner,80),"actual native cell and inner bounds confirm reservation");
        CHECK(fabs([owner heightForSectionController:[NSObject new]]-333)<.001,"unrelated section must keep native result");
        fixtureThrows = YES;
        @try { [owner heightForSectionController:owner.headerSectionController]; } @catch (__unused NSException *e) {}
        fixtureThrows = NO; CHECK(fixtureNativeDepth == 0,"native exception must restore suppression depth");
        CHECK(fabs([owner heightForSectionController:owner.headerSectionController]-280)<.001,"bridge remains callable after native exception");
        fixtureOwn = NO;
        CHECK(!DKProfileStudioHeaderHeightReserve(header,inner,80),"other-user page must revoke its reservation");
        CHECK(fabs([owner heightForSectionController:owner.headerSectionController]-280)<.001,"revoked bridge keeps original height callback");
        fixtureOwn = YES; [owner heightForSectionController:owner.headerSectionController];
        CHECK(!DKProfileStudioHeaderHeightReserve(header,inner,80),"new reservation waits for its own native query");
        [owner heightForSectionController:owner.headerSectionController];
        fixtureAccount = @"switched";
        CHECK(fabs([owner heightForSectionController:owner.headerSectionController]-280)<.001,"switched-account callback must remain native");
        fixtureAccount = @"account";
        CHECK(!DKProfileStudioHeaderHeightReserve(header,inner,80),"changed-account rebinding needs fresh native query");
        [owner heightForSectionController:owner.headerSectionController];
        owner.headerSectionController.currentCell = [AWEProfileBaseHeaderCell new];
        CHECK(!DKProfileStudioHeaderHeightReserve(header,inner,80),"reused native section cell invalidates exact binding");
        CHECK(outer.collectionViewLayout.invalidations > 0,"reserve and restore must request native layout updates");
        fixtureAccount = @"account"; fixtureOwn = YES; owner.headerSectionController.currentCell = cell;
        [inner addSubview:[UIView new]];
        CHECK(!DKProfileStudioHeaderHeightReserve(header,inner,80),"restored bridge must bind afresh before native recalculation");
        inner.dataSource = [NSObject new];
        CHECK(!DKProfileStudioHeaderHeightReserve(header,inner,80),"changed inner data source must revoke reservation");
    }
    if (failures) return 1;
    puts("Header height bridge passed: exact section binding, pending bounds, native suppression, exception, account and reuse"); return 0;
}
'''


def generated_source():
    source = '\n'.join(line for line in SOURCE.read_text(encoding='utf-8').splitlines() if not line.startswith('#import'))
    return PREAMBLE + source + RUNNER


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--emit-only', type=pathlib.Path)
    args = parser.parse_args()
    source = generated_source()
    if args.emit_only:
        args.emit_only.write_text(source, encoding='utf-8')
        return
    if sys.platform != 'darwin':
        parser.error('runtime requires macOS; use --emit-only PATH for source validation')
    with tempfile.TemporaryDirectory(prefix='profile-header-height-tests-') as directory:
        path = pathlib.Path(directory)
        fixture, executable = path / 'fixture.m', path / 'fixture'
        fixture.write_text(source, encoding='utf-8')
        subprocess.run(['clang', '-fobjc-arc', '-fblocks', '-framework', 'Foundation', '-framework', 'CoreGraphics', str(fixture), '-o', str(executable)], check=True)
        subprocess.run([str(executable)], check=True)


if __name__ == '__main__':
    main()

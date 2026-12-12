#!/usr/bin/env python3
"""Exercise production profile identity placement with Foundation view fixtures.

Requires macOS Foundation/CoreGraphics to execute. --emit-only PATH emits the
same source for iOS SDK syntax validation on other hosts.
"""
import argparse
import pathlib
import re
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'src/Features/ProfileStudio/DKProfileStudioLayout.xm'
ROW_GEOMETRY = ROOT / 'src/Features/ProfileStudio/DKProfileStudioRowGeometry.h'

PREAMBLE = r'''
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

@interface UIView : NSObject
@property(nonatomic, weak) UIView *superview;
@property(nonatomic, strong) NSMutableArray<UIView *> *subviews;
@property(nonatomic) CGRect frame, bounds;
@property(nonatomic) CGAffineTransform transform;
@property(nonatomic) BOOL hidden, clipsToBounds;
@property(nonatomic) CGFloat alpha;
@property(nonatomic) BOOL fixtureHasAdjustment;
@property(nonatomic) CGAffineTransform fixtureBase, fixtureApplied;
@property(nonatomic, copy) NSArray *gestureRecognizers;
- (void)addSubview:(UIView *)view;
- (BOOL)isDescendantOfView:(UIView *)view;
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view;
@end
@implementation UIView
- (instancetype)init {
    if ((self = [super init])) { _subviews = [NSMutableArray array]; _alpha = 1; _transform = CGAffineTransformIdentity; }
    return self;
}
- (void)addSubview:(UIView *)view { [self.subviews addObject:view]; view.superview = self; }
- (BOOL)isDescendantOfView:(UIView *)view {
    for (UIView *node = self; node; node = node.superview) if (node == view) return YES;
    return NO;
}
- (CGPoint)fixtureGlobalPoint:(CGPoint)point {
    for (UIView *node = self; node; node = node.superview) {
        point.x -= CGRectGetMidX(node.bounds); point.y -= CGRectGetMidY(node.bounds);
        point = CGPointApplyAffineTransform(point, node.transform);
        point.x += CGRectGetMidX(node.frame); point.y += CGRectGetMidY(node.frame);
    }
    return point;
}
- (CGPoint)fixtureLocalPoint:(CGPoint)point {
    NSMutableArray *ancestors = [NSMutableArray array];
    for (UIView *node = self; node; node = node.superview) [ancestors addObject:node];
    for (UIView *node in ancestors.reverseObjectEnumerator) {
        point.x -= CGRectGetMidX(node.frame); point.y -= CGRectGetMidY(node.frame);
        point = CGPointApplyAffineTransform(point, CGAffineTransformInvert(node.transform));
        point.x += CGRectGetMidX(node.bounds); point.y += CGRectGetMidY(node.bounds);
    }
    return point;
}
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view {
    CGPoint points[] = {rect.origin, CGPointMake(CGRectGetMaxX(rect), CGRectGetMinY(rect)),
        CGPointMake(CGRectGetMinX(rect), CGRectGetMaxY(rect)), CGPointMake(CGRectGetMaxX(rect), CGRectGetMaxY(rect))};
    CGFloat left = INFINITY, right = -INFINITY, top = INFINITY, bottom = -INFINITY;
    for (NSUInteger index = 0; index < 4; index++) {
        CGPoint point = [view fixtureLocalPoint:[self fixtureGlobalPoint:points[index]]];
        if (!isfinite(point.x) || !isfinite(point.y)) return CGRectMake(NAN, NAN, NAN, NAN);
        left = MIN(left, point.x); right = MAX(right, point.x); top = MIN(top, point.y); bottom = MAX(bottom, point.y);
    }
    return CGRectMake(left, top, right - left, bottom - top);
}
@end
@interface UICollectionViewCell : UIView
@property(nonatomic, strong) UIView *contentView;
@end
@implementation UICollectionViewCell @end
@interface UIImageView : UIView @end
@implementation UIImageView @end
@interface UIControl : UIView @end
@implementation UIControl @end
@interface UIVisualEffectView : UIView @end
@implementation UIVisualEffectView @end
@interface UILabel : UIView
@property(nonatomic, copy) NSString *text;
@property(nonatomic, copy) NSAttributedString *attributedText;
@property(nonatomic) NSInteger numberOfLines;
@property(nonatomic) CGRect fixtureTextRect;
- (CGRect)textRectForBounds:(CGRect)bounds limitedToNumberOfLines:(NSInteger)lines;
@end
@implementation UILabel
- (CGRect)textRectForBounds:(CGRect)bounds limitedToNumberOfLines:(NSInteger)lines { return self.fixtureTextRect; }
@end
@interface DKPSLState : NSObject
@property(nonatomic, weak) UICollectionViewCell *nameCell;
@property(nonatomic, strong) NSArray<UIView *> *detailRows;
@end
@implementation DKPSLState @end

static BOOL DKProfileStudioSamePage(UIView *scope, UIView *view) { return [view isDescendantOfView:scope]; }

// Mirror DKViewAdjust's baseline semantics so placement is exercised against
// native translations, replacement transforms and repeated application.
static BOOL FixtureTransformEqual(CGAffineTransform left, CGAffineTransform right) {
    return fabs(left.a-right.a)<.0005 && fabs(left.b-right.b)<.0005 && fabs(left.c-right.c)<.0005 &&
        fabs(left.d-right.d)<.0005 && fabs(left.tx-right.tx)<.05 && fabs(left.ty-right.ty)<.05;
}
static void DKAdjustTransform(UIView *view, CGAffineTransform delta) {
    if (!view) return;
    CGAffineTransform original = view.transform;
    if (view.fixtureHasAdjustment && FixtureTransformEqual(view.transform, view.fixtureApplied)) original = view.fixtureBase;
    if (FixtureTransformEqual(delta, CGAffineTransformIdentity)) {
        if (view.fixtureHasAdjustment) view.transform = original;
        view.fixtureHasAdjustment = NO; return;
    }
    view.fixtureBase = original; view.fixtureApplied = CGAffineTransformConcat(original, delta);
    view.fixtureHasAdjustment = YES; view.transform = view.fixtureApplied;
}
'''

RUNNER = r'''
static unsigned failures;
#define CHECK(value, message) do { if (!(value)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, message); failures++; } } while (0)
static UIView *View(Class cls, CGRect frame) {
    UIView *view = [cls new]; view.frame = frame; view.bounds = CGRectMake(0, 0, frame.size.width, frame.size.height); return view;
}
static UICollectionViewCell *Cell(CGFloat height) {
    UICollectionViewCell *cell = (id)View(UICollectionViewCell.class, CGRectMake(0, 0, 390, height));
    cell.contentView = View(UIView.class, cell.bounds); [cell addSubview:cell.contentView]; return cell;
}
static UILabel *Label(UIView *parent, CGRect frame, CGRect textRect) {
    UILabel *label = (id)View(UILabel.class, frame); label.text = @"初逢雨"; label.fixtureTextRect = textRect;
    label.numberOfLines = 1; [parent addSubview:label]; return label;
}
static void TestIndependentBranches(void) {
    UICollectionViewCell *cell = Cell(280);
    UIView *avatar = View(UIView.class, CGRectMake(16, 0, 100, 110)); [cell.contentView addSubview:avatar];
    UIImageView *anchor = (id)View(UIImageView.class, CGRectMake(0, 0, 100, 100)); [avatar addSubview:anchor];
    UIControl *badge = (id)View(UIControl.class, CGRectMake(70, 72, 25, 25)); [avatar addSubview:badge];
    UIView *name = View(UIView.class, CGRectMake(136, 0, 230, 100)); [cell.contentView addSubview:name];
    UILabel *label = Label(name, CGRectMake(0, 0, 230, 30), CGRectMake(0, 0, 80, 30));
    CHECK(DKPSLIndependentBranch(anchor,label,cell.contentView) == avatar, "avatar branch must include its badge and exclude the name");
    CHECK(DKPSLIndependentBranch(label,anchor,cell.contentView) == name, "name branch must exclude the avatar");
    CHECK(DKPSLIndependentBranch(cell.contentView,label,cell.contentView) == nil, "common content view cannot be moved as an independent branch");
    UIView *outside = View(UIView.class, CGRectMake(0,0,10,10));
    CHECK(DKPSLIndependentBranch(outside,label,cell.contentView) == nil, "view outside boundary must be rejected");
}
static void TestVisibleCenterAndRestore(void) {
    UICollectionViewCell *cell = Cell(320);
    UIView *avatar = View(UIView.class, CGRectMake(18, 8, 100, 100)); [cell.contentView addSubview:avatar];
    UIImageView *image = (id)View(UIImageView.class, avatar.bounds); [avatar addSubview:image];
    avatar.transform = CGAffineTransformMakeTranslation(5,3);
    CGAffineTransform native = avatar.transform;
    CHECK(DKPSLPlace(avatar,image,nil,cell,12,NO), "left-aligned avatar must be placed in its reserved row");
    CGRect rect = [image convertRect:image.bounds toView:cell];
    CHECK(fabs(CGRectGetMidX(rect)-195)<.001 && fabs(CGRectGetMinY(rect)-12)<.001, "actual avatar circle must be horizontally centered");
    CGAffineTransform first = avatar.transform;
    CHECK(DKPSLPlace(avatar,image,nil,cell,12,NO) && FixtureTransformEqual(first, avatar.transform), "repeated placement must not accumulate transforms");
    DKAdjustTransform(avatar,CGAffineTransformIdentity);
    CHECK(FixtureTransformEqual(native,avatar.transform), "disabling placement must restore the native translation");

    UIView *name = View(UIView.class, CGRectMake(136, 120, 238, 80)); [cell.contentView addSubview:name];
    UILabel *label = Label(name, CGRectMake(0,0,238,32), CGRectMake(0,2,84,28));
    CHECK(DKPSLPlace(name,label,nil,cell,130,YES), "wide left-aligned name container must place actual glyphs");
    CGRect ink = DKPSLInkRect(label,cell);
    CHECK(fabs(CGRectGetMidX(ink)-195)<.001, "name glyphs must be centered independently of the wide UILabel bounds");
    CHECK(fabs(CGRectGetMinY(ink)-130)<.001, "name visible ink must begin at the reserved top");
    CHECK(CGRectGetMidX([label convertRect:label.bounds toView:cell]) > 250, "fixture must distinguish text ink from container center");

    label.text = nil; label.attributedText = [[NSAttributedString alloc] initWithString:@"初逢雨"];
    CHECK(fabs(CGRectGetWidth(DKPSLInkRect(label,cell))-84)<.001, "attributed names must use the real text rectangle");
    label.hidden = YES;
    CHECK(CGRectEqualToRect(DKPSLInkRect(name,cell),[name convertRect:name.bounds toView:cell]), "empty visible groups must use their bounds fallback");
}
static void TestNativeTransformsAndClipping(void) {
    UICollectionViewCell *cell = Cell(300);
    UIView *group = View(UIView.class, CGRectMake(16,0,100,100)); [cell.contentView addSubview:group];
    UIImageView *image = (id)View(UIImageView.class, group.bounds); [group addSubview:image];
    group.transform = CGAffineTransformMakeScale(.8,.8);
    CHECK(!DKPSLPlace(group,image,nil,cell,12,NO), "native scale transition must not be overridden");
    CHECK(fabs(group.transform.a-.8)<.001, "rejecting scale must retain native transform");
    group.transform = CGAffineTransformIdentity; cell.contentView.transform = CGAffineTransformMakeRotation(.1);
    CHECK(!DKPSLPlace(group,image,nil,cell,12,NO), "native ancestor rotation must be rejected");
    cell.contentView.transform = CGAffineTransformIdentity;

    UIView *clip = View(UIView.class, CGRectMake(0,0,110,120)); clip.clipsToBounds = YES;
    [cell.contentView addSubview:clip]; [group.superview.subviews removeObject:group]; [clip addSubview:group];
    CHECK(!DKPSLPlace(group,image,nil,cell,12,NO), "moving ink outside an actual clipping ancestor must be rejected");
    clip.clipsToBounds = NO;
    CHECK(DKPSLPlace(group,image,nil,cell,12,NO), "the same overflow must work when native ancestors do not clip");
    DKAdjustTransform(group,CGAffineTransformIdentity);
    UIControl *badge = (id)View(UIControl.class, CGRectMake(300,10,24,24)); [cell.contentView addSubview:badge];
    CHECK(!DKPSLPlace(group,image,badge,cell,12,NO), "separate badge must be handled independently rather than silently left behind");
    CHECK(!DKPSLPlace(group,image,nil,cell,280,NO), "placement beyond reserved cell height must be rejected");
}
static void ResetDetailRows(DKPSLState *state, UIView *group) {
    for (UIView *row in state.detailRows) DKAdjustTransform(row,CGAffineTransformIdentity);
    state.detailRows = nil; DKAdjustTransform(group,CGAffineTransformIdentity);
}
static CGRect UnionInk(UIView *left, UIView *right, UIView *cell) {
    return CGRectUnion(DKPSLInkRect(left,cell),DKPSLInkRect(right,cell));
}
static void TestDetailRowsAndLongAccountID(void) {
    UICollectionViewCell *cell = Cell(300);
    UIView *group = View(UIView.class,CGRectMake(136,120,238,120)); [cell.contentView addSubview:group];
    // A native name-container view is a wrapper, not a single text band.
    UIView *nameContainer = View(UIView.class,group.bounds); [group addSubview:nameContainer];
    UILabel *nickname = Label(nameContainer,CGRectMake(0,0,70,24),CGRectMake(0,0,70,24));
    UIControl *edit = (id)View(UIControl.class,CGRectMake(80,0,46,24)); [nameContainer addSubview:edit];
    UILabel *account = Label(nameContainer,CGRectMake(0,34,300,20),CGRectMake(0,0,300,20));
    UILabel *biography = Label(nameContainer,CGRectMake(0,65,238,20),CGRectMake(0,0,180,20));
    UILabel *hidden = Label(nameContainer,CGRectMake(0,92,238,20),CGRectMake(0,0,238,20)); hidden.hidden = YES;
    UIView *decoration = View(UIVisualEffectView.class,group.bounds); [group addSubview:decoration];
    NSArray *branches = DKPSLDetailBranchesAtDepth(group,nameContainer,0);
    CHECK(branches.count == 4 && [branches containsObject:nickname] && [branches containsObject:account],
          "name wrapper must split into native nickname/edit, account ID and biography rows without hidden or material views");
    // A nickname-only horizontal translation would push the long ID out of
    // the reserved cell, reproducing the previous failed centered layout.
    CHECK(!DKPSLPlace(group,nickname,nil,cell,130,YES),"nickname-only placement must expose the long-ID overflow fixture");
    DKAdjustTransform(group,CGAffineTransformIdentity);
    DKPSLState *state = [DKPSLState new]; state.nameCell = cell;
    CHECK(DKPSLCenterDetailRows(state,group,nameContainer),"each valid row must be centered before the whole group is placed");
    CHECK(DKPSLPlace(group,group,nil,cell,130,YES),"centered composite must fit even when nickname-only placement did not");
    CHECK(fabs(CGRectGetMidX(UnionInk(nickname,edit,cell))-195)<.001,
          "nickname plus its adjacent edit control must share a centered band");
    CHECK(fabs(nickname.transform.tx-edit.transform.tx)<.001,"native gap between nickname and edit must be preserved");
    CHECK(fabs(CGRectGetMidX(DKPSLInkRect(account,cell))-195)<.001 &&
          fabs(CGRectGetMidX(DKPSLInkRect(biography,cell))-195)<.001,
          "account ID and biography must center independently rather than inheriting nickname translation");
    CGAffineTransform firstNickname = nickname.transform, firstAccount = account.transform, firstGroup = group.transform;
    ResetDetailRows(state,group);
    CHECK(FixtureTransformEqual(nickname.transform,CGAffineTransformIdentity) &&
          FixtureTransformEqual(account.transform,CGAffineTransformIdentity),"restoring rows must recover native transforms");
    CHECK(DKPSLCenterDetailRows(state,group,nameContainer) && DKPSLPlace(group,group,nil,cell,130,YES),
          "refresh must reapply independent centering from restored native geometry");
    CHECK(FixtureTransformEqual(firstNickname,nickname.transform) && FixtureTransformEqual(firstAccount,account.transform) &&
          FixtureTransformEqual(firstGroup,group.transform),"repeated refresh must not accumulate row or group translations");
    ResetDetailRows(state,group);
}
static void TestDetailTransactionRejectsWholeGroup(void) {
    UICollectionViewCell *cell = Cell(240);
    UIView *group = View(UIView.class,CGRectMake(0,20,390,180)); [cell.contentView addSubview:group];
    UILabel *nickname = Label(group,CGRectMake(16,0,70,24),CGRectMake(0,0,70,24));
    UIControl *edit = (id)View(UIControl.class,CGRectMake(96,0,44,24)); [group addSubview:edit];
    UIView *clip = View(UIView.class,CGRectMake(0,40,120,24)); clip.clipsToBounds = YES; [group addSubview:clip];
    UILabel *account = Label(clip,CGRectMake(16,0,90,20),CGRectMake(0,0,90,20));
    DKPSLState *state = [DKPSLState new]; state.nameCell = cell;
    CHECK(!DKPSLCenterDetailRows(state,group,nickname),"clipped account row must reject the complete centering transaction");
    CHECK(!state.detailRows.count && FixtureTransformEqual(nickname.transform,CGAffineTransformIdentity) &&
          FixtureTransformEqual(edit.transform,CGAffineTransformIdentity) && FixtureTransformEqual(account.transform,CGAffineTransformIdentity),
          "a rejected late branch must not leave nickname or edit partially shifted");
    clip.clipsToBounds = NO; edit.transform = CGAffineTransformMakeScale(.8,.8);
    CGAffineTransform nativeEdit = edit.transform;
    CHECK(!DKPSLCenterDetailRows(state,group,nickname),"native edit transition must reject the group before any branch moves");
    CHECK(FixtureTransformEqual(nickname.transform,CGAffineTransformIdentity) && FixtureTransformEqual(edit.transform,nativeEdit),
          "failed transaction must preserve both earlier rows and the native scaled edit control");
}
static void TestDetailBranchBoundsAndNativeControls(void) {
    UICollectionViewCell *cell = Cell(240);
    UIControl *nativeRow = (id)View(UIControl.class,CGRectMake(16,0,150,24)); [cell.contentView addSubview:nativeRow];
    Label(nativeRow,CGRectMake(0,0,70,24),CGRectMake(0,0,70,24));
    UIControl *edit = (id)View(UIControl.class,CGRectMake(90,0,44,24)); [nativeRow addSubview:edit];
    NSArray *branches = DKPSLDetailBranchesAtDepth(cell.contentView,nativeRow,0);
    CHECK(branches.count == 1 && branches.firstObject == nativeRow,"one native control's nested recognizers must move as an intact hit region");
    UIView *deep = View(UIView.class,CGRectMake(0,0,390,200)); [cell.contentView addSubview:deep];
    for (NSUInteger i = 0; i < 10; i++) {
        UIView *child = View(UIView.class,deep.bounds); [deep addSubview:child]; deep = child;
    }
    Label(deep,CGRectMake(16,80,100,20),CGRectMake(0,0,100,20));
    CHECK(DKPSLDetailBranchesAtDepth(cell.contentView,nativeRow,0) == nil,"unknown excessively deep native wrappers must reject traversal safely");
}
int main(void) {
    @autoreleasepool {
        TestIndependentBranches(); TestVisibleCenterAndRestore(); TestNativeTransformsAndClipping();
        TestDetailRowsAndLongAccountID(); TestDetailTransactionRejectsWholeGroup(); TestDetailBranchBoundsAndNativeControls();
    }
    if (failures) return 1;
    puts("Profile placement passed: independent rows, nickname/edit bands, long IDs, transactional clipping guards, restoration and repeated refresh");
    return 0;
}
'''


def generated_source():
    source = SOURCE.read_text(encoding='utf-8')
    pieces = []
    for signature in ['static BOOL DKPSLFiniteRect(', 'static NSArray<UIView *> *DKPSLSubtree(',
                      'static UIView *DKPSLIndependentBranch(', 'static CGRect DKPSLInkRect(', 'static BOOL DKPSLPlace(',
                      'static NSArray<UIView *> *DKPSLDetailBranchesAtDepth(', 'static BOOL DKPSLCenterDetailRows(']:
        definition = re.search(re.escape(signature) + r'[^;{}]*[{]', source)
        if definition is None:
            raise ValueError(f'Production function definition not found: {signature}')
        start = definition.start()
        end = source.index('\n}', start) + len('\n}')
        pieces.append(source[start:end])
    return PREAMBLE + ROW_GEOMETRY.read_text(encoding='utf-8') + '\n'.join(pieces) + RUNNER


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--emit-only', type=pathlib.Path)
    args = parser.parse_args()
    source = generated_source()
    if args.emit_only:
        args.emit_only.write_text(source, encoding='utf-8'); return
    if sys.platform != 'darwin':
        parser.error('runtime execution requires macOS; use --emit-only PATH for source validation')
    with tempfile.TemporaryDirectory(prefix='profile-placement-tests-') as directory:
        path = pathlib.Path(directory); fixture = path / 'fixture.m'; executable = path / 'fixture'
        fixture.write_text(source, encoding='utf-8')
        subprocess.run(['clang', '-fobjc-arc', '-fblocks', '-framework', 'Foundation', '-framework', 'CoreGraphics',
                        str(fixture), '-o', str(executable)], check=True)
        subprocess.run([str(executable)], check=True)


if __name__ == '__main__':
    main()

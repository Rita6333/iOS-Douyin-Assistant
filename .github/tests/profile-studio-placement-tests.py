#!/usr/bin/env python3
"""Exercise production profile identity placement with Foundation view fixtures.

Requires macOS Foundation/CoreGraphics to execute. --emit-only PATH emits the
same source for iOS SDK syntax validation on other hosts.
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
int main(void) {
    @autoreleasepool { TestIndependentBranches(); TestVisibleCenterAndRestore(); TestNativeTransformsAndClipping(); }
    if (failures) return 1;
    puts("Profile placement passed: independent branches, visible text centering, native transforms, restoration and clipping");
    return 0;
}
'''


def generated_source():
    source = SOURCE.read_text(encoding='utf-8')
    pieces = []
    for signature in ['static BOOL DKPSLFiniteRect(', 'static NSArray<UIView *> *DKPSLSubtree(',
                      'static UIView *DKPSLIndependentBranch(', 'static CGRect DKPSLInkRect(', 'static BOOL DKPSLPlace(']:
        start = source.index(signature)
        end = source.index('\n}', start) + len('\n}')
        pieces.append(source[start:end])
    return PREAMBLE + '\n'.join(pieces) + RUNNER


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

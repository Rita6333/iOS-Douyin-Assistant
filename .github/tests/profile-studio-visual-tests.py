#!/usr/bin/env python3
"""Exercise real profile root selection and statistics bounds with view fixtures.

Requires macOS Foundation/CoreGraphics for execution. --emit-only PATH emits
the Objective-C fixture for an iOS SDK syntax check on other hosts.
"""
import argparse
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'src/Features/ProfileStudio/DKProfileStudio.m'

PREAMBLE = r'''
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

@interface UIResponder : NSObject
@property(nonatomic, weak) UIResponder *nextResponder;
@end
@implementation UIResponder @end
@interface UIView : UIResponder
@property(nonatomic, weak) UIView *superview;
@property(nonatomic, strong) NSMutableArray<UIView *> *subviews;
@property(nonatomic) CGRect frame, bounds;
@property(nonatomic) BOOL hidden;
@property(nonatomic) CGFloat alpha;
- (void)addSubview:(UIView *)view;
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view;
- (BOOL)isDescendantOfView:(UIView *)view;
@end
@implementation UIView
- (instancetype)init {
    if ((self = [super init])) { _subviews = [NSMutableArray array]; _alpha = 1; }
    return self;
}
- (void)addSubview:(UIView *)view {
    [self.subviews addObject:view]; view.superview = self;
    if (!view.nextResponder) view.nextResponder = self;
}
- (BOOL)isDescendantOfView:(UIView *)view {
    for (UIView *node = self; node; node = node.superview) if (node == view) return YES;
    return NO;
}
- (CGPoint)fixtureOrigin {
    CGPoint origin = CGPointZero;
    for (UIView *node = self; node; node = node.superview) {
        origin.x += node.frame.origin.x - node.bounds.origin.x;
        origin.y += node.frame.origin.y - node.bounds.origin.y;
    }
    return origin;
}
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view {
    CGPoint source = [self fixtureOrigin], destination = [view fixtureOrigin];
    return CGRectOffset(rect, source.x - destination.x, source.y - destination.y);
}
@end
@interface UILabel : UIView
@property(nonatomic, copy) NSString *text;
@property(nonatomic, copy) NSAttributedString *attributedText;
@end
@implementation UILabel @end
@interface UIViewController : UIResponder
@property(nonatomic, strong) UIView *viewIfLoaded;
@property(nonatomic, weak) UIViewController *parentViewController;
@end
@implementation UIViewController @end
@interface UINavigationController : UIViewController @end
@implementation UINavigationController @end
@interface UITabBarController : UIViewController @end
@implementation UITabBarController @end
@interface AWEProfileBaseContainerViewController : UIViewController @end
@implementation AWEProfileBaseContainerViewController @end
@interface AWEProfileFixtureHeaderController : UIViewController @end
@implementation AWEProfileFixtureHeaderController @end
@interface AWESlidingTabbarView : UIView @end
@implementation AWESlidingTabbarView @end

static BOOL DKProfileStudioSamePage(UIView *scope, UIView *view) { return [view isDescendantOfView:scope]; }

// Only traversal is a fixture: union/visibility/geometry policy is extracted
// directly from the production implementation below.
static NSArray<UIView *> *DKProfileStudioSubtree(UIView *root, NSUInteger limit) {
    if (!root) return @[];
    NSMutableArray<UIView *> *views = [NSMutableArray arrayWithObject:root];
    for (NSUInteger index = 0; index < views.count && views.count < limit; index++)
        for (UIView *child in views[index].subviews) {
            if (views.count >= limit) break;
            [views addObject:child];
        }
    return views;
}
'''

RUNNER = r'''
static unsigned failures;
#define CHECK(value, message) do { if (!(value)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, message); failures++; } } while (0)
static UIView *View(CGRect frame) {
    UIView *view = [UIView new]; view.frame = frame;
    view.bounds = CGRectMake(0, 0, frame.size.width, frame.size.height); return view;
}
static UILabel *Label(UIView *parent, CGRect frame, NSString *text) {
    UILabel *label = [UILabel new]; label.frame = frame;
    label.bounds = CGRectMake(0, 0, frame.size.width, frame.size.height);
    label.text = text; [parent addSubview:label]; return label;
}
static BOOL SameRect(CGRect left, CGRect right) {
    return fabs(left.origin.x - right.origin.x) < .001 && fabs(left.origin.y - right.origin.y) < .001 &&
        fabs(left.size.width - right.size.width) < .001 && fabs(left.size.height - right.size.height) < .001;
}
static UIViewController *Controller(Class cls, CGRect rect) {
    UIViewController *controller = [cls new]; controller.viewIfLoaded = View(rect);
    controller.viewIfLoaded.nextResponder = controller; return controller;
}
static void Child(UIViewController *parent, UIViewController *child) {
    child.parentViewController = parent; [parent.viewIfLoaded addSubview:child.viewIfLoaded];
}
static void TestPageRoot(void) {
    CGRect screen = CGRectMake(0, 0, 390, 852), upper = CGRectMake(0, 0, 390, 520);
    AWEProfileBaseContainerViewController *page = (id)Controller(AWEProfileBaseContainerViewController.class, screen);
    UIViewController *wrapper = Controller(UIViewController.class, screen);
    UIViewController *headerController = Controller(AWEProfileFixtureHeaderController.class, upper);
    Child(page, wrapper); Child(wrapper, headerController);
    UIView *header = View(upper); [headerController.viewIfLoaded addSubview:header];
    AWESlidingTabbarView *tabs = [AWESlidingTabbarView new]; tabs.bounds = CGRectMake(0, 0, 390, 44);
    [page.viewIfLoaded addSubview:tabs];
    CHECK(DKProfileStudioRoot(header) == page.viewIfLoaded,
          "generic pager between header and profile page must not stop full-page background selection");

    // If the page's generic inner scope owns both header and works tabs, keep
    // the decoration in that smallest scope rather than decorating ancestors.
    [page.viewIfLoaded.subviews removeObject:tabs]; [wrapper.viewIfLoaded addSubview:tabs];
    CHECK(DKProfileStudioRoot(header) == wrapper.viewIfLoaded,
          "choose the lowest view containing both native header and works tabs");

    [wrapper.viewIfLoaded.subviews removeObject:tabs]; tabs.superview = nil;
    UIViewController *navigation = Controller(UINavigationController.class, screen); Child(navigation, page);
    [navigation.viewIfLoaded addSubview:tabs];
    CHECK(DKProfileStudioRoot(header) == page.viewIfLoaded,
          "navigation-owned sibling tabs must not expand the background beyond the verified profile page");

    UIViewController *tabController = Controller(UITabBarController.class, screen); Child(tabController, page);
    [tabController.viewIfLoaded addSubview:tabs];
    CHECK(DKProfileStudioRoot(header) == page.viewIfLoaded,
          "tab-bar controller must remain outside the decoration scope");
    UIView *detached = View(upper);
    CHECK(DKProfileStudioRoot(detached) == detached, "detached header without a controller must remain its own safe scope");

    // A cached outer profile owns a second page. Its tabs must never cause the
    // inner page's wallpaper to climb out of its own base-controller boundary.
    AWEProfileBaseContainerViewController *outer = (id)Controller(AWEProfileBaseContainerViewController.class, screen);
    Child(outer, page); [outer.viewIfLoaded addSubview:tabs];
    CHECK(DKProfileStudioRoot(header) == page.viewIfLoaded,
          "an inner profile without mounted tabs must stop at its own base page");
}
int main(void) {
    @autoreleasepool {
        TestPageRoot();
        CGRect page = CGRectMake(0, 0, 393, 852), header = CGRectMake(0, 0, 393, 498);
        CHECK(DKProfileStudioCoverFrame(CGRectMake(0, 0, 393, 220),page,header), "native top photo blocks the wallpaper");
        CHECK(DKProfileStudioCoverFrame(CGRectMake(-10, -20, 413, 246),page,header), "overscrolled cover must remain transparent");
        CHECK(!DKProfileStudioCoverFrame(CGRectMake(12, 108, 114, 114),page,header), "preserve avatar");
        CHECK(!DKProfileStudioCoverFrame(CGRectMake(0, 598, 393, 246),page,header), "preserve work images");
        CHECK(!DKProfileStudioCoverFrame(page,page,header), "do not select full-screen overlays");
        CHECK(!DKProfileStudioCoverFrame(CGRectMake(0, 0, NAN, 220),page,header), "invalid cover dimensions");
        UIView *target = View(CGRectMake(0, 0, 270, 32));
        UILabel *number = Label(target, CGRectMake(6, -3, 60, 21), @"3994");
        UILabel *caption = Label(target, CGRectMake(9, 20, 54, 24), @"获赞");
        CGRect result = DKProfileStudioStatisticsBounds(target);
        CHECK(SameRect(result, CGRectMake(-2, -9, 274, 59)), "glass must enclose both number and caption outside the native bounds");
        CHECK(SameRect(target.bounds, CGRectMake(0, 0, 270, 32)) &&
              SameRect(caption.frame, CGRectMake(9, 20, 54, 24)), "glass geometry must not move native views or tap bounds");

        caption.frame = CGRectMake(9, 20, 80, 42); caption.bounds = CGRectMake(0, 0, 80, 42);
        CHECK(CGRectGetMaxY(DKProfileStudioStatisticsBounds(target)) >= 68,
              "larger dynamic text must remain inside the material");
        caption.hidden = YES; number.hidden = YES;
        CHECK(SameRect(DKProfileStudioStatisticsBounds(target), CGRectMake(-2, -6, 274, 44)),
              "hidden labels must not extend material geometry");

        UIView *wrapper = View(CGRectMake(0, 0, 270, 32)); [target addSubview:wrapper];
        UILabel *nested = Label(wrapper, CGRectMake(0, 36, 90, 18), @"关注");
        wrapper.hidden = YES;
        CHECK(SameRect(DKProfileStudioStatisticsBounds(target), CGRectMake(-2, -6, 274, 44)),
              "labels inside hidden ancestors must not extend material geometry");
        wrapper.hidden = NO; wrapper.alpha = 0;
        CHECK(SameRect(DKProfileStudioStatisticsBounds(target), CGRectMake(-2, -6, 274, 44)),
              "labels inside transparent ancestors must not extend material geometry");
        wrapper.alpha = 1;
        CHECK(CGRectGetMaxY(DKProfileStudioStatisticsBounds(target)) >= 60,
              "visible nested labels must convert into target coordinates");
        nested.text = nil;
        nested.attributedText = [[NSAttributedString alloc] initWithString:@"粉丝"];
        CHECK(CGRectGetMaxY(DKProfileStudioStatisticsBounds(target)) >= 60,
              "attributed statistics text must be included");
        nested.attributedText = nil;
        CHECK(SameRect(DKProfileStudioStatisticsBounds(target), CGRectMake(-2, -6, 274, 44)),
              "empty labels must not enlarge material geometry");

        UILabel *unrelated = Label(target, CGRectMake(-60, -100, 500, 300), @"outside the statistics row");
        CHECK(SameRect(DKProfileStudioStatisticsBounds(target), CGRectMake(-2, -6, 274, 44)),
              "out-of-range content must not grow glass across neighbouring rows");
        unrelated.frame = CGRectMake(NAN, 0, 100, 20);
        unrelated.bounds = CGRectMake(0, 0, 100, 20);
        CHECK(SameRect(DKProfileStudioStatisticsBounds(target), CGRectMake(-2, -6, 274, 44)),
              "non-finite converted coordinates must be ignored");

        UIView *zero = View(CGRectZero);
        CHECK(CGRectEqualToRect(DKProfileStudioStatisticsBounds(zero), CGRectZero), "empty target must not create material");
        zero.bounds = CGRectMake(0, 0, NAN, 30);
        CHECK(CGRectEqualToRect(DKProfileStudioStatisticsBounds(zero), CGRectZero), "invalid target must not create material");
    }
    if (failures) return 1;
    puts("Profile visual regressions passed: page scope, controller boundaries, overflowing text, visibility and invalid geometry");
    return 0;
}
'''


def generated_source():
    source = SOURCE.read_text(encoding='utf-8')
    pieces = []
    for signature in ['static UIView *DKProfileStudioRoot(', 'static CGRect DKProfileStudioStatisticsBounds(',
                      'static BOOL DKProfileStudioCoverFrame(']:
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
    with tempfile.TemporaryDirectory(prefix='profile-visual-tests-') as directory:
        path = pathlib.Path(directory); fixture = path / 'fixture.m'; executable = path / 'fixture'
        fixture.write_text(source, encoding='utf-8')
        subprocess.run(['clang', '-fobjc-arc', '-fblocks', '-framework', 'Foundation', '-framework', 'CoreGraphics',
                        str(fixture), '-o', str(executable)], check=True)
        subprocess.run([str(executable)], check=True)


if __name__ == '__main__':
    main()

#!/usr/bin/env python3
"""Exercise production profile chrome discovery with bounded Foundation views.

Runtime execution requires macOS. --emit-only PATH permits SDK validation.
"""
import argparse
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'src/Features/ProfileStudio/DKProfileStudioChrome.m'

PREAMBLE = r'''
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>

@interface UIView : NSObject
@property(nonatomic) CGRect frame, bounds;
@property(nonatomic) BOOL hidden, userInteractionEnabled;
@property(nonatomic) CGFloat alpha;
@property(nonatomic, weak) UIView *superview;
@property(nonatomic, strong) id window;
@property(nonatomic, strong) NSMutableArray<UIView *> *subviews;
@property(nonatomic, copy) NSArray *gestureRecognizers;
- (instancetype)initWithFrame:(CGRect)frame;
- (void)addSubview:(UIView *)view;
- (BOOL)isDescendantOfView:(UIView *)view;
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view;
@end
@implementation UIView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super init])) {
        _frame = frame; _bounds = CGRectMake(0, 0, frame.size.width, frame.size.height);
        _alpha = 1; _userInteractionEnabled = YES; _subviews = [NSMutableArray array]; _gestureRecognizers = @[];
    }
    return self;
}
- (id)window { return _window ?: self.superview.window; }
- (void)addSubview:(UIView *)view {
    [view.superview.subviews removeObjectIdenticalTo:view]; view.superview = self; [self.subviews addObject:view];
}
- (BOOL)isDescendantOfView:(UIView *)view {
    for (UIView *node = self; node; node = node.superview) if (node == view) return YES;
    return NO;
}
- (CGPoint)globalOrigin {
    CGPoint point = CGPointZero;
    for (UIView *node = self; node; node = node.superview) {
        point.x += node.frame.origin.x - node.bounds.origin.x;
        point.y += node.frame.origin.y - node.bounds.origin.y;
    }
    return point;
}
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view {
    CGPoint from = self.globalOrigin, to = view.globalOrigin;
    rect.origin.x += from.x - to.x; rect.origin.y += from.y - to.y; return rect;
}
@end
@interface UIControl : UIView @end
@implementation UIControl @end
@interface UIButton : UIControl @end
@implementation UIButton @end
@interface UIScrollView : UIView @end
@implementation UIScrollView @end
@interface UIImageView : UIView @end
@implementation UIImageView @end
@interface UILabel : UIView
@property(nonatomic, copy) NSString *text;
@end
@implementation UILabel @end
@interface UITextView : UIView @end
@implementation UITextView @end
@interface UIVisualEffectView : UIView @end
@implementation UIVisualEffectView @end
@interface UICollectionViewCell : UIView
@property(nonatomic, strong) UIView *contentView;
@end
@implementation UICollectionViewCell
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _contentView = [[UIView alloc] initWithFrame:self.bounds]; [self addSubview:_contentView];
    }
    return self;
}
@end
@interface UITableViewCell : UICollectionViewCell @end
@implementation UITableViewCell @end
@interface AWEProfileNavigationPlatformV2ContainerView : UIView @end
@implementation AWEProfileNavigationPlatformV2ContainerView @end
@interface DKProfileTopEntryButton : UIButton @end
@implementation DKProfileTopEntryButton @end
@interface AWESlidingTabbarView : UIView
@property(nonatomic, strong) NSArray *buttonArray;
@property(nonatomic, strong) UIScrollView *scrollView;
@end
@implementation AWESlidingTabbarView @end
static BOOL DKProfileStudioCanDescend(UIView *scope, UIView *view) { return [view isDescendantOfView:scope]; }
'''

RUNNER = r'''
static unsigned failures;
static NSArray *Containers(UIView *root) {
    return DKProfileStudioTabContainers(root, DKProfileChromeTree(root, 1400));
}
static NSArray *Buttons(UIView *root) { return DKProfileStudioTabTargets(root, Containers(root)); }
static NSArray *Chrome(UIView *root) {
    NSArray *tree = DKProfileChromeTree(root, 1400);
    return DKProfileStudioChromeTargets(root, tree, DKProfileStudioTabContainers(root, tree));
}
#define CHECK(c, m) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, m); failures++; } } while (0)
static UIView *Add(Class cls, UIView *parent, CGRect frame) {
    UIView *view = [[cls alloc] initWithFrame:frame]; [parent addSubview:view]; return view;
}
static UILabel *Label(UIView *parent, CGRect frame, NSString *text) {
    UILabel *label = (UILabel *)Add(UILabel.class, parent, frame); label.text = text; return label;
}
static void PrivateContent(UIView *row, NSString *title) {
    Add(UIImageView.class, row, CGRectMake(12, 10, 28, 28));
    Label(row, CGRectMake(50, 10, 140, 28), title);
    Label(row, CGRectMake(300, 10, 20, 28), @"48");
    Add(UIImageView.class, row, CGRectMake(330, 14, 12, 16));
}
int main(void) {
    @autoreleasepool {
        UIView *root = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 852)]; root.window = [NSObject new];
        UIView *body = Add(UIView.class, root, root.bounds);
        AWESlidingTabbarView *tabs = (id)Add(AWESlidingTabbarView.class, body, CGRectMake(0, 350, 393, 44));
        UIScrollView *scroll = (id)Add(UIScrollView.class, tabs, tabs.bounds); tabs.scrollView = scroll;
        UIButton *left = (id)Add(UIButton.class, scroll, CGRectMake(0, 0, 80, 44));
        UIButton *right = (id)Add(UIButton.class, scroll, CGRectMake(90, 0, 80, 44));
        tabs.buttonArray = @[left, right];
        CHECK(Containers(root).count == 1, "known profile tab container must be discovered");
        CHECK(Buttons(root).count == 2, "verified native buttons must be discovered");
        // A native array containing an unrelated view cannot select that view.
        UIView *outsider = Add(UIView.class, root, CGRectMake(0, 100, 80, 44));
        tabs.buttonArray = @[outsider];
        NSArray *fallback = Buttons(root);
        CHECK(fallback.count == 2 && ![fallback containsObject:outsider], "fallback must stay inside verified native scroll wrapper");
        tabs.buttonArray = @[left, right]; right.hidden = YES;
        CHECK(Buttons(root).count == 1, "hidden native tabs must not be restyled"); right.hidden = NO;

        UICollectionViewCell *row = (id)Add(UICollectionViewCell.class, body, CGRectMake(16, 406, 361, 54));
        PrivateContent(row.contentView, @"私密作品");
        CHECK([Chrome(root) containsObject:row], "cell-backed private row must be discovered");
        ((UILabel *)row.contentView.subviews[1]).text = @"投稿提示";
        CHECK(Chrome(root).count == 0, "an unrelated short row cannot pass the semantic and structural gate");
        ((UILabel *)row.contentView.subviews[1]).text = @"私密作品";
        UIView *accessory = row.contentView.subviews.lastObject; accessory.hidden = YES;
        ((UILabel *)row.contentView.subviews[2]).hidden = YES;
        CHECK(Chrome(root).count == 0, "private title alone cannot select a row without trailing accessory");
        accessory.hidden = NO; ((UILabel *)row.contentView.subviews[2]).hidden = NO;
        row.hidden = YES;
        UICollectionViewCell *cover = (id)Add(UICollectionViewCell.class, body, CGRectMake(16, 406, 361, 180));
        PrivateContent(cover.contentView, @"私密作品");
        CHECK(Chrome(root).count == 0, "large work cover must never become a chrome card");
        cover.hidden = YES; row.hidden = NO;
        // Two separate native row candidates are ambiguous and stay untouched.
        UIButton *second = (id)Add(UIButton.class, body, CGRectMake(16, 410, 361, 54));
        PrivateContent(second, @"私密作品");
        CHECK(Chrome(root).count == 0, "ambiguous adjacent rows must remain native"); second.hidden = YES;

        tabs.hidden = YES;
        UIView *strip = Add(UIScrollView.class, body, CGRectMake(0, 350, 393, 44));
        NSArray *titles = @[@"作品", @"日常", @"音乐", @"收藏", @"喜欢"];
        for (NSUInteger i = 0; i < titles.count; i++) {
            UICollectionViewCell *item = (id)Add(UICollectionViewCell.class, strip, CGRectMake(74*i, 0, 74, 44));
            Label(item.contentView, CGRectMake(10, 12, 54, 20), titles[i]);
        }
        CHECK(Containers(root).firstObject == strip && Buttons(root).count == titles.count,
              "a horizontal collection of profile tabs must be detected without a named tab bar");
        CHECK(Buttons(root).firstObject == strip.subviews.firstObject && [Chrome(root) containsObject:row],
              "keep native cells as targets and discover their adjacent private row");
        for (NSUInteger i = 2; i < titles.count; i++) strip.subviews[i].hidden = YES;
        CHECK(!Containers(root).count, "two unrelated labels cannot identify a tab bar");
        tabs.hidden = NO; strip.hidden = YES;

        UIView *nav = Add(AWEProfileNavigationPlatformV2ContainerView.class, root, CGRectMake(0, 40, 393, 60));
        UIView *item = Add(UIView.class, nav, CGRectMake(10, 6, 120, 44));
        Add(UIButton.class, item, item.bounds);
        UIView *entry = Add(DKProfileTopEntryButton.class, nav, CGRectMake(145, 6, 44, 44));
        NSArray *chrome = Chrome(root);
        CHECK([chrome containsObject:item] && [chrome containsObject:entry], "navigation wrappers and existing plugin entry keep full native hit regions");
        root.window = nil;
        CHECK(Chrome(root).count == 0 && Buttons(root).count == 0,
              "detached profile roots must never return targets");
    }
    if (failures) return 1;
    puts("Profile chrome: verified tabs, wrappers, cell-backed private rows, semantic/geometry guards and detached roots passed");
    return 0;
}
'''


def generated_source():
    source = SOURCE.read_text(encoding='utf-8')
    source = '\n'.join(line for line in source.splitlines() if not line.startswith('#import'))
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
        parser.error('runtime execution requires macOS; use --emit-only PATH for source validation')
    with tempfile.TemporaryDirectory(prefix='profile-chrome-tests-') as directory:
        path = pathlib.Path(directory)
        fixture, executable = path / 'fixture.m', path / 'fixture'
        fixture.write_text(source, encoding='utf-8')
        subprocess.run(['clang', '-fobjc-arc', '-fblocks', '-framework', 'Foundation', '-framework', 'CoreGraphics',
                        str(fixture), '-o', str(executable)], check=True)
        subprocess.run([str(executable)], check=True)


if __name__ == '__main__':
    main()

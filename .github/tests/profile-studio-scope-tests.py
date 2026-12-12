#!/usr/bin/env python3
"""Run the production profile ownership gate against reused and nested pages.

Runtime requires macOS Foundation. --emit-only supports iOS SDK validation.
"""
import argparse
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'src/Features/ProfileStudio/DKProfileStudioScope.m'
PREAMBLE = r'''
#import <Foundation/Foundation.h>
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
@property(nonatomic) BOOL hidden;
@property(nonatomic) double alpha;
- (BOOL)isDescendantOfView:(UIView *)view;
- (void)addSubview:(UIView *)view;
@end
@implementation UIView
- (instancetype)init { if ((self = [super init])) { _subviews = [NSMutableArray array]; _alpha = 1; } return self; }
- (id)window { return _window ?: self.superview.window; }
- (void)addSubview:(UIView *)view {
    [view.superview.subviews removeObjectIdenticalTo:view]; view.superview = self;
    if (!view.nextResponder || ![view.nextResponder isKindOfClass:NSClassFromString(@"UIViewController")]) view.nextResponder = self;
    [self.subviews addObject:view];
}
- (BOOL)isDescendantOfView:(UIView *)view {
    for (UIView *node = self; node; node = node.superview) if (node == view) return YES;
    return NO;
}
@end
@interface UIImageView : UIView @end
@implementation UIImageView @end
@interface UILabel : UIView @end
@implementation UILabel @end
@interface UIVisualEffectView : UIView @end
@implementation UIVisualEffectView @end
@interface UIViewController : UIResponder
@property(nonatomic, strong) UIView *viewIfLoaded;
@property(nonatomic, weak) UIViewController *parentViewController;
@end
@implementation UIViewController @end
@interface UINavigationController : UIViewController @end
@implementation UINavigationController @end
@interface UITabBarController : UIViewController @end
@implementation UITabBarController @end
@interface FixtureContext : NSObject
@property(nonatomic) BOOL isCurrentUser;
@end
@implementation FixtureContext @end
@interface AWEProfileBaseContainerViewController : UIViewController
@property(nonatomic, strong) FixtureContext *profileContext;
@end
@implementation AWEProfileBaseContainerViewController @end
@interface AWEUserHomeViewControllerV2 : AWEProfileBaseContainerViewController
@property(nonatomic) BOOL isCurrentUserProfilePage;
@end
@implementation AWEUserHomeViewControllerV2 @end
@interface FixtureUnverifiedController : UIViewController
@property(nonatomic) BOOL isCurrentUserProfilePage;
@end
@implementation FixtureUnverifiedController @end
@interface AWEProfileHeaderMyProfileView : UIView @end
@implementation AWEProfileHeaderMyProfileView @end
@interface AWEProfileHeaderNameLabelContainerView : UIView
@property(nonatomic, strong) FixtureContext *context;
@end
@implementation AWEProfileHeaderNameLabelContainerView @end
@interface AWEProfileHeaderSocialStatisticCollectionViewCellV2 : UIView
@property(nonatomic) BOOL isCurrentUser;
@end
@implementation AWEProfileHeaderSocialStatisticCollectionViewCellV2 @end
'''
RUNNER = r'''
static unsigned failures;
#define CHECK(c, m) do { if (!(c)) { fprintf(stderr,"FAIL %d: %s\n",__LINE__,m); failures++; } } while (0)
static AWEProfileBaseContainerViewController *Page(BOOL mine) {
    AWEProfileBaseContainerViewController *page = [AWEProfileBaseContainerViewController new];
    page.viewIfLoaded = [UIView new]; page.viewIfLoaded.nextResponder = page;
    page.profileContext = [FixtureContext new]; page.profileContext.isCurrentUser = mine;
    page.viewIfLoaded.window = [NSObject new]; return page;
}
int main(void) {
    @autoreleasepool {
        AWEProfileBaseContainerViewController *own = Page(YES);
        AWEProfileHeaderMyProfileView *header = [AWEProfileHeaderMyProfileView new]; [own.viewIfLoaded addSubview:header];
        AWEProfileHeaderNameLabelContainerView *name = [AWEProfileHeaderNameLabelContainerView new];
        name.context = [FixtureContext new]; name.context.isCurrentUser = YES; [header addSubview:name];
        CHECK(DKProfileStudioIsOwnHeader(header),"live own page and native name context must pass");
        DKProfileStudioWithVerifiedHeader(header, ^{
            CHECK(DKProfileStudioIsOwnHeader(header),"synchronous layout can reuse header validation");
            UIView *unverified = [UIView new]; unverified.window = header.window;
            CHECK(!DKProfileStudioIsOwnHeader(unverified),"no other header can reuse the validated page");
        });
        own.profileContext.isCurrentUser = NO;
        CHECK(!DKProfileStudioIsOwnHeader(header),"reused MyProfile class and stale own name must not override other-user page context");
        own.profileContext.isCurrentUser = YES; name.context.isCurrentUser = NO;
        CHECK(!DKProfileStudioIsOwnHeader(header),"conflicting visible identity must remove own decorations during rebinding");
        name.hidden = YES;
        CHECK(DKProfileStudioIsOwnHeader(header),"hidden cached other-user content must not veto the current page");
        name.hidden = NO; name.context.isCurrentUser = YES;

        AWEProfileBaseContainerViewController *other = Page(NO); other.parentViewController = own;
        [own.viewIfLoaded addSubview:other.viewIfLoaded]; UIView *work = [UIView new]; [other.viewIfLoaded addSubview:work];
        CHECK(!DKProfileStudioSamePage(own.viewIfLoaded,work),"embedded other-user works must be excluded from the own page traversal");
        CHECK(!DKProfileStudioCanDescend(own.viewIfLoaded,other.viewIfLoaded),"a page scan stops before a nested profile");
        CHECK(DKProfileStudioCanDescend(other.viewIfLoaded,work),"ordinary children of a validated parent remain local");
        CHECK(DKProfileStudioSamePage(other.viewIfLoaded,work),"other page's own local descendants retain their local scope");
        other.profileContext.isCurrentUser = YES;
        CHECK(!DKProfileStudioSamePage(own.viewIfLoaded,work),"a nested profile of the same account is still a separate presentation");
        other.profileContext = nil;
        CHECK(!DKProfileStudioSamePage(own.viewIfLoaded,work),"unknown nested profile page must remain a boundary");
        AWEProfileHeaderMyProfileView *otherHeader = [AWEProfileHeaderMyProfileView new]; [other.viewIfLoaded addSubview:otherHeader];
        CHECK(!DKProfileStudioIsOwnHeader(otherHeader),"an unknown inner page cannot inherit the outer page's self identity");
        other.profileContext = [FixtureContext new]; other.profileContext.isCurrentUser = NO;
        name.context.isCurrentUser = YES; [otherHeader addSubview:name];
        CHECK(!DKProfileStudioIsOwnHeader(otherHeader),"moving a configured own name view to another page must not carry the wallpaper");

        UIView *detached = [AWEProfileHeaderMyProfileView new]; detached.window = [NSObject new];
        CHECK(!DKProfileStudioIsOwnHeader(detached),"class name alone is never evidence of the signed-in user");
        AWEProfileHeaderSocialStatisticCollectionViewCellV2 *stats = [AWEProfileHeaderSocialStatisticCollectionViewCellV2 new];
        stats.isCurrentUser = YES; [detached addSubview:stats];
        CHECK(DKProfileStudioIsOwnHeader(detached),"known live stats identity can confirm layouts without a name context");
        detached.window = nil;
        CHECK(!DKProfileStudioIsOwnHeader(detached),"detached headers must restore decorations");

        // Reaching the traversal limit must still inspect the views already
        // queued; otherwise a broad native header could skip conflicting rows.
        UIView *wide = [AWEProfileHeaderMyProfileView new]; wide.window = [NSObject new];
        for (NSUInteger i = 0; i < 598; i++) [wide addSubview:[UIView new]];
        AWEProfileHeaderSocialStatisticCollectionViewCellV2 *ownStats = [AWEProfileHeaderSocialStatisticCollectionViewCellV2 new];
        ownStats.isCurrentUser = YES; [wide addSubview:ownStats];
        CHECK(DKProfileStudioIsOwnHeader(wide),"an own-identity row at the bounded queue edge must still be inspected");
        ownStats.isCurrentUser = NO;
        CHECK(!DKProfileStudioIsOwnHeader(wide),"a conflicting identity at the queue edge must reject the wallpaper");

        AWEUserHomeViewControllerV2 *home = [AWEUserHomeViewControllerV2 new];
        home.viewIfLoaded = [UIView new]; home.viewIfLoaded.window = [NSObject new]; home.viewIfLoaded.nextResponder = home;
        home.isCurrentUserProfilePage = YES;
        UIView *homeHeader = [AWEProfileHeaderMyProfileView new]; [home.viewIfLoaded addSubview:homeHeader];
        CHECK(DKProfileStudioIsOwnHeader(homeHeader),"verified home controller's isCurrentUserProfilePage confirms the Me page");
        home.isCurrentUserProfilePage = NO;
        CHECK(!DKProfileStudioIsOwnHeader(homeHeader),"verified home controller must revoke appearance when its current-user page changes");
        home.isCurrentUserProfilePage = YES; home.profileContext = [FixtureContext new]; home.profileContext.isCurrentUser = NO;
        CHECK(!DKProfileStudioIsOwnHeader(homeHeader),"other-user page context must veto a stale home identity flag");
        FixtureUnverifiedController *unknown = [FixtureUnverifiedController new]; unknown.isCurrentUserProfilePage = YES;
        unknown.viewIfLoaded = [UIView new]; unknown.viewIfLoaded.window = [NSObject new]; unknown.viewIfLoaded.nextResponder = unknown;
        UIView *unknownHeader = [AWEProfileHeaderMyProfileView new]; [unknown.viewIfLoaded addSubview:unknownHeader];
        CHECK(!DKProfileStudioIsOwnHeader(unknownHeader),"an arbitrary same-named getter must never grant own-profile identity");
    }
    if (failures) return 1;
    puts("Profile scope passed: own/other context, reuse, conflicts, nested page boundaries and detach"); return 0;
}
'''


def generated_source():
    source = '\n'.join(line for line in SOURCE.read_text(encoding='utf-8').splitlines()
                       if not line.startswith('#import'))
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
    with tempfile.TemporaryDirectory(prefix='profile-scope-tests-') as directory:
        path = pathlib.Path(directory)
        fixture, executable = path / 'fixture.m', path / 'fixture'
        fixture.write_text(source, encoding='utf-8')
        subprocess.run(['clang', '-fobjc-arc', '-fblocks', '-framework', 'Foundation', str(fixture), '-o', str(executable)], check=True)
        subprocess.run([str(executable)], check=True)


if __name__ == '__main__':
    main()

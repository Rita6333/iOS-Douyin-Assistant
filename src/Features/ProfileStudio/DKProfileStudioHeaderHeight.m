#import "DKProfileStudioHeaderHeight.h"
#import "DKProfileStudioScope.h"
#import "DKProfileStudioStackLayout.h"
#import "DKLicense.h"
#import "DY778Core.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <string.h>

static char DKPSHeaderHeightKey;
static NSHashTable *DKPSHeaderHeightStates;
static NSMutableSet<NSString *> *DKPSHeaderHeightHooks;

@interface DKPSHeaderHeightState : NSObject
@property(nonatomic, weak) UIView *header;
@property(nonatomic, weak) UICollectionView *inner, *outer;
@property(nonatomic, weak) UICollectionViewCell *cell;
@property(nonatomic, weak) UIViewController *owner;
@property(nonatomic, weak) id section, source, delegate;
@property(nonatomic, weak) UICollectionViewLayout *layout;
@property(nonatomic, weak) UICollectionViewLayout *innerLayout;
@property(nonatomic, weak) id innerSource, innerDelegate;
@property(nonatomic, copy) NSString *account;
@property(nonatomic) CGFloat addedHeight, nativeHeight, expectedHeight;
@property(nonatomic) BOOL enabled, checking, querying;
@end
@implementation DKPSHeaderHeightState @end

static id DKPSHeaderHeightObject(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name); Method method = object ? class_getInstanceMethod(object_getClass(object), selector) : NULL;
    if (!method) return nil;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != 2 || signature.methodReturnType[0] != '@') return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, selector); }
    @catch (__unused NSException *exception) { return nil; }
}

static BOOL DKPSHeaderHeightIdentity(DKPSHeaderHeightState *state) {
    if (!NSThread.isMainThread || !state.enabled || state.checking) return NO;
    state.checking = YES; BOOL valid = NO;
    @try {
        UIView *page = state.owner.viewIfLoaded;
        valid = state.header.window && state.header.window == state.inner.window && state.header.window == state.outer.window &&
            [state.account isEqual:DY778CurrentAccountID()] && DKLicenseIsAuthorized() && DKProfileStudioIsOwnHeader(state.header) &&
            page && DKProfileStudioSamePage(page, state.header) && [state.header isDescendantOfView:state.cell] &&
            [state.inner isDescendantOfView:state.header] && [state.cell isDescendantOfView:state.outer] &&
            state.outer.dataSource == state.source && state.outer.delegate == state.delegate && state.outer.collectionViewLayout == state.layout &&
            state.inner.collectionViewLayout == state.innerLayout && state.inner.dataSource == state.innerSource && state.inner.delegate == state.innerDelegate &&
            DKPSHeaderHeightObject(state.owner, @"awe_baseCollectionView") == state.outer &&
            DKPSHeaderHeightObject(state.owner, @"headerSectionController") == state.section &&
            DKPSHeaderHeightObject(state.section, @"currentCell") == state.cell;
    } @catch (__unused NSException *exception) { valid = NO; }
    @finally { state.checking = NO; }
    if (!valid) state.enabled = NO;
    return valid;
}

static BOOL DKPSHeaderHeightHook(UIViewController *owner) {
    Class cls = object_getClass(owner); SEL selector = NSSelectorFromString(@"heightForSectionController:");
    Method method = class_getInstanceMethod(cls, selector); if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != 3 || strcmp(signature.methodReturnType, @encode(double)) || [signature getArgumentTypeAtIndex:2][0] != '@') return NO;
    if (!DKPSHeaderHeightHooks) DKPSHeaderHeightHooks = [NSMutableSet set];
    NSString *key = NSStringFromClass(cls); if ([DKPSHeaderHeightHooks containsObject:key]) return YES;
    IMP original = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^double(UIViewController *controller, id section) {
        DKPSHeaderHeightState *active = nil;
        for (DKPSHeaderHeightState *state in DKPSHeaderHeightStates.allObjects)
            if (state.owner == controller && state.section == section && !state.querying && DKPSHeaderHeightIdentity(state)) { active = state; break; }
        if (!active) return ((double (*)(id, SEL, id))original)(controller, selector, section);
        // The original height must observe the native inner content size. A
        // superclass hook reentering this bridge sees querying and stays native.
        active.querying = YES; CGFloat native;
        @try {
            native = DKProfileStudioStackNativeHeight(active.inner, ^CGFloat {
                return ((double (*)(id, SEL, id))original)(controller, selector, section);
            });
        } @finally { active.querying = NO; }
        if (!isfinite(native) || native <= 0 || !DKPSHeaderHeightIdentity(active)) return native;
        CGFloat previousExpected = active.expectedHeight;
        active.nativeHeight = native;
        // UIKit can call this again after caching our previously returned size.
        // Treat an already-grown native result as the target instead of adding
        // the same stacked-row height a second time.
        active.expectedHeight = previousExpected > 0 && native >= previousExpected - 1 ? native : native + active.addedHeight;
        return active.expectedHeight;
    });
    class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method)); [DKPSHeaderHeightHooks addObject:key]; return YES;
}

static BOOL DKPSHeaderHeightLink(id object) {
    if ([object isKindOfClass:UIViewController.class]) return YES;
    for (NSString *name in @[@"AWEUserHomeBaseComponent", @"AWEUserDetailBaseComponent", @"AWEProfileBaseHeaderSectionController"]) {
        Class cls = NSClassFromString(name); if (cls && [object isKindOfClass:cls]) return YES;
    }
    return NO;
}

static UIViewController *DKPSHeaderHeightFindOwner(UIView *header, UICollectionView *inner, id *sectionOut, UICollectionViewCell **cellOut, UICollectionView **outerOut) {
    Class base = NSClassFromString(@"AWEProfileBaseContainerViewController");
    Class headerCell = NSClassFromString(@"AWEProfileBaseHeaderCell");
    if (!base || !headerCell) return nil;
    NSMutableArray *queue = [NSMutableArray array];
    for (UIResponder *responder = header; responder; responder = responder.nextResponder)
        if ([responder isKindOfClass:UIViewController.class]) [queue addObject:responder];
    for (UIView *view = header; view; view = view.superview) if ([view isKindOfClass:headerCell]) {
        id delegate = DKPSHeaderHeightObject(view, @"delegate"); if (DKPSHeaderHeightLink(delegate)) [queue addObject:delegate]; break;
    }
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (NSUInteger i = 0; i < queue.count && i < 48; i++) {
        id object = queue[i]; if ([seen containsObject:object]) continue; [seen addObject:object];
        if ([object isKindOfClass:base]) {
            UIViewController *owner = object; id section = DKPSHeaderHeightObject(owner, @"headerSectionController");
            id cell = DKPSHeaderHeightObject(section, @"currentCell"); id outer = DKPSHeaderHeightObject(owner, @"awe_baseCollectionView");
            if ([cell isKindOfClass:headerCell] && [cell isKindOfClass:UICollectionViewCell.class] &&
                [outer isKindOfClass:UICollectionView.class] && owner.viewIfLoaded && DKProfileStudioSamePage(owner.viewIfLoaded, header) &&
                [header isDescendantOfView:cell] && [inner isDescendantOfView:header] && [cell isDescendantOfView:outer]) {
                *sectionOut = section; *cellOut = cell; *outerOut = outer; return owner;
            }
        }
        // These are the existing native profile links used by ListClear. Never
        // walk the app window or borrow the currently selected tab's owner.
        for (NSString *key in @[@"parentViewController", @"delegate", @"dataSource", @"container", @"baseVC", @"viewController"]) {
            id linked = DKPSHeaderHeightObject(object, key);
            if (DKPSHeaderHeightLink(linked) && ![seen containsObject:linked] && queue.count < 48) [queue addObject:linked];
        }
    }
    return nil;
}

void DKProfileStudioHeaderHeightRestore(UIView *header) {
    if (!NSThread.isMainThread) return;
    DKPSHeaderHeightState *state = objc_getAssociatedObject(header, &DKPSHeaderHeightKey); if (!state) return;
    BOOL active = state.enabled; state.enabled = NO; state.expectedHeight = state.nativeHeight = 0;
    if (active) { [state.layout invalidateLayout]; [state.outer.superview setNeedsLayout]; }
}

BOOL DKProfileStudioHeaderHeightReserve(UIView *header, UICollectionView *inner, CGFloat addedHeight) {
    if (!NSThread.isMainThread || !header || !inner) return NO;
    if (!isfinite(addedHeight) || addedHeight <= .5 || addedHeight > 2000 || !DKProfileStudioIsOwnHeader(header) || !DY778CurrentAccountID().length || !DKLicenseIsAuthorized()) {
        DKProfileStudioHeaderHeightRestore(header); return NO;
    }
    id section = nil; UICollectionViewCell *cell = nil; UICollectionView *outer = nil;
    UIViewController *owner = DKPSHeaderHeightFindOwner(header, inner, &section, &cell, &outer);
    if (!owner || !DKPSHeaderHeightHook(owner)) { DKProfileStudioHeaderHeightRestore(header); return NO; }
    DKPSHeaderHeightState *state = objc_getAssociatedObject(header, &DKPSHeaderHeightKey);
    BOOL changed = !state.enabled || state.owner != owner || state.section != section || state.cell != cell || state.inner != inner ||
        state.outer != outer || state.layout != outer.collectionViewLayout || state.source != outer.dataSource || state.delegate != outer.delegate ||
        state.innerLayout != inner.collectionViewLayout || state.innerSource != inner.dataSource || state.innerDelegate != inner.delegate ||
        ![state.account isEqual:DY778CurrentAccountID()] || fabs(state.addedHeight - addedHeight) > .5;
    if (state && changed) DKProfileStudioHeaderHeightRestore(header);
    if (!state) {
        state = [DKPSHeaderHeightState new]; objc_setAssociatedObject(header, &DKPSHeaderHeightKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!DKPSHeaderHeightStates) DKPSHeaderHeightStates = [NSHashTable weakObjectsHashTable]; [DKPSHeaderHeightStates addObject:state];
    }
    state.header = header; state.inner = inner; state.outer = outer; state.owner = owner; state.cell = cell; state.section = section;
    state.source = outer.dataSource; state.delegate = outer.delegate; state.layout = outer.collectionViewLayout;
    state.innerLayout = inner.collectionViewLayout; state.innerSource = inner.dataSource; state.innerDelegate = inner.delegate;
    state.account = DY778CurrentAccountID(); state.addedHeight = addedHeight; state.enabled = YES;
    if (changed) { [outer.collectionViewLayout invalidateLayout]; [outer.superview setNeedsLayout]; }
    // Reservation alone is not a successful centering result. Wait until the
    // native outer layout actually consumes our exact section height and the
    // header/inner bounds have caught up; never stretch arbitrary containers.
    return DKPSHeaderHeightIdentity(state) && state.expectedHeight > 0 &&
        CGRectGetHeight(cell.bounds) >= state.expectedHeight - 1 &&
        CGRectGetMaxY([inner convertRect:inner.bounds toView:cell]) <= CGRectGetMaxY(cell.bounds) + 1 &&
        CGRectGetHeight(inner.bounds) >= inner.collectionViewLayout.collectionViewContentSize.height - 1;
}

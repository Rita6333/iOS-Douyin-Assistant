#import "DKProfileStudioScope.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <string.h>

static id DKPScopeObject(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    Method method = object ? class_getInstanceMethod(object_getClass(object), selector) : NULL;
    if (!method) return nil;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != 2 || signature.methodReturnType[0] != '@') return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, selector); }
    @catch (__unused NSException *exception) { return nil; }
}

// -1 means unknown, 0 explicitly another user, 1 explicitly the signed-in user.
static NSInteger DKPScopeIdentity(id object) {
    SEL selector = NSSelectorFromString(@"isCurrentUser");
    Method method = object ? class_getInstanceMethod(object_getClass(object), selector) : NULL;
    if (!method) return -1;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != 2 || !strchr("Bc", signature.methodReturnType[0])) return -1;
    @try { return ((BOOL (*)(id, SEL))objc_msgSend)(object, selector) ? 1 : 0; }
    @catch (__unused NSException *exception) { return -1; }
}

static NSInteger DKPScopeHomeIdentity(id object) {
    // The verified "Me" controller exposes a distinct identity getter. Do
    // not infer identity from a similarly named method on arbitrary objects.
    Class home = NSClassFromString(@"AWEUserHomeViewControllerV2");
    if (!object || !home || ![object isKindOfClass:home]) return -1;
    SEL selector = NSSelectorFromString(@"isCurrentUserProfilePage");
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    if (!method) return -1;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != 2 || !strchr("Bc", signature.methodReturnType[0])) return -1;
    @try { return ((BOOL (*)(id, SEL))objc_msgSend)(object, selector) ? 1 : 0; }
    @catch (__unused NSException *exception) { return -1; }
}

static NSInteger DKPScopeOwner(id owner) {
    NSInteger result = DKPScopeIdentity(owner);
    if (result == 0) return 0;
    NSInteger homeIdentity = DKPScopeHomeIdentity(owner);
    if (homeIdentity == 0) return 0;
    if (homeIdentity == 1) result = 1;
    for (NSString *key in @[@"profileContext", @"context", @"profileHeaderContext"]) {
        id context = DKPScopeObject(owner, key);
        NSInteger identity = DKPScopeIdentity(context);
        if (identity == 0) return 0;
        if (identity == 1) result = 1;
        // Extension/header contexts sometimes wrap the page context once.
        if (context && context != owner) {
            identity = DKPScopeIdentity(DKPScopeObject(context, @"profileHeaderContext"));
            if (identity == 0) return 0;
            if (identity == 1) result = 1;
        }
    }
    return result;
}

static UIViewController *DKPScopeController(UIView *view) {
    for (UIResponder *node = view; node; node = node.nextResponder)
        if ([node isKindOfClass:UIViewController.class]) return (id)node;
    return nil;
}

static BOOL DKPScopePageController(UIViewController *controller) {
    Class base = NSClassFromString(@"AWEProfileBaseContainerViewController");
    NSString *name = NSStringFromClass(controller.class);
    return (base && [controller isKindOfClass:base]) ||
        [name containsString:@"UserProfile"] || [name containsString:@"UserHome"];
}

BOOL DKProfileStudioCanDescend(UIView *scope, UIView *child) {
    UIResponder *responder = child.nextResponder;
    if (![responder isKindOfClass:UIViewController.class] || ((UIViewController *)responder).viewIfLoaded != child) return YES;
    UIViewController *controller = (id)responder;
    for (UIViewController *parent = DKPScopeController(scope); parent; parent = parent.parentViewController)
        if (parent == controller) return YES;
    // A nested profile is a separate presentation, even for the same account.
    return !DKPScopePageController(controller) && DKPScopeOwner(controller) != 0;
}

BOOL DKProfileStudioSamePage(UIView *scope, UIView *view) {
    if (!scope) return NO;
    for (UIView *node = view; node; node = node.superview) {
        if (node == scope) return YES;
        if (!DKProfileStudioCanDescend(scope, node)) return NO;
    }
    return NO;
}

static __weak UIView *DKPScopeVerifiedHeader;
void DKProfileStudioWithVerifiedHeader(UIView *header, void (^apply)(void)) {
    if (!NSThread.isMainThread || !apply) return;
    UIView *previous = DKPScopeVerifiedHeader;
    DKPScopeVerifiedHeader = header;
    @try { apply(); }
    @finally { DKPScopeVerifiedHeader = previous; }
}

BOOL DKProfileStudioIsOwnHeader(UIView *header) {
    if (!NSThread.isMainThread || !header.window) return NO;
    if (header == DKPScopeVerifiedHeader) return YES;
    BOOL confirmed = NO;
    NSInteger identity = DKPScopeOwner(header);
    if (identity == 0) return NO;
    confirmed = identity == 1;
    // Never accept a stale own-header view below a page now showing another user.
    for (UIViewController *controller = DKPScopeController(header); controller; controller = controller.parentViewController) {
        if ([controller isKindOfClass:UINavigationController.class] || [controller isKindOfClass:UITabBarController.class]) break;
        identity = DKPScopeOwner(controller);
        if (identity == 0) return NO;
        confirmed |= identity == 1;
        if (DKPScopePageController(controller)) break;
    }
    Class classes[] = {NSClassFromString(@"AWEProfileHeaderSocialStatisticCollectionViewCellV2"),
        NSClassFromString(@"AWEProfileHeaderNameAreaSectionCell_New"),
        NSClassFromString(@"AWEProfileHeaderNameLabelContainerView"), NSClassFromString(@"AWEProfileHeaderHomeShortcutCell")};
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:header];
    for (NSUInteger i = 0; i < queue.count && i < 600; i++) {
        UIView *view = queue[i];
        if (view.hidden || view.alpha <= .01 || (view != header && !DKProfileStudioCanDescend(header, view))) continue;
        for (NSUInteger j = 0; j < sizeof(classes) / sizeof(classes[0]); j++) {
            Class cls = classes[j];
            if (!cls || ![view isKindOfClass:cls]) continue;
            identity = DKPScopeOwner(view);
            if (identity == 0) return NO;
            confirmed |= identity == 1;
            break;
        }
        if ([view isKindOfClass:UIImageView.class] || [view isKindOfClass:UILabel.class] ||
            [view isKindOfClass:UIVisualEffectView.class]) continue;
        for (UIView *child in view.subviews) { if (queue.count == 600) break; [queue addObject:child]; }
    }
    return confirmed;
}

#import "DKProfileStudioChrome.h"
#import <math.h>

static BOOL DKProfileChromeFiniteRect(CGRect rect) {
    return isfinite(rect.origin.x) && isfinite(rect.origin.y) &&
        isfinite(rect.size.width) && isfinite(rect.size.height) &&
        rect.size.width > 0 && rect.size.height > 0;
}

static BOOL DKProfileChromeNativeView(UIView *view) {
    NSString *name = NSStringFromClass(view.class);
    return ![name hasPrefix:@"DK"] && ![name hasPrefix:@"DY778"] &&
        ![view isKindOfClass:UIVisualEffectView.class];
}

static BOOL DKProfileChromeVisible(UIView *view, UIView *root) {
    if (!view || ![view isDescendantOfView:root] || !DKProfileChromeFiniteRect(view.bounds)) return NO;
    for (UIView *node = view; node; node = node.superview) {
        if (node.hidden || node.alpha <= .01) return NO;
        if (node == root) return YES;
    }
    return NO;
}

static BOOL DKProfileChromeContainer(UIView *view) {
    // Both containers and their direct native item placement are already used by the profile hooks.
    for (NSString *name in @[@"AWEProfileNavigationContainerView", @"AWEProfileNavigationPlatformV2ContainerView"]) {
        Class cls = NSClassFromString(name);
        if (cls && [view isKindOfClass:cls]) return YES;
    }
    return NO;
}

static void DKProfileChromeAppend(NSMutableArray<UIView *> *targets, UIView *view) {
    // Prefer a complete native item over one of its nested buttons or image views.
    for (UIView *known in targets) if (view == known || [view isDescendantOfView:known]) return;
    for (UIView *known in targets.copy) if ([known isDescendantOfView:view]) [targets removeObjectIdenticalTo:known];
    [targets addObject:view];
}

static BOOL DKProfileChromeNavigationItem(UIView *view, UIView *container, UIView *root) {
    if (!DKProfileChromeNativeView(view) || !DKProfileChromeVisible(view, root)) return NO;
    CGFloat width = CGRectGetWidth(view.bounds), height = CGRectGetHeight(view.bounds);
    if (width < 24 || height < 24 || height > 80 || width > MIN(240, CGRectGetWidth(root.bounds) * .45)) return NO;
    if ([view isKindOfClass:UIScrollView.class] || [view isKindOfClass:UILabel.class] ||
        [view isKindOfClass:UIImageView.class] || [view isKindOfClass:UITableViewCell.class] ||
        [view isKindOfClass:UICollectionViewCell.class]) return NO;
    if ([view isKindOfClass:UIControl.class]) return YES;
    // A gesture-backed direct child is an existing navigation item; a generic wrapper is not.
    return view.superview == container && view.userInteractionEnabled && view.gestureRecognizers.count > 0;
}

static void DKProfileChromeNavigationTargets(UIView *container, UIView *root, NSMutableArray<UIView *> *targets) {
    NSMutableArray<UIView *> *items = [container.subviews mutableCopy];
    NSMutableArray<NSNumber *> *depths = [NSMutableArray array];
    for (__unused UIView *item in items) [depths addObject:@0];
    for (NSUInteger index = 0; index < items.count && index < 96; index++) {
        UIView *item = items[index];
        NSUInteger depth = depths[index].unsignedIntegerValue;
        if (!DKProfileChromeNativeView(item)) continue;
        if (DKProfileChromeNavigationItem(item, container, root)) {
            DKProfileChromeAppend(targets, item);
            continue;
        }
        if (depth >= 2 || !DKProfileChromeVisible(item, root)) continue;
        for (UIView *child in item.subviews) {
            if (items.count >= 96) break;
            [items addObject:child]; [depths addObject:@(depth + 1)];
        }
    }
}

static UIView *DKProfileChromePrivateWorksRow(UILabel *label, UIView *root) {
    if (![label.text isEqualToString:@"私密作品"] || !DKProfileChromeVisible(label, root)) return nil;
    CGFloat rootWidth = CGRectGetWidth(root.bounds);
    UIView *row = label.superview;
    for (NSUInteger depth = 0; row && row != root && depth < 3; depth++, row = row.superview) {
        if ([row isKindOfClass:UIScrollView.class] || [row isKindOfClass:UITableViewCell.class] ||
            [row isKindOfClass:UICollectionViewCell.class]) break;
        if (!DKProfileChromeNativeView(row) || !DKProfileChromeVisible(row, root)) continue;
        CGFloat width = CGRectGetWidth(row.bounds), height = CGRectGetHeight(row.bounds);
        if (height < 24 || height > 80 || width < rootWidth * .6 || width > rootWidth + .5) continue;
        CGRect rect = [row convertRect:row.bounds toView:root];
        if (!DKProfileChromeFiniteRect(rect) || !CGRectIntersectsRect(rect, root.bounds)) continue;
        return row;
    }
    return nil;
}

NSArray<UIView *> *DKProfileStudioChromeTargets(UIView *root) {
    if (!NSThread.isMainThread || ![root isKindOfClass:UIView.class] ||
        !root.window || !DKProfileChromeFiniteRect(root.bounds)) return @[];
    NSMutableArray<UIView *> *targets = [NSMutableArray array];
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger index = 0; index < queue.count && index < 1000; index++) {
        UIView *view = queue[index];
        if (!DKProfileChromeNativeView(view)) continue;
        if (DKProfileChromeContainer(view)) {
            DKProfileChromeNavigationTargets(view, root, targets);
            continue;
        }
        if ([view isKindOfClass:UILabel.class]) {
            UIView *row = DKProfileChromePrivateWorksRow((UILabel *)view, root);
            if (row) DKProfileChromeAppend(targets, row);
        }
        for (UIView *child in view.subviews) {
            if (queue.count >= 1000) break;
            [queue addObject:child];
        }
    }
    return targets.copy;
}

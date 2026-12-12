#import "DKProfileStudioChrome.h"
#import "DKProfileStudioScope.h"
#import <math.h>
#import <objc/message.h>
#import <objc/runtime.h>

static id DKProfileChromeObject(id object, NSString *name) {
    if (!object) return nil;
    SEL selector = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    if (!method) return nil;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != 2 || signature.methodReturnType[0] != '@') return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, selector); }
    @catch (__unused NSException *error) { return nil; }
}

static BOOL DKProfileChromeFiniteRect(CGRect rect) {
    return isfinite(rect.origin.x) && isfinite(rect.origin.y) &&
        isfinite(rect.size.width) && isfinite(rect.size.height) &&
        rect.size.width > 0 && rect.size.height > 0;
}

static BOOL DKProfileChromeNativeView(UIView *view) {
    NSString *name = NSStringFromClass(view.class);
    // This existing profile entry is inserted beside the native menu and owns
    // the same native-sized hit region. Other plugin decorations stay excluded.
    if ([name isEqualToString:@"DKProfileTopEntryButton"]) return YES;
    return ![name hasPrefix:@"DK"] && ![name hasPrefix:@"DY778"] &&
        ![view isKindOfClass:UIVisualEffectView.class];
}

static NSArray<UIView *> *DKProfileChromeTree(UIView *root, NSUInteger limit) {
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger index = 0; index < queue.count && index < limit; index++) {
        UIView *view = queue[index];
        if (!DKProfileChromeNativeView(view) || [view isKindOfClass:UIImageView.class] ||
            [view isKindOfClass:UILabel.class] || [view isKindOfClass:UITextView.class]) continue;
        for (UIView *child in view.subviews) {
            if (queue.count >= limit) break;
            if (DKProfileStudioCanDescend(root, child)) [queue addObject:child];
        }
    }
    return queue;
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
    if (view.superview != container || !view.userInteractionEnabled) return NO;
    if (view.gestureRecognizers.count > 0) return YES;
    // New navigation items wrap their native button in a separate item view.
    // Keep the complete item surface when its bounded subtree owns that button.
    for (UIView *child in DKProfileChromeTree(view, 24)) if (child != view &&
        DKProfileChromeVisible(child, root) && [child isKindOfClass:UIControl.class]) return YES;
    return NO;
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

static BOOL DKProfileChromeRootReady(UIView *root) {
    return NSThread.isMainThread && [root isKindOfClass:UIView.class] && root.window && DKProfileChromeFiniteRect(root.bounds);
}

// Some builds use a horizontal collection instead of AWESlidingTabbarView.
// Require several distinct profile titles inside one visible, single-line strip.
static BOOL DKProfileChromeTabTitle(UIView *view) {
    if (![view isKindOfClass:UILabel.class]) return NO;
    NSString *text = ((UILabel *)view).text;
    return text.length && [@[@"作品", @"日常", @"评论", @"推荐", @"收藏", @"喜欢", @"足迹", @"音乐", @"云相册"] containsObject:text];
}

static NSArray<UIView *> *DKProfileChromeStripItems(UIView *strip) {
    NSMutableArray *items = [NSMutableArray array];
    NSMutableSet *titles = [NSMutableSet set];
    CGFloat mid = CGRectGetMidY(strip.bounds);
    for (UIView *label in DKProfileChromeTree(strip, 180)) {
        if (!DKProfileChromeTabTitle(label) || !DKProfileChromeVisible(label, strip)) continue;
        CGRect rect = [label convertRect:label.bounds toView:strip];
        if (fabs(CGRectGetMidY(rect) - mid) > 12) continue;
        UIView *item = nil;
        for (UIView *node = label.superview; node && node != strip; node = node.superview) {
            if ([node isKindOfClass:UIScrollView.class] || !DKProfileChromeNativeView(node)) break;
            CGFloat w = CGRectGetWidth(node.bounds), h = CGRectGetHeight(node.bounds);
            if (w < 30 || w > 180 || h < 24 || h > CGRectGetHeight(strip.bounds) + 1) continue;
            item = node;
            if ([node isKindOfClass:UIControl.class] || [node isKindOfClass:UICollectionViewCell.class] ||
                node.gestureRecognizers.count) break;
        }
        if (!item) continue;
        [titles addObject:((UILabel *)label).text];
        DKProfileChromeAppend(items, item);
    }
    return titles.count >= 3 && items.count >= 3 && items.count <= 12 ? items : @[];
}

NSArray<UIView *> *DKProfileStudioTabContainers(UIView *root, NSArray<UIView *> *tree) {
    if (!DKProfileChromeRootReady(root)) return @[];
    Class cls = NSClassFromString(@"AWESlidingTabbarView");
    NSMutableArray<UIView *> *result = [NSMutableArray array];
    for (UIView *view in tree) if (cls && [view isKindOfClass:cls] && DKProfileChromeVisible(view, root)) {
        CGFloat width = CGRectGetWidth(view.bounds), height = CGRectGetHeight(view.bounds);
        CGRect frame = [view convertRect:view.bounds toView:root];
        if (width >= CGRectGetWidth(root.bounds) * .6 && width <= CGRectGetWidth(root.bounds) + .5 &&
            height >= 24 && height <= 96 && DKProfileChromeFiniteRect(frame) && CGRectIntersectsRect(frame, root.bounds))
            [result addObject:view];
    }
    if (result.count) return result;
    NSMutableSet *checked = [NSMutableSet set];
    CGFloat width = CGRectGetWidth(root.bounds);
    for (UIView *title in tree) {
        if (!DKProfileChromeTabTitle(title) || !DKProfileChromeVisible(title, root)) continue;
        for (UIView *row = title.superview; row && row != root; row = row.superview) {
            if ([checked containsObject:row]) break;
            [checked addObject:row];
            CGFloat h = CGRectGetHeight(row.bounds), w = CGRectGetWidth(row.bounds);
            if (w < width * .6 || w > width + 1 || h < 24 || h > 96 || !DKProfileChromeNativeView(row)) continue;
            CGRect frame = [row convertRect:row.bounds toView:root];
            if (!DKProfileChromeFiniteRect(frame) || !CGRectIntersectsRect(frame, root.bounds)) continue;
            if (DKProfileChromeStripItems(row).count) return @[row];
        }
    }
    return result;
}

NSArray<UIView *> *DKProfileStudioTabTargets(UIView *root, NSArray<UIView *> *tabs) {
    NSMutableArray<UIView *> *result = [NSMutableArray array];
    for (UIView *tab in tabs) {
        NSArray *buttons = DKProfileChromeObject(tab, @"buttonArray");
        BOOL verified = [buttons isKindOfClass:NSArray.class] && buttons.count > 0 && buttons.count <= 12;
        if (verified) {
            for (id button in buttons) if (![button isKindOfClass:UIView.class] || button == tab ||
                ![button isDescendantOfView:tab]) { verified = NO; break; }
        }
        if (verified) {
            for (UIView *button in buttons) if (DKProfileChromeVisible(button, root)) DKProfileChromeAppend(result, button);
            continue;
        }
        NSArray *strip = DKProfileChromeStripItems(tab);
        if (strip.count) { [result addObjectsFromArray:strip]; continue; }
        // The same known tabbar may expose only its horizontal scroll wrapper.
        // Restrict the fallback to direct native interactive items in that wrapper.
        UIScrollView *scroll = DKProfileChromeObject(tab, @"scrollView");
        if (![scroll isKindOfClass:UIScrollView.class] || ![scroll isDescendantOfView:tab]) continue;
        NSMutableArray<UIView *> *items = [NSMutableArray array];
        for (UIView *item in scroll.subviews) {
            if (!DKProfileChromeNativeView(item) || !DKProfileChromeVisible(item, root) ||
                [item isKindOfClass:UIScrollView.class] || [item isKindOfClass:UILabel.class] || [item isKindOfClass:UIImageView.class]) continue;
            if (![item isKindOfClass:UIControl.class] && (!item.userInteractionEnabled || item.gestureRecognizers.count == 0)) continue;
            CGFloat width = CGRectGetWidth(item.bounds), height = CGRectGetHeight(item.bounds);
            if (width < 24 || width > 180 || height < 20 || height > CGRectGetHeight(tab.bounds) + .5) continue;
            [items addObject:item];
        }
        if (items.count >= 2 && items.count <= 12) for (UIView *item in items) DKProfileChromeAppend(result, item);
    }
    return result;
}

static BOOL DKProfileChromeAdjacentRow(UIView *row, UIView *tab, UIView *root) {
    if (!DKProfileChromeNativeView(row) || !DKProfileChromeVisible(row, root) ||
        [row isKindOfClass:UIScrollView.class] || [row isKindOfClass:UILabel.class] || [row isKindOfClass:UIImageView.class]) return NO;
    CGFloat width = CGRectGetWidth(row.bounds), height = CGRectGetHeight(row.bounds);
    if (width < CGRectGetWidth(root.bounds) * .65 || width > CGRectGetWidth(root.bounds) + .5 || height < 24 || height > 88) return NO;
    CGRect frame = [row convertRect:row.bounds toView:root], tabs = [tab convertRect:tab.bounds toView:root];
    CGFloat gap = CGRectGetMinY(frame) - CGRectGetMaxY(tabs);
    if (!DKProfileChromeFiniteRect(frame) || gap < -2 || gap > 32 || !CGRectIntersectsRect(frame, root.bounds)) return NO;
    BOOL sameBody = NO;
    for (UIView *body = tab.superview; body && body != root; body = body.superview) {
        if ([row isDescendantOfView:body]) { sameBody = YES; break; }
    }
    if (!sameBody) return NO;
    BOOL cell = [row isKindOfClass:UITableViewCell.class] || [row isKindOfClass:UICollectionViewCell.class] ||
        ([row.superview isKindOfClass:UITableViewCell.class] && ((UITableViewCell *)row.superview).contentView == row) ||
        ([row.superview isKindOfClass:UICollectionViewCell.class] && ((UICollectionViewCell *)row.superview).contentView == row);
    if (!cell && ![row isKindOfClass:UIControl.class] && (!row.userInteractionEnabled || row.gestureRecognizers.count == 0)) return NO;
    // The short row immediately under the verified tabs has a small thumbnail
    // and native text/accessory content. A work's large media cover cannot pass.
    NSUInteger images = 0, labels = 0;
    BOOL title = NO, thumbnail = NO, accessory = NO;
    for (UIView *child in DKProfileChromeTree(row, 60)) {
        if (child == row || !DKProfileChromeVisible(child, root)) continue;
        CGRect item = [child convertRect:child.bounds toView:row];
        if ([child isKindOfClass:UILabel.class]) {
            labels++;
            if ([((UILabel *)child).text isEqualToString:@"私密作品"]) title = YES;
            else if (CGRectGetMinX(item) >= width * .7 && CGRectGetWidth(item) <= width * .3) accessory = YES;
        }
        if ([child isKindOfClass:UIImageView.class]) {
            CGFloat w = CGRectGetWidth(child.bounds), h = CGRectGetHeight(child.bounds);
            if (w >= 12 && w <= 70 && h >= 12 && h <= 70) {
                images++;
                if (CGRectGetMinX(item) < width * .22) thumbnail = YES;
                if (CGRectGetMinX(item) >= width * .7) accessory = YES;
            }
            else if (w > 90 || h > 90) return NO;
        }
    }
    // Text is an additional semantic confirmation, never the sole selector.
    // Unknown/localized rows retain native appearance rather than styling a
    // publishing prompt or another short item at the same geometric boundary.
    return title && thumbnail && accessory && images >= 1 && images <= 4 && labels >= 1 && labels <= 5;
}

NSArray<UIView *> *DKProfileStudioChromeTargets(UIView *root, NSArray<UIView *> *tree, NSArray<UIView *> *tabs) {
    if (!DKProfileChromeRootReady(root)) return @[];
    NSMutableArray<UIView *> *targets = [NSMutableArray array];
    NSMutableArray<UIView *> *rows = [NSMutableArray array];
    for (UIView *view in tree) {
        if (!DKProfileChromeNativeView(view)) continue;
        if (DKProfileChromeContainer(view)) {
            DKProfileChromeNavigationTargets(view, root, targets);
            continue;
        }
        for (UIView *tab in tabs) if (DKProfileChromeAdjacentRow(view, tab, root)) DKProfileChromeAppend(rows, view);
    }
    // Multiple unrelated rows at the boundary are ambiguous; keep them native.
    if (rows.count == 1) DKProfileChromeAppend(targets, rows.firstObject);
    return targets.copy;
}

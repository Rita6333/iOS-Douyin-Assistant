#import "DKProfileStudioWorksLayout.h"
#import "DKProfileStudioScope.h"
#import "DKLicense.h"
#import "DY778Core.h"
#import <objc/runtime.h>
#include <math.h>
#include <string.h>

static char DKPSWorksKey;
static NSHashTable<UICollectionView *> *DKPSWorksCollections;
static NSMutableSet<NSString *> *DKPSWorksHooks;

@interface DKPSWorksState : NSObject
@property(nonatomic, weak) UICollectionView *collection;
@property(nonatomic, weak) UICollectionViewFlowLayout *layout;
@property(nonatomic, weak) UIView *root, *header;
@property(nonatomic, weak) id source, delegate;
@property(nonatomic, copy) NSString *account;
@property(nonatomic) CGSize nativeSize, appliedSize, estimatedSize;
@property(nonatomic) CGFloat nativeLine, nativeInteritem, appliedLine, appliedInteritem;
@property(nonatomic) UIEdgeInsets nativeInset, appliedInset;
@property(nonatomic) BOOL enabled, checking, restoring;
@property(nonatomic) NSUInteger nativeDepth;
@end
@implementation DKPSWorksState @end

static BOOL DKPSWorksMethod(Class cls, SEL selector, const char *result, NSArray<NSString *> *arguments) {
    Method method = class_getInstanceMethod(cls, selector); if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != arguments.count + 2 || strcmp(signature.methodReturnType, result)) return NO;
    for (NSUInteger i = 0; i < arguments.count; i++)
        if (strcmp([signature getArgumentTypeAtIndex:i + 2], arguments[i].UTF8String)) return NO;
    return YES;
}

static BOOL DKPSWorksPlainFlow(UICollectionViewFlowLayout *layout) {
    // A custom flow subclass may implement waterfall/compositional placement.
    return object_getClass(layout) == UICollectionViewFlowLayout.class &&
        layout.scrollDirection == UICollectionViewScrollDirectionVertical && CGSizeEqualToSize(layout.estimatedItemSize, CGSizeZero);
}

static void DKPSWorksRestoreState(DKPSWorksState *state) {
    if (!state || state.restoring) return;
    state.restoring = YES; state.enabled = NO;
    UICollectionViewFlowLayout *layout = state.layout;
    if (CGSizeEqualToSize(layout.itemSize, state.appliedSize)) layout.itemSize = state.nativeSize;
    if (layout.minimumLineSpacing == state.appliedLine) layout.minimumLineSpacing = state.nativeLine;
    if (layout.minimumInteritemSpacing == state.appliedInteritem) layout.minimumInteritemSpacing = state.nativeInteritem;
    if (UIEdgeInsetsEqualToEdgeInsets(layout.sectionInset, state.appliedInset)) layout.sectionInset = state.nativeInset;
    // estimatedItemSize is captured to reject self-sizing; it is never written.
    [layout invalidateLayout]; state.restoring = NO;
}

static BOOL DKPSWorksIdentity(DKPSWorksState *state) {
    if (!NSThread.isMainThread || !state.enabled || state.checking || state.restoring || state.nativeDepth) return NO;
    state.checking = YES;
    BOOL valid = NO;
    @try {
        UICollectionView *collection = state.collection;
        valid = collection.window && collection.collectionViewLayout == state.layout && DKPSWorksPlainFlow(state.layout) &&
            collection.dataSource == state.source && collection.delegate == state.delegate &&
            state.root.window == collection.window && [state.account isEqual:DY778CurrentAccountID()] &&
            DKLicenseIsAuthorized() && DKProfileStudioIsOwnHeader(state.header) &&
            DKProfileStudioSamePage(state.root, state.header) && DKProfileStudioSamePage(state.root, collection);
    } @catch (__unused NSException *exception) { valid = NO; }
    @finally { state.checking = NO; }
    if (!valid) DKPSWorksRestoreState(state);
    return valid;
}

static CGSize DKPSWorksSize(UICollectionView *collection, UIEdgeInsets inset) {
    CGFloat available = CGRectGetWidth(collection.bounds) - collection.adjustedContentInset.left - collection.adjustedContentInset.right - inset.left - inset.right;
    CGFloat scale = MAX(1, collection.traitCollection.displayScale);
    CGFloat width = floor((available - 4) / 3 * scale) / scale;
    if (!isfinite(width) || width < 32 || width > 1000) return CGSizeZero;
    return CGSizeMake(width, floor(width * 1.33 * scale) / scale);
}

static BOOL DKPSWorksHookDelegate(id delegate) {
    // A collection with no metric delegate uses flow.itemSize directly.
    Class cls = object_getClass(delegate); if (!cls) return YES;
    if (!DKPSWorksHooks) DKPSWorksHooks = [NSMutableSet set];
    SEL selector = @selector(collectionView:layout:sizeForItemAtIndexPath:);
    Method nativeSizeMethod = class_getInstanceMethod(cls, selector);
    if (nativeSizeMethod && !DKPSWorksMethod(cls, selector, @encode(CGSize), @[@"@", @"@", @"@"])) return NO;
    if (nativeSizeMethod) {
        NSString *key = [NSStringFromClass(cls) stringByAppendingString:NSStringFromSelector(selector)];
        if (![DKPSWorksHooks containsObject:key]) {
            IMP original = method_getImplementation(nativeSizeMethod);
            IMP replacement = imp_implementationWithBlock(^CGSize(id owner, UICollectionView *collection, UICollectionViewLayout *layout, NSIndexPath *path) {
                DKPSWorksState *state = objc_getAssociatedObject(collection, &DKPSWorksKey);
                // Always call the native callback first using its typed IMP;
                // inherited hooks and native recursive queries remain native.
                state.nativeDepth++;
                CGSize size;
                @try { size = ((CGSize (*)(id, SEL, id, id, id))original)(owner, selector, collection, layout, path); }
                @finally { state.nativeDepth--; }
                if (owner != state.delegate || layout != state.layout || !DKPSWorksIdentity(state)) return size;
                CGSize desired = DKPSWorksSize(collection, state.appliedInset);
                return CGSizeEqualToSize(desired, CGSizeZero) ? size : desired;
            });
            class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(nativeSizeMethod)); [DKPSWorksHooks addObject:key];
        }
    }
    // A native flow delegate can override the layout's spacing/inset properties.
    // Match those callbacks too, only for the same verified work collection.
    for (NSString *name in @[@"collectionView:layout:minimumLineSpacingForSectionAtIndex:", @"collectionView:layout:minimumInteritemSpacingForSectionAtIndex:"]) {
        SEL spacing = NSSelectorFromString(name); Method method = class_getInstanceMethod(cls, spacing);
        if (!method) continue;
        if (!DKPSWorksMethod(cls, spacing, @encode(CGFloat), @[@"@", @"@", @(@encode(NSInteger))])) return NO;
        NSString *key = [NSStringFromClass(cls) stringByAppendingString:name];
        if ([DKPSWorksHooks containsObject:key]) continue;
        IMP original = method_getImplementation(method); BOOL line = [name containsString:@"minimumLine"];
        IMP replacement = imp_implementationWithBlock(^CGFloat(id owner, UICollectionView *collection, UICollectionViewLayout *layout, NSInteger section) {
            DKPSWorksState *state = objc_getAssociatedObject(collection, &DKPSWorksKey); state.nativeDepth++;
            CGFloat native;
            @try { native = ((CGFloat (*)(id, SEL, id, id, NSInteger))original)(owner, spacing, collection, layout, section); }
            @finally { state.nativeDepth--; }
            return owner == state.delegate && layout == state.layout && DKPSWorksIdentity(state)
                ? (line ? state.appliedLine : state.appliedInteritem) : native;
        });
        class_replaceMethod(cls, spacing, replacement, method_getTypeEncoding(method)); [DKPSWorksHooks addObject:key];
    }
    SEL inset = @selector(collectionView:layout:insetForSectionAtIndex:); Method method = class_getInstanceMethod(cls, inset);
    if (method) {
        if (!DKPSWorksMethod(cls, inset, @encode(UIEdgeInsets), @[@"@", @"@", @(@encode(NSInteger))])) return NO;
        NSString *key = [NSStringFromClass(cls) stringByAppendingString:NSStringFromSelector(inset)];
        if (![DKPSWorksHooks containsObject:key]) {
            IMP original = method_getImplementation(method);
            IMP replacement = imp_implementationWithBlock(^UIEdgeInsets(id owner, UICollectionView *collection, UICollectionViewLayout *layout, NSInteger section) {
                DKPSWorksState *state = objc_getAssociatedObject(collection, &DKPSWorksKey); state.nativeDepth++;
                UIEdgeInsets native;
                @try { native = ((UIEdgeInsets (*)(id, SEL, id, id, NSInteger))original)(owner, inset, collection, layout, section); }
                @finally { state.nativeDepth--; }
                return owner == state.delegate && layout == state.layout && DKPSWorksIdentity(state) ? state.appliedInset : native;
            });
            class_replaceMethod(cls, inset, replacement, method_getTypeEncoding(method)); [DKPSWorksHooks addObject:key];
        }
    }
    return YES;
}

static BOOL DKPSWorksVerifiedCollection(UICollectionView *collection, Class cellClass) {
    if (!collection.window || !DKPSWorksPlainFlow((id)collection.collectionViewLayout) || !collection.visibleCells.count) return NO;
    for (UICollectionViewCell *cell in collection.visibleCells) if (![cell isKindOfClass:cellClass]) return NO;
    return YES;
}

void DKProfileStudioWorksRestore(UIView *root) {
    if (!NSThread.isMainThread || !root) return;
    for (UICollectionView *collection in DKPSWorksCollections.allObjects) {
        DKPSWorksState *state = objc_getAssociatedObject(collection, &DKPSWorksKey);
        // A moved collection retains its old root binding until the destination
        // claims it. Restoring one page cannot undo another page's new binding.
        if (state.root == root) DKPSWorksRestoreState(state);
    }
}

BOOL DKProfileStudioWorksApply(UIView *root, UIView *header, BOOL enabled) {
    if (!NSThread.isMainThread || !root) return NO;
    if (!enabled || !DKProfileStudioIsOwnHeader(header) || !DKProfileStudioSamePage(root, header) || !DKLicenseIsAuthorized() || !DY778CurrentAccountID().length) {
        DKProfileStudioWorksRestore(root); return NO;
    }
    if (!DKPSWorksCollections) DKPSWorksCollections = [NSHashTable weakObjectsHashTable];
    Class work = NSClassFromString(@"AWEUserWorkCollectionViewComponentCell");
    if (!work) { DKProfileStudioWorksRestore(root); return NO; }
    NSMutableSet<UICollectionView *> *candidates = [NSMutableSet set];
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < queue.count && i < 1600; i++) {
        UIView *view = queue[i];
        if ([view isKindOfClass:work]) {
            for (UIView *ancestor = view.superview; ancestor; ancestor = ancestor.superview) {
                if ([ancestor isKindOfClass:UICollectionView.class]) { [candidates addObject:(id)ancestor]; break; }
                if (ancestor == root) break;
            }
            continue;
        }
        if ([view isKindOfClass:UIImageView.class] || [view isKindOfClass:UILabel.class] || [view isKindOfClass:UIVisualEffectView.class]) continue;
        for (UIView *child in view.subviews) {
            if (queue.count == 1600) break;
            if (DKProfileStudioSamePage(root, child)) [queue addObject:child];
        }
    }
    for (UICollectionView *collection in DKPSWorksCollections.allObjects) {
        DKPSWorksState *state = objc_getAssociatedObject(collection, &DKPSWorksKey);
        if (state.root == root && (![candidates containsObject:collection] || !DKPSWorksVerifiedCollection(collection, work))) DKPSWorksRestoreState(state);
    }
    BOOL applied = NO;
    for (UICollectionView *collection in candidates) {
        DKPSWorksState *state = objc_getAssociatedObject(collection, &DKPSWorksKey);
        if (!DKPSWorksVerifiedCollection(collection, work) || !DKPSWorksHookDelegate(collection.delegate)) {
            DKPSWorksRestoreState(state); continue;
        }
        UICollectionViewFlowLayout *layout = (id)collection.collectionViewLayout;
        BOOL bound = state && state.enabled && state.layout == layout && state.root == root && state.header == header &&
            state.source == collection.dataSource && state.delegate == collection.delegate && [state.account isEqual:DY778CurrentAccountID()];
        if (state && !bound) DKPSWorksRestoreState(state);
        if (!state) {
            state = [DKPSWorksState new]; state.collection = collection;
            objc_setAssociatedObject(collection, &DKPSWorksKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!bound || !CGSizeEqualToSize(layout.itemSize, state.appliedSize)) state.nativeSize = layout.itemSize;
        if (!bound || layout.minimumLineSpacing != state.appliedLine) state.nativeLine = layout.minimumLineSpacing;
        if (!bound || layout.minimumInteritemSpacing != state.appliedInteritem) state.nativeInteritem = layout.minimumInteritemSpacing;
        if (!bound || !UIEdgeInsetsEqualToEdgeInsets(layout.sectionInset, state.appliedInset)) state.nativeInset = layout.sectionInset;
        state.estimatedSize = layout.estimatedItemSize;
        state.appliedInset = UIEdgeInsetsMake(state.nativeInset.top, 0, state.nativeInset.bottom, 0);
        CGSize size = DKPSWorksSize(collection, state.appliedInset); if (CGSizeEqualToSize(size, CGSizeZero)) continue;
        BOOL changed = !bound || !CGSizeEqualToSize(layout.itemSize, size) || layout.minimumLineSpacing != 2 ||
            layout.minimumInteritemSpacing != 2 || !UIEdgeInsetsEqualToEdgeInsets(layout.sectionInset, state.appliedInset);
        state.root = root; state.header = header; state.layout = layout; state.account = DY778CurrentAccountID();
        state.source = collection.dataSource; state.delegate = collection.delegate; state.enabled = YES;
        state.appliedSize = size; state.appliedLine = state.appliedInteritem = 2;
        if (!CGSizeEqualToSize(layout.itemSize, size)) layout.itemSize = size;
        if (layout.minimumLineSpacing != 2) layout.minimumLineSpacing = 2;
        if (layout.minimumInteritemSpacing != 2) layout.minimumInteritemSpacing = 2;
        if (!UIEdgeInsetsEqualToEdgeInsets(layout.sectionInset, state.appliedInset)) layout.sectionInset = state.appliedInset;
        [DKPSWorksCollections addObject:collection];
        if (changed) [layout invalidateLayout];
        applied = YES;
    }
    return applied;
}

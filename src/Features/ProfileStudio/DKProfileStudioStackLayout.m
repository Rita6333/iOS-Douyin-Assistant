#import "DKProfileStudioStackLayout.h"
#import "DKProfileStudioStackGeometry.h"
#import "DKProfileStudioScope.h"
#import "DKLicense.h"
#import "DY778Core.h"
#import <objc/runtime.h>
#include <string.h>

static char DKPSStackKey;
@interface DKPSStackResize : NSObject
@property(nonatomic, weak) UIView *view;
@property(nonatomic) CGRect baseline, applied;
@end
@implementation DKPSStackResize @end
@interface DKPSStackState : NSObject
@property(nonatomic, weak) UICollectionView *collection;
@property(nonatomic, weak) UIView *header;
@property(nonatomic, weak) UICollectionViewLayout *layout;
@property(nonatomic, weak) UICollectionViewCell *avatar, *name;
@property(nonatomic, weak) id source, delegate;
@property(nonatomic, copy) NSIndexPath *avatarPath, *namePath;
@property(nonatomic, copy) NSString *account, *status;
@property(nonatomic) DKPSStackGeometry geometry;
@property(nonatomic) BOOL enabled, checking, containmentRejected;
@property(nonatomic) NSUInteger containmentAttempts;
@property(nonatomic) CGFloat rejectedHeight;
@property(nonatomic) NSUInteger nativeDepth;
@property(nonatomic, weak) DKPSStackState *parentOwner;
@property(nonatomic, weak) UICollectionView *parentCollection;
@property(nonatomic, strong) NSArray<DKPSStackResize *> *resized;
@property(nonatomic, copy) NSDictionary<NSIndexPath *, NSValue *> *accessoryFrames, *nativeAccessoryFrames;
@end
@implementation DKPSStackState @end

@interface DKPSStackHooks : NSObject
@property(nonatomic) IMP elements, item, contentSize, boundsChange;
@end
@implementation DKPSStackHooks @end
static NSMutableDictionary<NSString *, DKPSStackHooks *> *DKPSStackInstalled;
static BOOL DKPSStackApplyDepth(UICollectionView *, UICollectionViewCell *, UICollectionViewCell *, CGFloat, NSUInteger);
static UIView *DKPSStackHeader(DKPSStackState *state) {
    // An outer reservation inherits the verified inner header. The header can
    // sit inside the outer collection's one owned full-width container cell.
    if (state.parentOwner) return state.parentOwner.header;
    Class cls = NSClassFromString(@"AWEProfileHeaderMyProfileView");
    for (UIView *node = state.collection; node; node = node.superview)
        if (cls && [node isKindOfClass:cls]) return node;
    return nil;
}
static BOOL DKPSStackOwnPage(DKPSStackState *state) {
    UIView *header = state.header; UICollectionView *collection = state.collection;
    if (!header || !collection || !DKProfileStudioIsOwnHeader(header)) return NO;
    if ([collection isDescendantOfView:header]) return DKProfileStudioSamePage(header, collection);
    return state.parentOwner && [header isDescendantOfView:collection] && DKProfileStudioSamePage(collection, header);
}
static void DKPSStackReleaseParent(DKPSStackState *state) {
    for (DKPSStackResize *resize in state.resized.reverseObjectEnumerator)
        if (CGRectEqualToRect(resize.view.frame,resize.applied)) resize.view.frame = resize.baseline;
    state.resized = nil;
    DKPSStackState *parent = objc_getAssociatedObject(state.parentCollection,&DKPSStackKey);
    if (parent.parentOwner == state) { parent.parentOwner = nil; DKProfileStudioStackRestore(state.parentCollection); }
    state.parentCollection = nil;
}

static DKPSStackRect DKPSStackRectFromCGRect(CGRect r) { return (DKPSStackRect){r.origin.x,r.origin.y,r.size.width,r.size.height}; }
static CGRect DKPSStackCGRect(DKPSStackRect r) { return CGRectMake(r.x,r.y,r.width,r.height); }
static NSValue *DKPSStackRectValue(CGRect rect) { return [NSValue valueWithBytes:&rect objCType:@encode(CGRect)]; }
static BOOL DKPSStackReadRect(id value, CGRect *rect) {
    if (![value isKindOfClass:NSValue.class] || strcmp([value objCType], @encode(CGRect))) return NO;
    @try { [value getValue:rect size:sizeof(CGRect)]; return DKPSStackRectValid(DKPSStackRectFromCGRect(*rect)); }
    @catch (__unused NSException *exception) { return NO; }
}
static void DKPSStackClearAccessories(DKPSStackState *state) {
    state.accessoryFrames = state.nativeAccessoryFrames = nil;
}
static BOOL DKPSStackMethod(Class cls, SEL selector, const char *result, NSArray<NSString *> *arguments) {
    Method method = class_getInstanceMethod(cls, selector); if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (strcmp(signature.methodReturnType,result) || signature.numberOfArguments != arguments.count + 2) return NO;
    for (NSUInteger i=0;i<arguments.count;i++) if (strcmp([signature getArgumentTypeAtIndex:i+2],arguments[i].UTF8String)) return NO;
    return YES;
}
static BOOL DKPSStackIdentity(DKPSStackState *state) {
    if (!state.enabled || state.checking || state.nativeDepth || !state.geometry.valid) return NO;
    state.checking = YES;
    @try {
        UICollectionView *c = state.collection;
        BOOL valid = NSThread.isMainThread && c && c.window && DKPSStackOwnPage(state) && c.collectionViewLayout == state.layout &&
            c.dataSource == state.source && c.delegate == state.delegate && [state.account isEqual:DY778CurrentAccountID()] && DKLicenseIsAuthorized() &&
            [state.avatar isDescendantOfView:c] && [state.name isDescendantOfView:c] &&
            [[c indexPathForCell:state.avatar] isEqual:state.avatarPath] && [[c indexPathForCell:state.name] isEqual:state.namePath];
        if (!valid) DKPSStackClearAccessories(state);
        return valid;
    } @catch (__unused NSException *exception) { DKPSStackClearAccessories(state); return NO; }
    @finally { state.checking = NO; }
}
static UICollectionViewLayoutAttributes *DKPSStackAttribute(DKPSStackState *state, UICollectionViewLayoutAttributes *attribute) {
    if (![attribute isKindOfClass:UICollectionViewLayoutAttributes.class]) return attribute;
    unsigned identity = 0;
    if (attribute.representedElementCategory == UICollectionElementCategoryCell) {
        if ([attribute.indexPath isEqual:state.avatarPath]) identity = 1;
        else if ([attribute.indexPath isEqual:state.namePath]) identity = 2;
    }
    UICollectionViewLayoutAttributes *copy = [attribute copy];
    copy.frame = DKPSStackCGRect(DKPSStackMove(state.geometry, DKPSStackRectFromCGRect(attribute.frame), identity,
        attribute.representedElementCategory == UICollectionElementCategoryDecorationView));
    if (attribute.representedElementCategory == UICollectionElementCategoryCell && state.accessoryFrames[attribute.indexPath]) {
        CGRect native, desired;
        if (DKPSStackReadRect(state.nativeAccessoryFrames[attribute.indexPath], &native) && CGRectEqualToRect(native, attribute.frame) &&
            DKPSStackReadRect(state.accessoryFrames[attribute.indexPath], &desired)) {
            copy.frame = desired; copy.zIndex = MAX(copy.zIndex, 1);
        } else DKPSStackClearAccessories(state);
    }
    return copy;
}

static DKPSStackHooks *DKPSStackInstall(UICollectionViewLayout *layout) {
    Class cls = object_getClass(layout); if (!cls) return nil;
    if (!DKPSStackInstalled) DKPSStackInstalled = [NSMutableDictionary dictionary];
    NSString *key = NSStringFromClass(cls); DKPSStackHooks *hooks = DKPSStackInstalled[key]; if (hooks) return hooks;
    SEL elements = @selector(layoutAttributesForElementsInRect:), item = @selector(layoutAttributesForItemAtIndexPath:);
    SEL contentSize = @selector(collectionViewContentSize), boundsChange = @selector(shouldInvalidateLayoutForBoundsChange:);
    BOOL boolean = DKPSStackMethod(cls,boundsChange,"B",@[@(@encode(CGRect))]) || DKPSStackMethod(cls,boundsChange,"c",@[@(@encode(CGRect))]);
    if (!DKPSStackMethod(cls,elements,"@",@[@(@encode(CGRect))]) || !DKPSStackMethod(cls,item,"@",@[@"@"]) ||
        !DKPSStackMethod(cls,contentSize,@encode(CGSize),@[]) || !boolean) return nil;
    hooks = [DKPSStackHooks new];
    hooks.elements = method_getImplementation(class_getInstanceMethod(cls,elements));
    hooks.item = method_getImplementation(class_getInstanceMethod(cls,item));
    hooks.contentSize = method_getImplementation(class_getInstanceMethod(cls,contentSize));
    hooks.boundsChange = method_getImplementation(class_getInstanceMethod(cls,boundsChange));
    DKPSStackInstalled[key] = hooks;

    IMP elementsIMP = hooks.elements;
    IMP replacement = imp_implementationWithBlock(^NSArray *(UICollectionViewLayout *owner, CGRect rect) {
        DKPSStackState *state = objc_getAssociatedObject(owner.collectionView,&DKPSStackKey);
        BOOL active = DKPSStackIdentity(state);
        CGRect query = active ? DKPSStackCGRect(DKPSStackQuery(state.geometry, DKPSStackRectFromCGRect(rect))) : rect;
        // A relocated edit cell can enter the visible nickname row from well
        // below the requested native rectangle. Include its original position
        // before calling the native layout, then filter in displayed space.
        if (active) for (NSIndexPath *path in state.accessoryFrames) {
            CGRect desired, native;
            if (DKPSStackReadRect(state.accessoryFrames[path], &desired) && CGRectIntersectsRect(desired, rect) &&
                DKPSStackReadRect(state.nativeAccessoryFrames[path], &native)) query = CGRectUnion(query, native);
        }
        state.nativeDepth++;
        NSArray *native;
        @try { native = ((id (*)(id,SEL,CGRect))elementsIMP)(owner,elements,query); }
        @finally { state.nativeDepth--; }
        if (!active || ![native isKindOfClass:NSArray.class]) return native;
        NSMutableArray *result = [NSMutableArray arrayWithCapacity:native.count];
        for (UICollectionViewLayoutAttributes *attribute in native) {
            if (![attribute isKindOfClass:UICollectionViewLayoutAttributes.class]) continue;
            UICollectionViewLayoutAttributes *moved = DKPSStackAttribute(state,attribute);
            if (CGRectIntersectsRect(moved.frame,rect)) [result addObject:moved];
        }
        return result;
    });
    class_replaceMethod(cls,elements,replacement,method_getTypeEncoding(class_getInstanceMethod(cls,elements)));
    IMP itemIMP = hooks.item;
    replacement = imp_implementationWithBlock(^UICollectionViewLayoutAttributes *(UICollectionViewLayout *owner, NSIndexPath *path) {
        DKPSStackState *state = objc_getAssociatedObject(owner.collectionView,&DKPSStackKey);
        BOOL active = DKPSStackIdentity(state); state.nativeDepth++;
        UICollectionViewLayoutAttributes *native;
        @try { native = ((id (*)(id,SEL,id))itemIMP)(owner,item,path); }
        @finally { state.nativeDepth--; }
        return active ? DKPSStackAttribute(state,native) : native;
    });
    class_replaceMethod(cls,item,replacement,method_getTypeEncoding(class_getInstanceMethod(cls,item)));
    // UIKit can fetch supplementary/decoration attributes individually after
    // enumerating the visible rectangle. Keep those requests in the same space.
    for (NSString *methodName in @[@"layoutAttributesForSupplementaryViewOfKind:atIndexPath:", @"layoutAttributesForDecorationViewOfKind:atIndexPath:"]) {
        SEL extraSelector = NSSelectorFromString(methodName);
        if (!DKPSStackMethod(cls,extraSelector,"@",@[@"@",@"@"])) continue;
        Method method = class_getInstanceMethod(cls,extraSelector); IMP extraIMP = method_getImplementation(method);
        IMP extraReplacement = imp_implementationWithBlock(^UICollectionViewLayoutAttributes *(UICollectionViewLayout *owner, NSString *kind, NSIndexPath *path) {
            DKPSStackState *state = objc_getAssociatedObject(owner.collectionView,&DKPSStackKey);
            BOOL active = DKPSStackIdentity(state); state.nativeDepth++;
            UICollectionViewLayoutAttributes *native;
            @try { native = ((id (*)(id,SEL,id,id))extraIMP)(owner,extraSelector,kind,path); }
            @finally { state.nativeDepth--; }
            return active ? DKPSStackAttribute(state,native) : native;
        });
        class_replaceMethod(cls,extraSelector,extraReplacement,method_getTypeEncoding(method));
    }
    IMP sizeIMP = hooks.contentSize;
    replacement = imp_implementationWithBlock(^CGSize(UICollectionViewLayout *owner) {
        DKPSStackState *state = objc_getAssociatedObject(owner.collectionView,&DKPSStackKey);
        BOOL active = DKPSStackIdentity(state); state.nativeDepth++;
        CGSize size;
        @try { size = ((CGSize (*)(id,SEL))sizeIMP)(owner,contentSize); }
        @finally { state.nativeDepth--; }
        if (active && isfinite(size.height) && size.height >= 0) size.height = MAX(size.height + state.geometry.addedHeight,state.geometry.bottom);
        return size;
    });
    class_replaceMethod(cls,contentSize,replacement,method_getTypeEncoding(class_getInstanceMethod(cls,contentSize)));
    IMP boundsIMP = hooks.boundsChange;
    replacement = imp_implementationWithBlock(^BOOL(UICollectionViewLayout *owner, CGRect bounds) {
        DKPSStackState *state = objc_getAssociatedObject(owner.collectionView,&DKPSStackKey);
        BOOL active = DKPSStackIdentity(state); state.nativeDepth++;
        BOOL native;
        @try { native = ((BOOL (*)(id,SEL,CGRect))boundsIMP)(owner,boundsChange,bounds); }
        @finally { state.nativeDepth--; }
        return native || (active && fabs(CGRectGetWidth(bounds)-CGRectGetWidth(owner.collectionView.bounds)) > .5);
    });
    class_replaceMethod(cls,boundsChange,replacement,method_getTypeEncoding(class_getInstanceMethod(cls,boundsChange)));
    return hooks;
}

void DKProfileStudioStackRestore(UICollectionView *collection) {
    if (!NSThread.isMainThread) return;
    DKPSStackState *state = objc_getAssociatedObject(collection,&DKPSStackKey); if (!state) return;
    state.enabled = NO; state.status = @"资料布局已恢复";
    DKPSStackClearAccessories(state);
    state.containmentRejected = NO; state.containmentAttempts = 0; state.rejectedHeight = 0;
    DKPSStackReleaseParent(state);
    [state.layout invalidateLayout]; [collection.superview setNeedsLayout];
}
NSString *DKProfileStudioStackStatus(UICollectionView *collection) {
    return ((DKPSStackState *)objc_getAssociatedObject(collection,&DKPSStackKey)).status ?: @"等待识别原生资料列表";
}
CGRect DKProfileStudioStackBaseFrame(UICollectionView *collection, UICollectionViewCell *cell) {
    DKPSStackState *state = objc_getAssociatedObject(collection,&DKPSStackKey);
    if (!DKPSStackIdentity(state) || ![cell isDescendantOfView:collection]) return CGRectNull;
    if (cell == state.avatar) return DKPSStackCGRect(state.geometry.avatar);
    if (cell == state.name) return DKPSStackCGRect(state.geometry.name);
    NSIndexPath *path = [collection indexPathForCell:cell];
    DKPSStackHooks *hooks = DKPSStackInstalled[NSStringFromClass(object_getClass(state.layout))];
    if (!path || !hooks) return CGRectNull;
    UICollectionViewLayoutAttributes *attribute = nil;
    state.nativeDepth++;
    @try { attribute = ((id (*)(id,SEL,id))hooks.item)(state.layout,@selector(layoutAttributesForItemAtIndexPath:),path); }
    @catch (__unused NSException *exception) { return CGRectNull; }
    @finally { state.nativeDepth--; }
    return [attribute isKindOfClass:UICollectionViewLayoutAttributes.class] &&
        attribute.representedElementCategory == UICollectionElementCategoryCell && [attribute.indexPath isEqual:path] &&
        CGRectIsNull(attribute.frame) == NO ?
        DKPSStackCGRect(DKPSStackMove(state.geometry, DKPSStackRectFromCGRect(attribute.frame), 0, false)) : CGRectNull;
}
CGFloat DKProfileStudioStackAddedHeight(UICollectionView *collection) {
    DKPSStackState *state = objc_getAssociatedObject(collection,&DKPSStackKey);
    return DKPSStackIdentity(state) ? state.geometry.addedHeight : 0;
}
CGFloat DKProfileStudioStackNativeHeight(UICollectionView *collection, CGFloat (^query)(void)) {
    if (!query) return 0;
    DKPSStackState *state = objc_getAssociatedObject(collection, &DKPSStackKey);
    state.nativeDepth++;
    @try { return query(); }
    @finally { state.nativeDepth--; }
}
BOOL DKProfileStudioStackSetAccessoryFrames(UICollectionView *collection, NSDictionary<NSIndexPath *, NSValue *> *frames) {
    if (!NSThread.isMainThread || ![frames isKindOfClass:NSDictionary.class] || frames.count > 3) return NO;
    DKPSStackState *state = objc_getAssociatedObject(collection, &DKPSStackKey);
    if (!frames.count) {
        if (state.accessoryFrames.count) { DKPSStackClearAccessories(state); [state.layout invalidateLayout]; }
        return YES;
    }
    if (!DKPSStackIdentity(state)) return NO;
    DKPSStackHooks *hooks = DKPSStackInstalled[NSStringFromClass(object_getClass(state.layout))];
    if (!hooks) return NO;
    NSMutableDictionary *desiredFrames = [NSMutableDictionary dictionary], *nativeFrames = [NSMutableDictionary dictionary];
    state.nativeDepth++;
    @try {
        CGSize size = ((CGSize (*)(id, SEL))hooks.contentSize)(state.layout, @selector(collectionViewContentSize));
        CGFloat left = collection.adjustedContentInset.left;
        CGFloat width = CGRectGetWidth(collection.bounds) - left - collection.adjustedContentInset.right;
        CGFloat height = MAX(size.height + state.geometry.addedHeight, state.geometry.bottom);
        if (!isfinite(size.height) || size.height <= 0 || !isfinite(width) || width <= 0 || !isfinite(height)) return NO;
        CGRect header = CGRectMake(left, 0, width, height);
        CGRect nativeHeader = CGRectMake(left, 0, width, size.height);
        for (id key in frames) {
            if (![key isKindOfClass:NSIndexPath.class] || !((NSIndexPath *)key).length ||
                [key isEqual:state.avatarPath] || [key isEqual:state.namePath]) return NO;
            CGRect desired;
            if (!DKPSStackReadRect(frames[key], &desired) || !CGRectContainsRect(CGRectInset(header, -.5, -.5), desired)) return NO;
            UICollectionViewLayoutAttributes *native = ((id (*)(id, SEL, id))hooks.item)(state.layout, @selector(layoutAttributesForItemAtIndexPath:), key);
            if (![native isKindOfClass:UICollectionViewLayoutAttributes.class] || native.representedElementCategory != UICollectionElementCategoryCell ||
                ![native.indexPath isEqual:key] || !DKPSStackRectValid(DKPSStackRectFromCGRect(native.frame)) ||
                !CGRectContainsRect(CGRectInset(nativeHeader, -.5, -.5), native.frame)) return NO;
            desiredFrames[key] = DKPSStackRectValue(desired); nativeFrames[key] = DKPSStackRectValue(native.frame);
        }
    } @catch (__unused NSException *exception) { return NO; }
    @finally { state.nativeDepth--; }
    BOOL changed = ![state.accessoryFrames isEqualToDictionary:desiredFrames] || ![state.nativeAccessoryFrames isEqualToDictionary:nativeFrames];
    state.accessoryFrames = desiredFrames; state.nativeAccessoryFrames = nativeFrames;
    if (changed) [state.layout invalidateLayout];
    return YES;
}

static BOOL DKPSStackPlainTransform(UIView *view) {
    CGAffineTransform t = view.transform;
    return fabs(t.a-1) <= .001 && fabs(t.d-1) <= .001 && fabs(t.b) <= .001 && fabs(t.c) <= .001;
}
static DKPSStackResize *DKPSStackResizeFor(DKPSStackState *state, UIView *view) {
    for (DKPSStackResize *resize in state.resized) if (resize.view == view) return resize;
    DKPSStackResize *resize = [DKPSStackResize new]; resize.view = view; resize.baseline = resize.applied = view.frame;
    return resize;
}
static CGRect DKPSStackResizeBaseline(DKPSStackResize *resize) {
    return CGRectEqualToRect(resize.view.frame,resize.applied) ? resize.baseline : resize.view.frame;
}
static BOOL DKPSStackParentBinding(DKPSStackState *state) {
    if (!state.parentCollection) return state.resized.count == 0;
    DKPSStackState *parent = objc_getAssociatedObject(state.parentCollection,&DKPSStackKey);
    if (!parent || parent.parentOwner != state || !parent.enabled || parent.avatar != parent.name ||
        parent.source != parent.collection.dataSource || parent.delegate != parent.collection.delegate ||
        parent.layout != parent.collection.collectionViewLayout ||
        ![state.collection isDescendantOfView:parent.avatar.contentView]) return NO;
    UIView *previous = nil;
    for (DKPSStackResize *resize in state.resized) {
        if (!resize.view || CGRectGetHeight(resize.view.frame) < CGRectGetHeight(resize.applied) - 1 ||
            (!previous && resize.view != state.collection) ||
            (previous && previous.superview != resize.view)) return NO;
        previous = resize.view;
    }
    return !previous || previous == parent.avatar.contentView;
}
static BOOL DKPSStackSingleBody(UIView *container, UIView *body) {
    if (!container || !body || body.superview != container || !DKPSStackPlainTransform(container) || !DKPSStackPlainTransform(body)) return NO;
    for (UIView *sibling in container.subviews) {
        if (sibling == body || sibling.hidden || sibling.alpha <= .01 || CGRectIsEmpty(sibling.bounds)) continue;
        return NO;
    }
    CGRect frame = body.frame, bounds = container.bounds;
    return fabs(CGRectGetMinX(frame)-CGRectGetMinX(bounds)) <= 1 && fabs(CGRectGetMinY(frame)-CGRectGetMinY(bounds)) <= 1 &&
        fabs(CGRectGetWidth(frame)-CGRectGetWidth(bounds)) <= 1 && fabs(CGRectGetHeight(frame)-CGRectGetHeight(bounds)) <= 1;
}
// The native profile list starts below the cover and shares its header with
// background/toolbar siblings. Only the exact profile header cell may use this
// path. Never grow through a second list or displace a separate row below it.
static BOOL DKPSStackHeaderBody(UIView *container, UIView *body) {
    if (!DKPSStackPlainTransform(container) || !DKPSStackPlainTransform(body)) return NO;
    CGRect frame = body.frame, bounds = container.bounds;
    if (!DKPSStackRectValid(DKPSStackRectFromCGRect(frame)) ||
        fabs(CGRectGetWidth(frame) - CGRectGetWidth(bounds)) > 1 ||
        fabs(CGRectGetMinX(frame) - CGRectGetMinX(bounds)) > 1 ||
        CGRectGetMinY(frame) < CGRectGetMinY(bounds) - 1) return NO;
    for (UIView *sibling in container.subviews) {
        if (sibling == body || sibling.hidden || sibling.alpha <= .01 || CGRectIsEmpty(sibling.bounds)) continue;
        if (CGRectGetMinY(sibling.frame) >= CGRectGetMaxY(frame) - 1) return NO;
    }
    return YES;
}
static BOOL DKPSStackExpandParent(DKPSStackState *state, CGFloat neededHeight, NSUInteger depth) {
    if (depth >= 3 || !isfinite(neededHeight) || neededHeight <= 0) return NO;
    UICollectionView *collection = state.collection;
    NSMutableArray<UIView *> *chain = [NSMutableArray arrayWithObject:collection];
    UIView *node = collection; UICollectionViewCell *parentCell = nil;
    BOOL nativeHeader = depth == 0 && [collection isKindOfClass:NSClassFromString(@"AWEProfileHeaderCollectionView")];
    BOOL needsHeaderCell = NO;
    for (NSUInteger i=0;i<8 && node.superview;i++) {
        UIView *parent = node.superview;
        if ([parent isKindOfClass:UICollectionViewCell.class]) {
            UICollectionViewCell *candidate = (id)parent;
            if (node != candidate.contentView) return NO;
            parentCell = candidate; break;
        }
        if ([parent isKindOfClass:UIScrollView.class] || [parent isKindOfClass:UIControl.class]) return NO;
        if (!DKPSStackSingleBody(parent,node)) {
            if (!nativeHeader || !DKPSStackHeaderBody(parent,node)) return NO;
            needsHeaderCell = YES;
        }
        [chain addObject:parent]; node = parent;
    }
    if (!parentCell || !DKPSStackPlainTransform(parentCell)) return NO;
    if (needsHeaderCell && (![parentCell isKindOfClass:NSClassFromString(@"AWEProfileBaseHeaderCell")] ||
        ![state.header isDescendantOfView:parentCell.contentView])) return NO;
    UICollectionView *outer = nil;
    for (UIView *ancestor = parentCell.superview; ancestor; ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:UICollectionView.class]) { outer = (id)ancestor; break; }
        if ([ancestor isKindOfClass:UIScrollView.class]) return NO;
    }
    if (!outer || outer == collection || ![parentCell isDescendantOfView:outer]) return NO;
    for (DKPSStackState *owner = state; owner; owner = owner.parentOwner) if (owner.collection == outer) return NO;
    DKPSStackState *outerState = objc_getAssociatedObject(outer,&DKPSStackKey);
    if (outerState.enabled && outerState.parentOwner != state) return NO;
    DKPSStackHooks *hooks = DKPSStackInstall(outer.collectionViewLayout); if (!hooks) return NO;
    NSIndexPath *path = [outer indexPathForCell:parentCell]; if (!path) return NO;
    UICollectionViewLayoutAttributes *native;
    outerState.nativeDepth++;
    @try { native = ((id (*)(id,SEL,id))hooks.item)(outer.collectionViewLayout,@selector(layoutAttributesForItemAtIndexPath:),path); }
    @finally { outerState.nativeDepth--; }
    CGRect nativeFrame = native.frame;
    CGFloat width = CGRectGetWidth(outer.bounds)-outer.adjustedContentInset.left-outer.adjustedContentInset.right;
    if (!native || !DKPSStackRectValid(DKPSStackRectFromCGRect(nativeFrame)) || fabs(CGRectGetWidth(nativeFrame)-width)>1 ||
        fabs(CGRectGetMinX(nativeFrame)-outer.adjustedContentInset.left)>1) return NO;

    // Propagate the bottom of the stacked content, not a blanket height
    // increment. Native passes can already have grown some of the wrappers.
    CGFloat required = neededHeight;
    NSMutableArray *resized = [NSMutableArray arrayWithCapacity:chain.count];
    for (UIView *view in chain) {
        DKPSStackResize *resize = DKPSStackResizeFor(state,view);
        CGRect frame = DKPSStackResizeBaseline(resize); resize.baseline = frame;
        CGFloat extra = MAX(0, required - CGRectGetMinY(view.bounds) - CGRectGetHeight(frame));
        if (!isfinite(extra) || extra > 2000) return NO;
        frame.size.height += extra;
        required = CGRectGetMaxY(frame);
        resize.applied = frame; [resized addObject:resize];
    }
    // Claim only this proven parent cell. A pending ancestor remains owned so
    // the next native layout pass can finish it rather than rejecting itself.
    if (!outerState) {
        outerState = [DKPSStackState new]; outerState.collection = outer;
        objc_setAssociatedObject(outer,&DKPSStackKey,outerState,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    outerState.parentOwner = state; state.parentCollection = outer;
    if (!DKPSStackApplyDepth(outer,parentCell,parentCell,required,depth+1)) return NO;

    // The verified outer layout has now reserved and applied the full height.
    // Resize only the verified chain inside that cell. Baselines were captured
    // before UIKit could autoresize contentView during that outer layout pass.
    for (DKPSStackResize *resize in resized.reverseObjectEnumerator)
        if (!CGRectEqualToRect(resize.view.frame,resize.applied)) resize.view.frame = resize.applied;
    state.resized = resized;
    [collection layoutIfNeeded];
    return CGRectGetMaxY(collection.bounds) >= neededHeight-1;
}

BOOL DKProfileStudioStackApply(UICollectionView *collection, UICollectionViewCell *avatar, UICollectionViewCell *name, CGFloat requiredHeight) {
    return DKPSStackApplyDepth(collection,avatar,name,requiredHeight,0);
}
static BOOL DKPSStackApplyDepth(UICollectionView *collection, UICollectionViewCell *avatar, UICollectionViewCell *name, CGFloat requiredHeight, NSUInteger depth) {
    if (!NSThread.isMainThread || !collection || !avatar || !name || !collection.window || !DKLicenseIsAuthorized() || !DY778CurrentAccountID().length) return NO;
    DKPSStackState *state = objc_getAssociatedObject(collection,&DKPSStackKey);
    if (!state) { state = [DKPSStackState new]; state.collection = collection; objc_setAssociatedObject(collection,&DKPSStackKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    if (state.checking || state.nativeDepth) return NO;
    UIView *header = DKPSStackHeader(state);
    if (!header || !DKProfileStudioIsOwnHeader(header)) { DKProfileStudioStackRestore(collection); state.status = @"当前页面不是自己的主页"; return NO; }
    if (state.header != header) { DKProfileStudioStackRestore(collection); state.header = header; }
    if (!DKPSStackOwnPage(state)) { DKProfileStudioStackRestore(collection); state.status = @"个人主页页面归属已变化"; return NO; }
    // Native reuse can move the entire same collection to a different parent
    // while retaining its own cells/source. That invalidates our height chain.
    if ((state.parentCollection || state.resized.count) && !DKPSStackParentBinding(state)) DKPSStackReleaseParent(state);
    DKPSStackHooks *hooks = DKPSStackInstall(collection.collectionViewLayout);
    if (!hooks) { DKProfileStudioStackRestore(collection); state.status = @"原生列表公开布局接口不匹配"; return NO; }
    NSIndexPath *avatarPath = [collection indexPathForCell:avatar], *namePath = [collection indexPathForCell:name];
    if (!avatarPath || !namePath || ![avatar isDescendantOfView:collection] || ![name isDescendantOfView:collection]) {
        DKProfileStudioStackRestore(collection); state.status = @"原生资料绑定变化"; return NO;
    }
    BOOL containmentChanged = state.avatar != avatar || state.name != name || state.layout != collection.collectionViewLayout ||
        state.source != collection.dataSource || state.delegate != collection.delegate ||
        ![state.avatarPath isEqual:avatarPath] || ![state.namePath isEqual:namePath] || ![state.account isEqual:DY778CurrentAccountID()];
    if (state.containmentRejected && !containmentChanged && CGRectGetMaxY(collection.bounds) < state.rejectedHeight - 1) {
        // A late native layout may finally provide the rejected height even
        // when the page keeps the same cells and data source.
        state.status = @"原生页面未保留资料新增高度，保留原布局"; return NO;
    }
    if (containmentChanged || state.containmentRejected) { state.containmentRejected = NO; state.containmentAttempts = 0; }
    if (state.enabled && containmentChanged) DKPSStackReleaseParent(state);
    UICollectionViewLayout *layout = collection.collectionViewLayout;
    UICollectionViewLayoutAttributes *a, *n;
    NSArray *neighbors;
    state.nativeDepth++;
    @try {
        a = ((id (*)(id,SEL,id))hooks.item)(layout,@selector(layoutAttributesForItemAtIndexPath:),avatarPath);
        n = ((id (*)(id,SEL,id))hooks.item)(layout,@selector(layoutAttributesForItemAtIndexPath:),namePath);
        CGFloat x = collection.adjustedContentInset.left;
        CGFloat width = CGRectGetWidth(collection.bounds)-x-collection.adjustedContentInset.right;
        DKPSStackGeometry geometry = DKPSStackMake(DKPSStackRectFromCGRect(a.frame),DKPSStackRectFromCGRect(n.frame),x,width,avatar == name,requiredHeight);
        if (!a || !n || !geometry.valid || CGRectGetMinY(n.frame) < CGRectGetMinY(a.frame)-1) {
            DKProfileStudioStackRestore(collection); state.status = @"原生资料尺寸或顺序不匹配"; return NO;
        }
        // Only the two verified identity cells may occupy the rows we expand.
        neighbors = ((id (*)(id,SEL,CGRect))hooks.elements)(layout,@selector(layoutAttributesForElementsInRect:),CGRectMake(x,geometry.top,width,geometry.nativeBottom-geometry.top));
        for (UICollectionViewLayoutAttributes *attribute in neighbors) {
            if (![attribute isKindOfClass:UICollectionViewLayoutAttributes.class]) continue;
            if (attribute.representedElementCategory != UICollectionElementCategoryCell || [attribute.indexPath isEqual:avatarPath] || [attribute.indexPath isEqual:namePath]) continue;
            if (CGRectIntersectsRect(attribute.frame,CGRectMake(x,geometry.top,width,geometry.nativeBottom-geometry.top))) {
                DKProfileStudioStackRestore(collection); state.status = @"资料行混有其他原生内容，保留布局"; return NO;
            }
        }
        DKPSStackGeometry previous = state.geometry;
        BOOL changed = !state.enabled || state.layout != layout || state.avatar != avatar || state.name != name ||
            ![state.avatarPath isEqual:avatarPath] || ![state.namePath isEqual:namePath] ||
            !CGRectEqualToRect(DKPSStackCGRect(previous.avatar),DKPSStackCGRect(geometry.avatar)) ||
            !CGRectEqualToRect(DKPSStackCGRect(previous.name),DKPSStackCGRect(geometry.name)) || previous.addedHeight != geometry.addedHeight ||
            state.source != collection.dataSource || state.delegate != collection.delegate ||
            ![state.account isEqual:DY778CurrentAccountID()];
        state.layout = layout; state.avatar = avatar; state.name = name; state.avatarPath = avatarPath; state.namePath = namePath;
        state.source = collection.dataSource; state.delegate = collection.delegate; state.account = DY778CurrentAccountID();
        state.geometry = geometry; state.enabled = YES;
        if (changed) { DKPSStackClearAccessories(state); [layout invalidateLayout]; [collection.superview setNeedsLayout]; }
    } @catch (__unused NSException *exception) {
        DKProfileStudioStackRestore(collection); state.status = @"原生资料布局读取失败"; return NO;
    } @finally { state.nativeDepth--; }
    [collection layoutIfNeeded];
    CGRect expectedA = DKPSStackCGRect(state.geometry.avatar), expectedN = DKPSStackCGRect(state.geometry.name);
    if (!DKPSStackIdentity(state) || fabs(CGRectGetMinX(avatar.frame)-CGRectGetMinX(expectedA)) > 1 ||
        fabs(CGRectGetMinX(name.frame)-CGRectGetMinX(expectedN)) > 1 || fabs(CGRectGetMinY(avatar.frame)-CGRectGetMinY(expectedA)) > 1 ||
        fabs(CGRectGetHeight(avatar.frame)-CGRectGetHeight(expectedA)) > 1 || fabs(CGRectGetWidth(avatar.frame)-CGRectGetWidth(expectedA)) > 1 ||
        fabs(CGRectGetMinY(name.frame)-CGRectGetMinY(expectedN)) > 1 || fabs(CGRectGetHeight(name.frame)-CGRectGetHeight(expectedN)) > 1 ||
        fabs(CGRectGetWidth(name.frame)-CGRectGetWidth(expectedN)) > 1) {
        state.status = @"等待原生列表应用资料行高度"; return NO;
    }
    CGSize content = collection.collectionViewLayout.collectionViewContentSize;
    CGFloat neededHeight = MAX(state.geometry.bottom,content.height);
    if (state.resized.count) {
        DKPSStackResize *resize = DKPSStackResizeFor(state,collection);
        if (fabs(CGRectGetHeight(resize.applied) + CGRectGetMinY(collection.bounds) - neededHeight)>1) DKPSStackReleaseParent(state);
    }
    // Both clipping and non-clipping headers must reserve the actual space in
    // the outer list, otherwise its works section overlaps the new rows.
    if (!collection.scrollEnabled && neededHeight > CGRectGetMaxY(collection.bounds)+1 &&
        !DKPSStackExpandParent(state,neededHeight,depth)) {
        if (state.containmentAttempts < 6) {
            state.containmentAttempts++;
            state.status = collection.clipsToBounds ? @"等待原生资料容器扩展高度" : @"等待原生页面保留资料新增高度"; return NO;
        }
        state.containmentAttempts = 0;
        DKProfileStudioStackRestore(collection);
        state.containmentRejected = YES; state.rejectedHeight = neededHeight;
        state.status = @"原生页面未保留资料新增高度，保留原布局"; return NO;
    }
    state.containmentAttempts = 0;
    state.status = @"原生资料已保留上下布局空间"; return YES;
}

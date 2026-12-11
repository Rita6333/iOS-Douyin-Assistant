#import "DKProfileStudioStackLayout.h"
#import "DKProfileStudioStackGeometry.h"
#import "DKLicense.h"
#import "DY778Core.h"
#import <objc/runtime.h>
#include <string.h>

static char DKPSStackKey;
@interface DKPSStackState : NSObject
@property(nonatomic, weak) UICollectionView *collection;
@property(nonatomic, weak) UICollectionViewLayout *layout;
@property(nonatomic, weak) UICollectionViewCell *avatar, *name;
@property(nonatomic, weak) id source, delegate;
@property(nonatomic, copy) NSIndexPath *avatarPath, *namePath;
@property(nonatomic, copy) NSString *account, *status;
@property(nonatomic) DKPSStackGeometry geometry;
@property(nonatomic) CGRect nativeAvatar, nativeName;
@property(nonatomic) BOOL enabled, checking;
@property(nonatomic) NSUInteger nativeDepth;
@end
@implementation DKPSStackState @end

@interface DKPSStackHooks : NSObject
@property(nonatomic) IMP elements, item, contentSize, boundsChange;
@end
@implementation DKPSStackHooks @end
static NSMutableDictionary<NSString *, DKPSStackHooks *> *DKPSStackInstalled;

static DKPSStackRect DKPSStackRectFromCGRect(CGRect r) { return (DKPSStackRect){r.origin.x,r.origin.y,r.size.width,r.size.height}; }
static CGRect DKPSStackCGRect(DKPSStackRect r) { return CGRectMake(r.x,r.y,r.width,r.height); }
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
        return NSThread.isMainThread && c && c.window && c.collectionViewLayout == state.layout &&
            c.dataSource == state.source && c.delegate == state.delegate && [state.account isEqual:DY778CurrentAccountID()] && DKLicenseIsAuthorized() &&
            [state.avatar isDescendantOfView:c] && [state.name isDescendantOfView:c] &&
            [[c indexPathForCell:state.avatar] isEqual:state.avatarPath] && [[c indexPathForCell:state.name] isEqual:state.namePath];
    } @catch (__unused NSException *exception) { return NO; }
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
    [state.layout invalidateLayout]; [collection.superview setNeedsLayout];
}
NSString *DKProfileStudioStackStatus(UICollectionView *collection) {
    return ((DKPSStackState *)objc_getAssociatedObject(collection,&DKPSStackKey)).status ?: @"等待识别原生资料列表";
}
CGRect DKProfileStudioStackNativeFrame(UICollectionView *collection, UICollectionViewCell *cell) {
    DKPSStackState *state = objc_getAssociatedObject(collection,&DKPSStackKey);
    return cell == state.avatar ? state.nativeAvatar : cell == state.name ? state.nativeName : CGRectNull;
}
CGFloat DKProfileStudioStackAddedHeight(UICollectionView *collection) {
    DKPSStackState *state = objc_getAssociatedObject(collection,&DKPSStackKey);
    return DKPSStackIdentity(state) ? state.geometry.addedHeight : 0;
}

BOOL DKProfileStudioStackApply(UICollectionView *collection, UICollectionViewCell *avatar, UICollectionViewCell *name, CGFloat requiredHeight) {
    if (!NSThread.isMainThread || !collection || !avatar || !name || !collection.window || !DKLicenseIsAuthorized() || !DY778CurrentAccountID().length) return NO;
    DKPSStackState *state = objc_getAssociatedObject(collection,&DKPSStackKey);
    if (!state) { state = [DKPSStackState new]; state.collection = collection; objc_setAssociatedObject(collection,&DKPSStackKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    if (state.checking || state.nativeDepth) return NO;
    DKPSStackHooks *hooks = DKPSStackInstall(collection.collectionViewLayout);
    if (!hooks) { DKProfileStudioStackRestore(collection); state.status = @"原生列表公开布局接口不匹配"; return NO; }
    NSIndexPath *avatarPath = [collection indexPathForCell:avatar], *namePath = [collection indexPathForCell:name];
    if (!avatarPath || !namePath || ![avatar isDescendantOfView:collection] || ![name isDescendantOfView:collection]) {
        DKProfileStudioStackRestore(collection); state.status = @"原生资料绑定变化"; return NO;
    }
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
        state.geometry = geometry; state.nativeAvatar = a.frame; state.nativeName = n.frame; state.enabled = YES;
        if (changed) { [layout invalidateLayout]; [collection.superview setNeedsLayout]; }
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
    if (!collection.scrollEnabled && collection.clipsToBounds &&
        MAX(state.geometry.bottom,content.height) > CGRectGetMaxY(collection.bounds)+1) {
        state.status = @"等待原生资料容器扩展高度"; return NO;
    }
    state.status = @"原生资料已保留上下布局空间"; return YES;
}

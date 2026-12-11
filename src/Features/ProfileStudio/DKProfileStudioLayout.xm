#import "DKProfileStudioLayout.h"
#import "DKProfileStudioStackLayout.h"
#import "DKRuntimeLoadGuard.h"
#import "DKLicense.h"
#import "DKRuntimeLog.h"
#import "DKViewAdjust.h"
#import "DY778Core.h"
#import <objc/runtime.h>
#import <objc/message.h>
#include <math.h>
#include <string.h>

// Only bridge interfaces already used by the profile adapters. In particular,
// no guessed header-height setter or avatar/name getter participates here.
static char DKPSLStateKey, DKPSLCollectionKey, DKPSLAvatarKey;
static NSHashTable<UICollectionViewCell *> *DKPSLAvatarCells;
static NSMutableSet<NSString *> *DKPSLHooks;

@interface DKPSLAvatar : NSObject
@property(nonatomic, weak) id controller;
@property(nonatomic, weak) UIView *anchor, *button, *target;
@property(nonatomic, copy) NSString *account;
@end
@implementation DKPSLAvatar @end

@interface DKPSLState : NSObject
@property(nonatomic, weak) UIView *header;
@property(nonatomic, weak) UICollectionView *collection;
@property(nonatomic, weak) id source, delegate;
@property(nonatomic, weak) UICollectionViewFlowLayout *layout;
@property(nonatomic, weak) UICollectionViewCell *avatarCell, *nameCell;
@property(nonatomic, weak) UIView *avatarTarget, *avatarAnchor, *avatarButton, *nameTarget, *separateBadge;
@property(nonatomic, copy) NSIndexPath *avatarPath, *namePath;
@property(nonatomic, copy) NSString *account, *status;
@property(nonatomic, copy) NSString *candidateAvatarClass, *candidateNameClass, *candidateLayoutClass;
@property(nonatomic) BOOL enabled, active, centered, applying, queued, checkQueued, sizing, rejected, stacked, forceStack;
@property(nonatomic) CGFloat width;
@end
@implementation DKPSLState @end

static BOOL DKPSLMethod(Class cls, SEL selector, const char *result, const char *arguments) {
    Method method = class_getInstanceMethod(cls, selector); if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (!signature || strcmp(signature.methodReturnType, result) || signature.numberOfArguments != strlen(arguments) + 2) return NO;
    for (NSUInteger i = 0; arguments[i]; i++) if ([signature getArgumentTypeAtIndex:i + 2][0] != arguments[i]) return NO;
    return YES;
}
static id DKPSLObject(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (!object || !DKPSLMethod(object_getClass(object), selector, "@", "")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, selector); }
    @catch (__unused NSException *exception) { return nil; }
}
static BOOL DKPSLMine(id context) {
    SEL selector = NSSelectorFromString(@"isCurrentUser");
    Method method = context ? class_getInstanceMethod(object_getClass(context), selector) : NULL;
    if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != 2 || !strchr("Bc", signature.methodReturnType[0])) return NO;
    @try { return ((BOOL (*)(id, SEL))objc_msgSend)(context, selector); }
    @catch (__unused NSException *exception) { return NO; }
}
static BOOL DKPSLFiniteRect(CGRect rect) {
    return isfinite(rect.origin.x) && isfinite(rect.origin.y) && isfinite(rect.size.width) && isfinite(rect.size.height) &&
        rect.size.width > 0 && rect.size.height > 0;
}
static UIView *DKPSLAncestor(UIView *view, Class cls) {
    for (UIView *parent = view; parent; parent = parent.superview) if ([parent isKindOfClass:cls]) return parent;
    return nil;
}
static UIView *DKPSLCommon(UIView *left, UIView *right, UIView *boundary) {
    if (!left || ![left isDescendantOfView:boundary]) return nil;
    if (!right) return left;
    if (![right isDescendantOfView:boundary]) return nil;
    for (UIView *parent = left; parent && [parent isDescendantOfView:boundary]; parent = parent.superview)
        if ([right isDescendantOfView:parent]) return parent;
    return nil;
}
static NSArray<UIView *> *DKPSLSubtree(UIView *root) {
    NSMutableArray *views = [NSMutableArray array]; if (root) [views addObject:root];
    for (NSUInteger i = 0; i < views.count && views.count < 500; i++)
        for (UIView *child in [views[i] subviews]) { if (views.count == 500) break; [views addObject:child]; }
    return views;
}
static BOOL DKPSLCaptureAvatar(id owner, UIView *anchor, UIView *button) {
    if (!NSThread.isMainThread || ![anchor isKindOfClass:UIView.class] || !DKPSLMine(DKPSLObject(owner, @"profileContext"))) return NO;
    UICollectionViewCell *cell = (id)DKPSLAncestor(anchor, UICollectionViewCell.class); if (!cell) return NO;
    if (![button isKindOfClass:UIView.class]) button = nil;
    UIView *target = DKPSLCommon(anchor, button, cell.contentView); if (!target) return NO;
    DKPSLAvatar *info = objc_getAssociatedObject(cell, &DKPSLAvatarKey);
    if (!info) { info = [DKPSLAvatar new]; objc_setAssociatedObject(cell, &DKPSLAvatarKey, info, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    // This callback independently proves the avatar binding. New native layouts
    // may not run the old section controller's configCell callback at all.
    info.controller = owner; info.anchor = anchor; info.button = button; info.target = target;
    info.account = DY778CurrentAccountID(); [DKPSLAvatarCells addObject:cell];
    return YES;
}
static void DKPSLRestoreViews(DKPSLState *state) {
    DKAdjustTransform(state.avatarTarget, CGAffineTransformIdentity);
    DKAdjustTransform(state.nameTarget, CGAffineTransformIdentity);
    DKAdjustTransform(state.separateBadge, CGAffineTransformIdentity); state.separateBadge = nil;
    state.centered = NO;
}
static void DKPSLReport(DKPSLState *state) {
    DKRuntimeLogEventThrottled(@"profile_studio", @"layout", @{
        @"collection_class": state.collection ? NSStringFromClass(state.collection.class) : @"",
        @"layout_class": state.layout ? NSStringFromClass(state.layout.class) : @"",
        @"delegate_class": state.delegate ? NSStringFromClass([state.delegate class]) : @"",
        @"avatar_identified": @(state.avatarCell != nil), @"name_identified": @(state.nameCell != nil),
        @"avatar_cell_class":state.candidateAvatarClass ?: @"",
        @"name_cell_class":state.candidateNameClass ?: @"",
        @"candidate_layout_class":state.candidateLayoutClass ?: @"",
        @"flow_active": @(state.active), @"centered": @(state.centered), @"status":state.status ?: @""}, 3);
}
static void DKPSLDeactivate(DKPSLState *state, NSString *status) {
    BOOL changed = state.active; state.active = NO; DKPSLRestoreViews(state); state.status = status;
    if (state.stacked) DKProfileStudioStackRestore(state.collection);
    state.stacked = NO;
    if (changed) [state.layout invalidateLayout];
    DKPSLReport(state);
}
void DKProfileStudioLayoutRestore(UIView *header) {
    if (!NSThread.isMainThread) return;
    DKPSLState *state = objc_getAssociatedObject(header, &DKPSLStateKey); if (!state) return;
    state.enabled = NO; state.rejected = NO; DKPSLDeactivate(state, @"资料上下布局已关闭");
    if (objc_getAssociatedObject(state.collection, &DKPSLCollectionKey) == state)
        objc_setAssociatedObject(state.collection, &DKPSLCollectionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
NSString *DKProfileStudioLayoutStatus(UIView *header) {
    DKPSLState *state = objc_getAssociatedObject(header, &DKPSLStateKey);
    return state.status ?: @"等待识别原生头像与昵称分区";
}

static BOOL DKPSLAdjacent(UICollectionView *collection, NSIndexPath *avatar, NSIndexPath *name) {
    if (!avatar || !name) return NO;
    if (avatar.section == name.section) return avatar.item + 1 == name.item;
    return name.section == avatar.section + 1 && name.item == 0 &&
        avatar.item + 1 == [collection numberOfItemsInSection:avatar.section];
}
static BOOL DKPSLIdentity(DKPSLState *state) {
    UICollectionView *collection = state.collection;
    return state.enabled && state.active && !state.stacked && collection && state.header.window &&
        [state.account isEqual:DY778CurrentAccountID()] && DKLicenseIsAuthorized() &&
        collection.collectionViewLayout == state.layout && collection.dataSource == state.source && collection.delegate == state.delegate &&
        [state.avatarCell isDescendantOfView:collection] && [state.nameCell isDescendantOfView:collection] &&
        [[collection indexPathForCell:state.avatarCell] isEqual:state.avatarPath] &&
        [[collection indexPathForCell:state.nameCell] isEqual:state.namePath];
}
static CGFloat DKPSLWidth(UICollectionView *collection, UICollectionViewFlowLayout *flow, id delegate, NSInteger section) {
    UIEdgeInsets inset = flow.sectionInset;
    SEL selector = @selector(collectionView:layout:insetForSectionAtIndex:);
    if (DKPSLMethod(object_getClass(delegate), selector, @encode(UIEdgeInsets), "@@q")) {
        // A typed IMP call uses the platform's struct-return ABI. Casting
        // objc_msgSend is insufficient for a 32-byte UIEdgeInsets on x86_64.
        IMP implementation = method_getImplementation(class_getInstanceMethod(object_getClass(delegate), selector));
        inset = ((UIEdgeInsets (*)(id, SEL, id, id, NSInteger))implementation)(delegate, selector, collection, flow, section);
    }
    CGFloat width = CGRectGetWidth(collection.bounds) - collection.adjustedContentInset.left - collection.adjustedContentInset.right - inset.left - inset.right;
    CGFloat scale = MAX(1, collection.traitCollection.displayScale);
    return isfinite(width) && width >= 120 ? floor(width * scale) / scale : 0;
}

static BOOL DKPSLHookSize(id delegate) {
    Class cls = object_getClass(delegate); SEL selector = @selector(collectionView:layout:sizeForItemAtIndexPath:);
    if (!DKPSLMethod(cls, selector, @encode(CGSize), "@@@")) return NO;
    NSString *key = [NSStringFromClass(cls) stringByAppendingString:NSStringFromSelector(selector)];
    if ([DKPSLHooks containsObject:key]) return YES;
    Method method = class_getInstanceMethod(cls, selector); IMP original = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^CGSize(id owner, UICollectionView *collection, UICollectionViewLayout *layout, NSIndexPath *path) {
        CGSize size = ((CGSize (*)(id, SEL, id, id, id))original)(owner, selector, collection, layout, path);
        DKPSLState *state = objc_getAssociatedObject(collection, &DKPSLCollectionKey);
        if (!state || state.sizing || owner != state.delegate || layout != state.layout ||
            (! [path isEqual:state.avatarPath] && ![path isEqual:state.namePath]) ||
            !isfinite(size.width) || !isfinite(size.height) || size.width <= 0 || size.height <= 0) return size;
        state.sizing = YES;
        @try {
            if (!DKPSLIdentity(state)) return size;
            CGFloat width = DKPSLWidth(collection, state.layout, owner, path.section);
            return width > 0 ? CGSizeMake(width, size.height) : size;
        } @catch (__unused NSException *exception) { return size; }
        @finally { state.sizing = NO; }
    });
    class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method)); [DKPSLHooks addObject:key]; return YES;
}

// The moved original container retains all recognizers/controls. Check the
// visible anchor (+ story badge), not an otherwise empty full-width contentView.
static BOOL DKPSLCenter(UIView *target, UIView *anchor, UIView *badge, UICollectionViewCell *cell) {
    if (!target.superview || !anchor || ![target isDescendantOfView:cell] || ![anchor isDescendantOfView:target]) return NO;
    DKAdjustTransform(target, CGAffineTransformIdentity);
    for (UIView *view = target; view && view != cell; view = view.superview) {
        CGAffineTransform t = view.transform;
        if (fabs(t.a - 1) > .001 || fabs(t.d - 1) > .001 || fabs(t.b) > .001 || fabs(t.c) > .001) return NO;
    }
    CGRect rect = [anchor convertRect:anchor.bounds toView:cell]; if (!DKPSLFiniteRect(rect)) return NO;
    CGFloat shift = CGRectGetMidX(cell.bounds) - CGRectGetMidX(rect);
    CGRect visible = rect;
    if (badge && !badge.hidden && badge.alpha > .01) {
        if (![badge isDescendantOfView:target]) return NO;
        visible = CGRectUnion(visible, [badge convertRect:badge.bounds toView:cell]);
    }
    visible = CGRectOffset(visible, shift, 0);
    if (!CGRectContainsRect(CGRectInset(cell.bounds, -1, -1), visible)) return NO;
    for (UIView *parent = target.superview; parent && parent != cell; parent = parent.superview) {
        if (parent.clipsToBounds && !CGRectContainsRect(CGRectInset([parent convertRect:parent.bounds toView:cell], -1, -1), visible)) return NO;
    }
    DKAdjustTransform(target, CGAffineTransformMakeTranslation(shift, 0)); return YES;
}
static void DKPSLQueue(DKPSLState *state);
static void DKPSLCheck(DKPSLState *state) {
    if (state.applying || !state.active || state.stacked) return; state.applying = YES;
    @try {
        if (!DKPSLIdentity(state)) { state.rejected = YES; DKPSLDeactivate(state, @"原生资料绑定已变化，保留原布局"); return; }
        [state.collection layoutIfNeeded];
        UICollectionViewLayoutAttributes *avatar = [state.layout layoutAttributesForItemAtIndexPath:state.avatarPath];
        UICollectionViewLayoutAttributes *name = [state.layout layoutAttributesForItemAtIndexPath:state.namePath];
        CGFloat avatarWidth = DKPSLWidth(state.collection, state.layout, state.delegate, state.avatarPath.section);
        CGFloat nameWidth = DKPSLWidth(state.collection, state.layout, state.delegate, state.namePath.section);
        if (!avatar || !name || !DKPSLFiniteRect(avatar.frame) || !DKPSLFiniteRect(name.frame) ||
            fabs(avatar.size.width - avatarWidth) > 1 || fabs(name.size.width - nameWidth) > 1 ||
            CGRectGetMinY(name.frame) < CGRectGetMaxY(avatar.frame) - 1) {
            DKPSLDeactivate(state, @"正在为当前资料布局保留上下空间"); state.forceStack = YES;
            dispatch_async(dispatch_get_main_queue(), ^{ DKPSLQueue(state); }); return;
        }
        // An embedded, non-scrolling list must actually receive the extra native
        // height. A larger contentSize alone does not make clipped rows usable.
        if (!state.collection.scrollEnabled && state.collection.clipsToBounds &&
            CGRectGetMaxY(name.frame) > CGRectGetMaxY(state.collection.bounds) + 1) {
            DKPSLDeactivate(state, @"正在核对资料区实际高度"); state.forceStack = YES;
            dispatch_async(dispatch_get_main_queue(), ^{ DKPSLQueue(state); }); return;
        }
        BOOL avatarCentered = DKPSLCenter(state.avatarTarget, state.avatarAnchor, state.avatarButton, state.avatarCell);
        BOOL nameCentered = DKPSLCenter(state.nameTarget, state.nameTarget, nil, state.nameCell);
        state.centered = avatarCentered && nameCentered;
        if (!state.centered) { state.rejected = YES; DKPSLDeactivate(state, @"原生控件边界不允许居中，保留原布局"); return; }
        state.status = @"原生头像与昵称已上下居中"; DKPSLReport(state);
    } @catch (__unused NSException *exception) { state.rejected = YES; DKPSLDeactivate(state, @"原生布局核对失败，保留原布局"); }
    @finally { state.applying = NO; }
}
static void DKPSLQueueCheck(DKPSLState *state) {
    if (!state.active || state.stacked || state.checkQueued) return; state.checkQueued = YES;
    __weak DKPSLState *weakState = state;
    dispatch_async(dispatch_get_main_queue(), ^{ DKPSLState *live = weakState; live.checkQueued = NO; DKPSLCheck(live); });
}
static void DKPSLQueue(DKPSLState *state) {
    if (!state || state.queued || state.applying || !state.enabled) return; state.queued = YES;
    __weak DKPSLState *weakState = state;
    dispatch_async(dispatch_get_main_queue(), ^{
        DKPSLState *live = weakState; live.queued = NO;
        if (live.enabled && live.header.window) DKProfileStudioLayoutApply(live.header, YES);
    });
}
static void DKPSLNotify(UIView *view) {
    UIView *header = DKPSLAncestor(view, NSClassFromString(@"AWEProfileHeaderMyProfileView"));
    DKPSLState *state = objc_getAssociatedObject(header, &DKPSLStateKey); DKPSLQueue(state);
}
static void DKPSLHookView(Class cls) {
    if (!cls || cls == UIView.class || cls == UICollectionViewCell.class || ![cls isSubclassOfClass:UIView.class]) return;
    for (NSString *name in @[@"layoutSubviews", @"didMoveToWindow"]) {
        SEL selector = NSSelectorFromString(name); NSString *key = [NSStringFromClass(cls) stringByAppendingString:name];
        if ([DKPSLHooks containsObject:key] || !DKPSLMethod(cls, selector, "v", "")) continue;
        Method method = class_getInstanceMethod(cls, selector); IMP original = method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^(UIView *view) {
            ((void (*)(id, SEL))original)(view, selector); DKPSLNotify(view);
        });
        class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method)); [DKPSLHooks addObject:key];
    }
    if (![cls isSubclassOfClass:UICollectionViewCell.class]) return;
    SEL selector = @selector(prepareForReuse); NSString *key = [NSStringFromClass(cls) stringByAppendingString:@".reuse"];
    if ([DKPSLHooks containsObject:key] || !DKPSLMethod(cls, selector, "v", "")) return;
    Method method = class_getInstanceMethod(cls, selector); IMP original = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^(UICollectionViewCell *cell) {
        UIView *header = DKPSLAncestor(cell, NSClassFromString(@"AWEProfileHeaderMyProfileView"));
        DKPSLState *state = objc_getAssociatedObject(header, &DKPSLStateKey);
        if (state.avatarCell == cell || state.nameCell == cell) DKPSLDeactivate(state, @"原生资料正在复用，保留原布局");
        objc_setAssociatedObject(cell, &DKPSLAvatarKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DKPSLAvatarCells removeObject:cell];
        ((void (*)(id, SEL))original)(cell, selector);
    });
    class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method)); [DKPSLHooks addObject:key];
}
static void DKPSLInstall(void) {
    if (!DKPSLHooks) DKPSLHooks = [NSMutableSet set];
    if (!DKPSLAvatarCells) DKPSLAvatarCells = [NSHashTable weakObjectsHashTable];
    Class cls = NSClassFromString(@"AWEProfileAvatarSectionControllerV2"); SEL selector = NSSelectorFromString(@"configCell:index:model:");
    NSString *key = @"avatar.configCell";
    if (cls && ![DKPSLHooks containsObject:key] && DKPSLMethod(cls, selector, "v", "@q@")) {
        Method method = class_getInstanceMethod(cls, selector); IMP original = method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^(id owner, id cell, NSInteger index, id model) {
            ((void (*)(id, SEL, id, NSInteger, id))original)(owner, selector, cell, index, model);
            if (!NSThread.isMainThread || ![cell isKindOfClass:UICollectionViewCell.class]) return;
            DKPSLAvatar *info = objc_getAssociatedObject(cell, &DKPSLAvatarKey);
            if (!DKPSLMine(DKPSLObject(owner, @"profileContext"))) {
                objc_setAssociatedObject(cell, &DKPSLAvatarKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); DKPSLNotify(cell); return;
            }
            if (!info) { info = [DKPSLAvatar new]; objc_setAssociatedObject(cell, &DKPSLAvatarKey, info, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
            info.controller = owner; info.account = DY778CurrentAccountID();
            [DKPSLAvatarCells addObject:cell]; DKPSLHookView(object_getClass(cell)); DKPSLNotify(cell);
        });
        class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method)); [DKPSLHooks addObject:key];
    }
    cls = NSClassFromString(@"AWEProfileAvatarStoryPublishController"); selector = NSSelectorFromString(@"updateUIWithContainerView:anchorView:"); key = @"avatar.anchor";
    if (cls && ![DKPSLHooks containsObject:key] && DKPSLMethod(cls, selector, "v", "@@")) {
        Method method = class_getInstanceMethod(cls, selector); IMP original = method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^(id owner, UIView *container, UIView *anchor) {
            ((void (*)(id, SEL, id, id))original)(owner, selector, container, anchor);
            UIView *button = DKPSLObject(owner, @"story25PublishButton");
            if (!DKPSLCaptureAvatar(owner, anchor, button)) return;
            UICollectionViewCell *cell = (id)DKPSLAncestor(anchor, UICollectionViewCell.class);
            DKPSLHookView(object_getClass(cell)); DKPSLNotify(cell);
        });
        class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method)); [DKPSLHooks addObject:key];
    }
    DKPSLHookView(NSClassFromString(@"AWEProfileHeaderNameAreaSectionCell_New"));
    DKPSLHookView(NSClassFromString(@"AWEProfileHeaderNameLabelContainerView"));
}

static UIView *DKPSLIndependentBranch(UIView *view, UIView *other, UIView *boundary) {
    if (!view || !other || ![view isDescendantOfView:boundary] || [other isDescendantOfView:view]) return nil;
    for (UIView *parent = view.superview; parent && parent != boundary && [parent isDescendantOfView:boundary]; parent = parent.superview) {
        if ([other isDescendantOfView:parent]) break;
        view = parent;
    }
    return view;
}
static CGRect DKPSLInkRect(UIView *target, UIView *cell) {
    if (!target || target.hidden || target.alpha <= .01) return CGRectNull;
    CGRect rect = CGRectNull;
    for (UIView *view in DKPSLSubtree(target)) {
        if (view.hidden || view.alpha <= .01) continue;
        BOOL content = [view isKindOfClass:UILabel.class] || [view isKindOfClass:UIImageView.class] ||
            ([view isKindOfClass:UIControl.class] && view.subviews.count == 0);
        if (!content) continue;
        BOOL visible = YES;
        for (UIView *node = view; node && node != target; node = node.superview)
            if (node.hidden || node.alpha <= .01) { visible = NO; break; }
        if (!visible) continue;
        CGRect local = view.bounds;
        if ([view isKindOfClass:UILabel.class]) {
            UILabel *label = (UILabel *)view;
            if (!label.text.length && !label.attributedText.length) continue;
            local = [label textRectForBounds:label.bounds limitedToNumberOfLines:label.numberOfLines];
        }
        CGRect item = [view convertRect:local toView:cell];
        if (DKPSLFiniteRect(item)) rect = CGRectIsNull(rect) ? item : CGRectUnion(rect, item);
    }
    if (CGRectIsNull(rect)) rect = [target convertRect:target.bounds toView:cell];
    return rect;
}
static BOOL DKPSLPlace(UIView *target, UIView *anchor, UIView *badge, UICollectionViewCell *cell, CGFloat top, BOOL textAnchor) {
    if (!target || !anchor || ![target isDescendantOfView:cell] || ![anchor isDescendantOfView:target]) return NO;
    DKAdjustTransform(target, CGAffineTransformIdentity);
    for (UIView *view = target; view && view != cell; view = view.superview) {
        CGAffineTransform t = view.transform;
        if (fabs(t.a-1) > .001 || fabs(t.d-1) > .001 || fabs(t.b) > .001 || fabs(t.c) > .001) return NO;
    }
    CGRect rect = textAnchor ? DKPSLInkRect(anchor,cell) : [anchor convertRect:anchor.bounds toView:cell];
    CGRect ink = DKPSLInkRect(target,cell);
    if (!DKPSLFiniteRect(rect) || !DKPSLFiniteRect(ink)) return NO;
    if (target.clipsToBounds && !CGRectContainsRect(CGRectInset([target convertRect:target.bounds toView:cell],-1,-1),ink)) return NO;
    CGFloat x = CGRectGetMidX(cell.bounds) - CGRectGetMidX(rect), y = top - CGRectGetMinY(ink);
    CGRect moved = CGRectOffset(ink,x,y);
    if (!CGRectContainsRect(CGRectInset(cell.bounds,-1,-1), moved)) return NO;
    for (UIView *parent = target.superview; parent && parent != cell; parent = parent.superview)
        if (parent.clipsToBounds && !CGRectContainsRect(CGRectInset([parent convertRect:parent.bounds toView:cell],-1,-1), moved)) return NO;
    if (badge && !badge.hidden && badge.alpha > .01 && ![badge isDescendantOfView:target]) return NO;
    DKAdjustTransform(target,CGAffineTransformMakeTranslation(x,y));
    CGRect actual = textAnchor ? DKPSLInkRect(anchor,cell) : [anchor convertRect:anchor.bounds toView:cell];
    CGRect actualInk = DKPSLInkRect(target,cell);
    return DKPSLFiniteRect(actual) && DKPSLFiniteRect(actualInk) && fabs(CGRectGetMidX(actual) - CGRectGetMidX(cell.bounds)) <= 1 &&
        fabs(CGRectGetMinY(actualInk)-top) <= 1 && CGRectContainsRect(CGRectInset(cell.bounds,-1,-1),actualInk);
}
static BOOL DKPSLApplyStack(DKPSLState *state, UICollectionView *collection, UICollectionViewCell *avatar,
                           UICollectionViewCell *name, DKPSLAvatar *info, UIView *nameLabel) {
    DKPSLRestoreViews(state);
    if (state.collection && state.collection != collection) DKProfileStudioStackRestore(state.collection);
    // Disable the old size delegate bridge before measuring native attributes.
    state.active = NO;
    UIView *avatarTarget = info.target, *nameGroup = name.contentView;
    if (avatar == name) {
        avatarTarget = DKPSLIndependentBranch(info.anchor,nameLabel,avatar.contentView);
        nameGroup = DKPSLIndependentBranch(nameLabel,info.anchor,name.contentView);
        if (!avatarTarget || !nameGroup || avatarTarget == nameGroup || [nameGroup isDescendantOfView:avatarTarget] ||
            [avatarTarget isDescendantOfView:nameGroup]) {
            DKPSLDeactivate(state,@"头像与昵称的原生交互区域尚未分离"); return NO;
        }
    }
    CGRect avatarInk = DKPSLInkRect(avatarTarget,avatar), nameInk = DKPSLInkRect(nameGroup,name);
    if (info.button && !info.button.hidden && info.button.alpha > .01 && [info.button isDescendantOfView:avatar] &&
        ![info.button isDescendantOfView:avatarTarget]) avatarInk = CGRectUnion(avatarInk,[info.button convertRect:info.button.bounds toView:avatar]);
    if (!DKPSLFiniteRect(avatarInk) || !DKPSLFiniteRect(nameInk)) { DKPSLDeactivate(state,@"资料内容尺寸尚未就绪"); return NO; }
    CGFloat required = avatar == name ? CGRectGetHeight(avatarInk) + CGRectGetHeight(nameInk) + 36 : 0;
    state.collection = collection; state.layout = (id)collection.collectionViewLayout;
    state.delegate = collection.delegate; state.source = collection.dataSource;
    state.avatarCell = avatar; state.nameCell = name; state.avatarTarget = avatarTarget;
    state.nameTarget = nameGroup; state.avatarAnchor = info.anchor; state.avatarButton = info.button;
    state.avatarPath = [collection indexPathForCell:avatar]; state.namePath = [collection indexPathForCell:name];
    state.account = DY778CurrentAccountID(); state.stacked = YES;
    BOOL reserved = DKProfileStudioStackApply(collection,avatar,name,required);
    state.active = YES; state.centered = NO;
    if (!reserved) { state.status = DKProfileStudioStackStatus(collection); DKPSLReport(state); return NO; }
    CGFloat avatarTop = avatar == name ? 12 : MAX(0,(CGRectGetHeight(avatar.bounds)-CGRectGetHeight(avatarInk))*.5);
    CGFloat nameTop = avatar == name ? avatarTop + CGRectGetHeight(avatarInk) + 12 : MAX(0,(CGRectGetHeight(name.bounds)-CGRectGetHeight(nameInk))*.5);
    UIView *badge = info.button;
    BOOL separateBadge = badge && ![badge isDescendantOfView:avatarTarget];
    if (separateBadge && (![badge isDescendantOfView:avatar] || [badge isDescendantOfView:nameGroup])) {
        DKPSLDeactivate(state,@"头像角标与昵称的交互区域重叠"); return NO;
    }
    CGRect before = [info.anchor convertRect:info.anchor.bounds toView:avatar];
    BOOL avatarPlaced = DKPSLPlace(avatarTarget,info.anchor,separateBadge ? nil : badge,avatar,avatarTop,NO);
    if (separateBadge && avatarPlaced) {
        CGRect after = [info.anchor convertRect:info.anchor.bounds toView:avatar];
        DKAdjustTransform(badge,CGAffineTransformMakeTranslation(after.origin.x-before.origin.x,after.origin.y-before.origin.y));
        state.separateBadge = badge;
        CGRect actualBadge = [badge convertRect:badge.bounds toView:avatar];
        avatarPlaced = DKPSLFiniteRect(actualBadge) && CGRectContainsRect(CGRectInset(avatar.bounds,-1,-1),actualBadge);
    }
    BOOL namePlaced = DKPSLPlace(nameGroup,nameLabel,nil,name,nameTop,YES);
    CGRect a = DKPSLInkRect(avatarTarget,collection), n = DKPSLInkRect(nameGroup,collection);
    if (separateBadge && !badge.hidden && badge.alpha > .01) a = CGRectUnion(a,[badge convertRect:badge.bounds toView:collection]);
    state.centered = avatarPlaced && namePlaced && DKPSLFiniteRect(a) && DKPSLFiniteRect(n) && CGRectGetMinY(n) >= CGRectGetMaxY(a) + 3;
    if (!state.centered) { DKPSLDeactivate(state,@"原生资料的可见区域未通过居中核对"); return NO; }
    state.status = @"原生头像与昵称已上下居中"; DKPSLReport(state); return YES;
}

BOOL DKProfileStudioLayoutApply(UIView *header, BOOL enabled) {
    if (!NSThread.isMainThread || !header) return NO;
    if (!enabled) { DKProfileStudioLayoutRestore(header); return NO; }
    DKPSLInstall();
    DKPSLState *state = objc_getAssociatedObject(header, &DKPSLStateKey);
    if (!state) { state = [DKPSLState new]; state.header = header; objc_setAssociatedObject(header, &DKPSLStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    state.enabled = YES; state.forceStack = YES;
    if (state.applying) return state.centered;
    if (!header.window || !DKLicenseIsAuthorized() || !DY778CurrentAccountID().length) { DKPSLDeactivate(state, @"等待自己的主页显示"); return NO; }
    state.applying = YES;
    @try {
        state.candidateAvatarClass = state.candidateNameClass = state.candidateLayoutClass = @"";
        UICollectionViewCell *avatar = nil, *name = nil; UIView *nameTarget = nil;
        for (UICollectionViewCell *cell in DKPSLAvatarCells.allObjects) {
            DKPSLAvatar *info = objc_getAssociatedObject(cell, &DKPSLAvatarKey);
            if (![cell isDescendantOfView:header] || ![info.account isEqual:DY778CurrentAccountID()] || !info.controller ||
                !DKPSLMine(DKPSLObject(info.controller, @"profileContext")) || !info.target || !info.anchor) continue;
            if (avatar) { DKPSLDeactivate(state, @"头像分区不唯一，保留原布局"); return NO; } avatar = cell;
        }
        Class rowClass = NSClassFromString(@"AWEProfileHeaderNameLabelContainerView");
        // The known native name container carries its own account context. Its
        // enclosing cell can change independently of the container's interface.
        for (UIView *view in DKPSLSubtree(header)) if (rowClass && [view isKindOfClass:rowClass] && DKPSLMine(DKPSLObject(view, @"context"))) {
            UICollectionViewCell *cell = (id)DKPSLAncestor(view, UICollectionViewCell.class);
            if (!cell || ![cell isDescendantOfView:header]) continue;
            if (nameTarget) { DKPSLDeactivate(state, @"昵称行不唯一，保留原布局"); return NO; } nameTarget = view;
            name = cell; DKPSLHookView(object_getClass(cell));
        }
        state.candidateAvatarClass = avatar ? NSStringFromClass(avatar.class) : @"";
        state.candidateNameClass = name ? NSStringFromClass(name.class) : @"";
        if (!avatar || !name || !nameTarget) { DKPSLDeactivate(state, @"尚未识别原生头像与昵称，保留原布局"); return NO; }
        UICollectionView *collection = (id)DKPSLAncestor(avatar.superview, UICollectionView.class);
        state.candidateLayoutClass = collection.collectionViewLayout ? NSStringFromClass(collection.collectionViewLayout.class) : @"";
        if (!collection || collection != DKPSLAncestor(name.superview, UICollectionView.class) || ![collection isDescendantOfView:header]) {
            DKPSLDeactivate(state, @"头像与昵称未处于同一原生列表，保留原布局"); return NO;
        }
        DKPSLAvatar *info = objc_getAssociatedObject(avatar, &DKPSLAvatarKey);
        UICollectionViewFlowLayout *flow = (id)collection.collectionViewLayout;
        // New profile pages arrange identity cells with a custom layout. Use
        // its public attributes to reserve real rows before moving native views.
        if (avatar == name || state.stacked || state.forceStack || ![flow isKindOfClass:UICollectionViewFlowLayout.class] ||
            flow.scrollDirection != UICollectionViewScrollDirectionVertical || !CGSizeEqualToSize(flow.estimatedItemSize,CGSizeZero) ||
            !DKPSLAdjacent(collection,[collection indexPathForCell:avatar],[collection indexPathForCell:name]) || !DKPSLHookSize(collection.delegate))
            return DKPSLApplyStack(state,collection,avatar,name,info,nameTarget);
        if (![flow isKindOfClass:UICollectionViewFlowLayout.class] || flow.scrollDirection != UICollectionViewScrollDirectionVertical || !CGSizeEqualToSize(flow.estimatedItemSize, CGSizeZero)) {
            DKPSLDeactivate(state, @"当前原生列表不支持标准上下分区，保留原布局"); return NO;
        }
        NSIndexPath *avatarPath = [collection indexPathForCell:avatar], *namePath = [collection indexPathForCell:name];
        if (!DKPSLAdjacent(collection, avatarPath, namePath) || !DKPSLHookSize(collection.delegate)) {
            DKPSLDeactivate(state, @"原生分区顺序或尺寸接口不匹配，保留原布局"); return NO;
        }
        CGFloat width = CGRectGetWidth(collection.bounds);
        BOOL bindingChanged = state.collection != collection || state.layout != flow || state.delegate != collection.delegate ||
            state.source != collection.dataSource || state.avatarCell != avatar || state.nameCell != name || state.avatarTarget != info.target ||
            state.nameTarget != nameTarget || state.avatarAnchor != info.anchor || state.avatarButton != info.button ||
            ![state.account isEqual:DY778CurrentAccountID()] || ![state.avatarPath isEqual:avatarPath] ||
            ![state.namePath isEqual:namePath] || fabs(state.width - width) > .5;
        if (state.rejected && !bindingChanged) return NO;
        BOOL changed = !state.active || bindingChanged;
        if (bindingChanged) state.rejected = NO;
        if (changed) {
            DKPSLRestoreViews(state);
            if (state.collection != collection && objc_getAssociatedObject(state.collection, &DKPSLCollectionKey) == state) {
                objc_setAssociatedObject(state.collection, &DKPSLCollectionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); [state.layout invalidateLayout];
            }
        }
        state.collection = collection; state.layout = flow; state.delegate = collection.delegate; state.source = collection.dataSource;
        state.avatarCell = avatar; state.nameCell = name; state.avatarTarget = info.target; state.avatarAnchor = info.anchor; state.avatarButton = info.button;
        state.nameTarget = nameTarget; state.avatarPath = avatarPath; state.namePath = namePath; state.account = DY778CurrentAccountID(); state.width = width;
        state.active = YES; objc_setAssociatedObject(collection, &DKPSLCollectionKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (changed) { state.status = @"正在核对原生上下分区"; [flow invalidateLayout]; }
    } @catch (__unused NSException *exception) { DKPSLDeactivate(state, @"原生资料布局核对失败，保留原布局"); }
    @finally { state.applying = NO; }
    DKPSLQueueCheck(state); return state.centered;
}

__attribute__((constructor)) static void DKProfileStudioLayoutStart(void) {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    dispatch_async(dispatch_get_main_queue(), ^{ DKPSLInstall(); });
}

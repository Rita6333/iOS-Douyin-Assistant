#import "DKProfileStudioLayout.h"
#import "DKProfileStudioStackLayout.h"
#import "DKProfileStudioHeaderHeight.h"
#import "DKProfileStudio.h"
#import "DKProfileStudioScope.h"
#import "DKProfileStudioRowGeometry.h"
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

@interface DKPSLTextAlignment : NSObject
@property(nonatomic, weak) UILabel *label;
@property(nonatomic) NSTextAlignment alignment;
@property(nonatomic, strong) NSAttributedString *attributed, *applied;
@end
@implementation DKPSLTextAlignment @end

@interface DKPSLEditButton : UIButton
@property(nonatomic, weak) UIControl *source;
@property(nonatomic, weak) UIView *header;
@property(nonatomic, weak) UICollectionView *collection;
@property(nonatomic, weak) UICollectionViewCell *cell;
@property(nonatomic, weak) id nativeSource, nativeDelegate;
@property(nonatomic, copy) NSIndexPath *path;
@property(nonatomic, copy) NSString *account;
@end
@implementation DKPSLEditButton
- (void)forwardEdit {
    if (!self.enabled || !self.source.enabled || self.source.hidden || !self.source.window ||
        ![self.account isEqual:DY778CurrentAccountID()] || !DKProfileStudioIsOwnHeader(self.header) ||
        !DKLicenseIsAuthorized() || ![self.source isDescendantOfView:self.cell] ||
        ![self.cell isDescendantOfView:self.header] || ![self.cell isDescendantOfView:self.collection] ||
        self.collection.dataSource != self.nativeSource || self.collection.delegate != self.nativeDelegate ||
        ![[self.collection indexPathForCell:self.cell] isEqual:self.path]) return;
    [self.source sendActionsForControlEvents:UIControlEventTouchUpInside];
}
@end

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
@property(nonatomic) BOOL enabled, active, centered, applying, checkQueued, sizing, rejected, stacked, forceStack;
@property(nonatomic) CGFloat width;
@property(nonatomic, strong) NSArray<UIView *> *detailRows;
@property(nonatomic, strong) NSArray<DKPSLTextAlignment *> *textAlignments;
@property(nonatomic, strong) DKPSLEditButton *editButton;
@property(nonatomic, weak) UIView *editOriginal;
@property(nonatomic, weak) UICollectionViewCell *statCell;
@property(nonatomic, strong) NSArray<UIView *> *statGroups;
@property(nonatomic, weak) UICollectionViewCell *accessoryCell, *styledAccessoryCell;
@property(nonatomic, copy) NSIndexPath *accessoryPath, *styledAccessoryPath;
@property(nonatomic) CGRect accessoryRect, styledAccessoryRect;
@property(nonatomic) BOOL accessoryRefreshQueued;
@property(nonatomic) NSUInteger headerHeightAttempts;
@end
@implementation DKPSLState @end

static CGRect DKPSLInkRect(UIView *target, UIView *cell);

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
        for (UIView *child in [views[i] subviews]) { if (views.count == 500) break; if (DKProfileStudioSamePage(root, child)) [views addObject:child]; }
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
static void DKPSLRestorePlacement(DKPSLState *state) {
    for (UIView *group in state.statGroups) DKAdjustTransform(group, CGAffineTransformIdentity);
    state.statGroups = nil;
    for (DKPSLTextAlignment *saved in state.textAlignments) {
        if (saved.label.textAlignment == NSTextAlignmentCenter) saved.label.textAlignment = saved.alignment;
        if (saved.applied && [saved.label.attributedText isEqual:saved.applied]) saved.label.attributedText = saved.attributed;
    }
    state.textAlignments = nil;
    for (UIView *row in state.detailRows) DKAdjustTransform(row, CGAffineTransformIdentity);
    state.detailRows = nil;
    DKAdjustTransform(state.avatarTarget, CGAffineTransformIdentity);
    DKAdjustTransform(state.nameTarget, CGAffineTransformIdentity);
    DKAdjustTransform(state.separateBadge, CGAffineTransformIdentity); state.separateBadge = nil;
    state.centered = NO;
}
static void DKPSLRemoveEdit(DKPSLState *state) {
    [state.editButton removeFromSuperview]; state.editButton.source = nil;
    if (state.editOriginal) DKAdjustAlpha(state.editOriginal, 1);
    state.editOriginal = nil;
}
static BOOL DKPSLEditText(NSString *text) {
    return [text isKindOfClass:NSString.class] &&
        ([text isEqualToString:@"编辑主页"] || [text isEqualToString:@"编辑"]);
}
static UIControl *DKPSLNativeEditControl(UICollectionViewCell *cell) {
    UIControl *match = nil;
    for (UIView *view in DKPSLSubtree(cell)) {
        if (![view isKindOfClass:UIControl.class] || view.hidden || view.alpha <= .01) continue;
        NSString *title = [view isKindOfClass:UIButton.class] ? ((UIButton *)view).currentTitle : nil;
        if (!DKPSLEditText(title) && !DKPSLEditText(view.accessibilityLabel)) continue;
        UIControl *control = (id)view; BOOL hasAction = NO;
        for (id target in control.allTargets)
            if ([control actionsForTarget:target forControlEvent:UIControlEventTouchUpInside].count) { hasAction = YES; break; }
        if (!hasAction) continue;
        if (match) return nil;
        match = (id)view;
    }
    return match;
}
static UILabel *DKPSLNameLabel(UIView *nameGroup) {
    UILabel *candidate = nil;
    for (UIView *view in DKPSLSubtree(nameGroup)) {
        if (![view isKindOfClass:UILabel.class] || view.hidden || view.alpha <= .01) continue;
        UILabel *label = (id)view;
        if (!label.text.length || label.numberOfLines != 1 || !DKPSLFiniteRect(label.bounds)) continue;
        if (candidate && (candidate.font.pointSize > label.font.pointSize ||
            (candidate.font.pointSize == label.font.pointSize &&
             CGRectGetMinY([candidate convertRect:candidate.bounds toView:nameGroup]) <= CGRectGetMinY([label convertRect:label.bounds toView:nameGroup])))) continue;
        candidate = label;
    }
    return candidate;
}
static NSArray<UIView *> *DKPSLStatisticGroups(UICollectionViewCell *cell) {
    static NSSet<NSString *> *captions;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ captions = [NSSet setWithArray:@[@"获赞", @"互关", @"关注", @"粉丝"]]; });
    NSMutableArray<UIView *> *labels = [NSMutableArray array];
    NSMutableSet<NSString *> *found = [NSMutableSet set];
    for (UIView *view in DKPSLSubtree(cell.contentView)) {
        if (view == cell.contentView || ![view isKindOfClass:UILabel.class] || view.hidden || view.alpha <= .01) continue;
        UILabel *label = (id)view; NSString *caption = label.text ?: label.attributedText.string;
        if (![captions containsObject:caption ?: @""] || [found containsObject:caption]) continue;
        [found addObject:caption]; [labels addObject:label];
    }
    if (labels.count != 4) return nil;
    UIView *container = labels.firstObject;
    for (UIView *label in labels) container = DKPSLCommon(container, label, cell.contentView);
    if (!container) return nil;
    NSMutableArray<UIView *> *groups = [NSMutableArray arrayWithCapacity:4];
    for (UIView *label in labels) {
        UIView *branch = label;
        while (branch.superview && branch.superview != container) branch = branch.superview;
        if (branch == label || branch.superview != container || [groups containsObject:branch]) return nil;
        [groups addObject:branch];
    }
    return [groups sortedArrayUsingComparator:^NSComparisonResult(UIView *left, UIView *right) {
        CGFloat lx = CGRectGetMidX([left convertRect:left.bounds toView:cell.contentView]);
        CGFloat rx = CGRectGetMidX([right convertRect:right.bounds toView:cell.contentView]);
        return lx < rx ? NSOrderedAscending : lx > rx ? NSOrderedDescending : NSOrderedSame;
    }];
}
static BOOL DKPSLPlaceStatistics(DKPSLState *state, UICollectionViewCell *cell) {
    NSArray<UIView *> *groups = DKPSLStatisticGroups(cell);
    if (!groups) return NO;
    UIView *body = cell.contentView;
    CGFloat width = CGRectGetWidth(body.bounds), left = CGRectGetMinX(body.bounds);
    CGRect rects[4];
    for (NSUInteger i = 0; i < 4; i++) {
        UIView *group = groups[i];
        CGAffineTransform t = group.transform;
        if (fabs(t.a-1)>.001 || fabs(t.d-1)>.001 || fabs(t.b)>.001 || fabs(t.c)>.001) return NO;
        rects[i] = [group convertRect:group.bounds toView:body];
        if (!DKPSLFiniteRect(rects[i]) || CGRectGetWidth(rects[i]) > width * .5) return NO;
    }
    CGFloat shifts[4];
    for (NSUInteger i = 0; i < 4; i++) {
        CGFloat center = left + width * ((CGFloat)i + .5) / 4;
        shifts[i] = center - CGRectGetMidX(rects[i]);
        if (CGRectGetMinX(rects[i]) + shifts[i] < left - 1 || CGRectGetMaxX(rects[i]) + shifts[i] > left + width + 1) return NO;
        for (UIView *parent = groups[i].superview; parent && parent != body; parent = parent.superview) {
            CGRect bounds = [parent convertRect:parent.bounds toView:body];
            if (!CGRectContainsRect(CGRectInset(bounds, -1, -1), CGRectOffset(rects[i], shifts[i], 0))) return NO;
        }
        for (NSUInteger j = 0; j < i; j++) {
            CGRect a = CGRectOffset(rects[i], shifts[i], 0), b = CGRectOffset(rects[j], shifts[j], 0);
            if (CGRectIntersectsRect(CGRectInset(a, -2, 0), CGRectInset(b, -2, 0))) return NO;
        }
    }
    for (NSUInteger i = 0; i < 4; i++) DKAdjustTransform(groups[i], CGAffineTransformMakeTranslation(shifts[i], 0));
    BOOL verified = YES;
    for (NSUInteger i = 0; i < 4; i++) {
        CGRect actual = [groups[i] convertRect:groups[i].bounds toView:body];
        if (!DKPSLFiniteRect(actual) || fabs(CGRectGetMidX(actual) - (left + width * ((CGFloat)i + .5) / 4)) > 1 ||
            fabs(CGRectGetMinY(actual) - CGRectGetMinY(rects[i])) > 1 ||
            !CGRectContainsRect(CGRectInset(body.bounds, -1, -1), actual)) verified = NO;
    }
    if (!verified) { for (UIView *group in groups) DKAdjustTransform(group, CGAffineTransformIdentity); return NO; }
    state.statGroups = groups; state.statCell = cell; return YES;
}
static UICollectionViewCell *DKPSLStatisticsCell(DKPSLState *state, NSArray<UIView *> *headerTree) {
    Class cls = NSClassFromString(@"AWEProfileHeaderSocialStatisticCollectionViewCellV2");
    if (!cls) return nil;
    UICollectionViewCell *match = nil;
    for (UIView *view in headerTree) {
        if (![view isKindOfClass:cls] || ![view isKindOfClass:UICollectionViewCell.class] ||
            ![view isDescendantOfView:state.collection] || !DKPSLMine(view)) continue;
        if (match) return nil;
        match = (id)view;
    }
    return match;
}
static void DKPSLRefreshAfterAccessory(DKPSLState *state, UICollectionViewCell *cell, NSIndexPath *path, CGRect rect) {
    BOOL changed = state.styledAccessoryCell != cell || ![state.styledAccessoryPath isEqual:path] ||
        !CGRectEqualToRect(state.styledAccessoryRect, rect);
    if (!changed || state.accessoryRefreshQueued) return;
    state.styledAccessoryCell = cell; state.styledAccessoryPath = path; state.styledAccessoryRect = rect; state.accessoryRefreshQueued = YES;
    __weak DKPSLState *weak = state;
    dispatch_async(dispatch_get_main_queue(), ^{
        DKPSLState *live = weak; if (!live) return;
        live.accessoryRefreshQueued = NO;
        if (live.enabled && live.header.window) DKProfileStudioQueueHeader(live.header);
    });
}
static BOOL DKPSLInstallEdit(DKPSLState *state, UIView *nameGroup, UICollectionViewCell *shortcut) {
    if (!shortcut || !DKPSLMine(DKPSLObject(shortcut, @"profileContext"))) return NO;
    UIControl *source = DKPSLNativeEditControl(shortcut);
    if (!source || !source.enabled || !source.window || ![source isDescendantOfView:shortcut] ||
        ![shortcut isDescendantOfView:state.header] || ![[state.collection indexPathForCell:shortcut] isKindOfClass:NSIndexPath.class]) return NO;
    UILabel *label = DKPSLNameLabel(nameGroup); if (!label) return NO;
    CGRect ink = DKPSLInkRect(label, state.nameCell);
    if (!DKPSLFiniteRect(ink)) return NO;
    CGRect local = [state.nameCell convertRect:ink toView:nameGroup];
    CGFloat width = 52, height = 30, gap = 7;
    CGFloat x = CGRectGetMaxX(local) + gap;
    // Keep the nickname's trailing badge and native controls ahead of Edit.
    for (UIView *peer in DKPSLSubtree(nameGroup)) {
        if (peer == label || peer.hidden || peer.alpha <= .01 ||
            (![peer isKindOfClass:UILabel.class] && ![peer isKindOfClass:UIImageView.class])) continue;
        CGRect peerInk = DKPSLInkRect(peer, nameGroup);
        if (DKPSLFiniteRect(peerInk) && CGRectGetMinY(peerInk) <= CGRectGetMidY(local) &&
            CGRectGetMaxY(peerInk) >= CGRectGetMidY(local)) x = MAX(x, CGRectGetMaxX(peerInk) + gap);
    }
    if (x + width > CGRectGetWidth(nameGroup.bounds) + CGRectGetMinX(nameGroup.bounds) + 1 ||
        x < CGRectGetMinX(nameGroup.bounds) - 1) return NO;
    DKPSLEditButton *button = state.editButton;
    if (!button) {
        button = [DKPSLEditButton buttonWithType:UIButtonTypeCustom];
        [button setTitle:@"编辑" forState:UIControlStateNormal]; button.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        button.layer.cornerRadius = height * .5; button.layer.borderWidth = .8;
        button.layer.borderColor = [UIColor colorWithWhite:1 alpha:.78].CGColor;
        button.backgroundColor = [UIColor colorWithWhite:1 alpha:.18]; button.clipsToBounds = YES;
        [button addTarget:button action:@selector(forwardEdit) forControlEvents:UIControlEventTouchUpInside];
        state.editButton = button;
    }
    BOOL pearl = ![DKProfileStudioConfig()[@"appearance"] isEqual:@"ocean"];
    UIColor *inkColor = pearl ? [UIColor colorWithWhite:.16 alpha:1] : UIColor.whiteColor;
    [button setTitleColor:inkColor forState:UIControlStateNormal];
    button.frame = CGRectMake(x, CGRectGetMidY(local)-height*.5, width, height);
    button.source = source; button.header = state.header; button.collection = state.collection; button.cell = shortcut;
    button.nativeSource = state.source; button.nativeDelegate = state.delegate;
    button.path = [state.collection indexPathForCell:shortcut]; button.account = DY778CurrentAccountID();
    [nameGroup addSubview:button]; [button layoutIfNeeded];
    state.editOriginal = shortcut.contentView;
    DKAdjustAlpha(state.editOriginal, 0);
    return YES;
}
static void DKPSLRestoreViews(DKPSLState *state) {
    DKPSLRestorePlacement(state); DKPSLRemoveEdit(state);
    state.statCell = nil;
    state.accessoryCell = state.styledAccessoryCell = nil;
    state.accessoryPath = state.styledAccessoryPath = nil;
    state.accessoryRect = state.styledAccessoryRect = CGRectZero;
    state.headerHeightAttempts = 0;
    state.accessoryRefreshQueued = NO;
    DKProfileStudioStackSetAccessoryFrames(state.collection, @{});
    DKProfileStudioHeaderHeightRestore(state.header);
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
    DKProfileStudioHeaderHeightRestore(state.header);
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
        DKProfileStudioIsOwnHeader(state.header) &&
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
    if (state.enabled && !state.applying && state.header.window) DKProfileStudioQueueHeader(state.header);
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
        if (state.avatarCell == cell || state.nameCell == cell || state.editButton.cell == cell || state.statCell == cell)
            DKPSLDeactivate(state, @"原生资料正在复用，保留原布局");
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
    DKPSLHookView(NSClassFromString(@"AWEProfileHeaderHomeShortcutCell"));
    DKPSLHookView(NSClassFromString(@"AWEProfileHeaderSocialStatisticCollectionViewCellV2"));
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
static NSArray<UIView *> *DKPSLDetailBranchesAtDepth(UIView *target, UIView *nameLabel, NSUInteger depth) {
    if (depth > 8) return nil;
    NSMutableArray<UIView *> *rows = [NSMutableArray array];
    for (UIView *child in target.subviews) {
        if (child.hidden || child.alpha <= .01 || CGRectIsEmpty(child.bounds)) continue;
        // A complete native control owns its own tap region, including edit,
        // verification marks and nickname gestures. Never split its children.
        if ([child isKindOfClass:UIControl.class] || [child isKindOfClass:UILabel.class] ||
            [child isKindOfClass:UIImageView.class] || child.gestureRecognizers.count) [rows addObject:child];
        else if (![child isKindOfClass:UIVisualEffectView.class] && ![NSStringFromClass(child.class) hasPrefix:@"DK"]) {
            NSArray *children = DKPSLDetailBranchesAtDepth(child, nameLabel, depth + 1);
            if (!children) return nil;
            [rows addObjectsFromArray:children];
        }
        if (rows.count > 48) return nil;
    }
    return rows;
}
static BOOL DKPSLCenterDetailRows(DKPSLState *state, UIView *nameGroup, UIView *nameLabel) {
    NSArray<UIView *> *rows = DKPSLDetailBranchesAtDepth(nameGroup, nameLabel, 0);
    if (!rows.count || rows.count > 48) return NO;
    UICollectionViewCell *cell = state.nameCell;
    DKPSRowRect rects[48]; double shifts[48];
    for (NSUInteger i = 0; i < rows.count; i++) {
        CGRect ink = DKPSLInkRect(rows[i], cell);
        rects[i] = (DKPSRowRect){ink.origin.x, ink.origin.y, ink.size.width, ink.size.height};
    }
    if (!DKPSCenterRows(rects, rows.count, CGRectGetMinX(cell.bounds), CGRectGetWidth(cell.bounds), shifts)) return NO;
    // Validate the complete transaction before touching any branch. Adjacent
    // nickname/edit/badge views must share one horizontal translation.
    for (NSUInteger i = 0; i < rows.count; i++) {
        UIView *row = rows[i];
        CGAffineTransform native = row.transform;
        if (fabs(native.a-1) > .001 || fabs(native.d-1) > .001 || fabs(native.b) > .001 || fabs(native.c) > .001) return NO;
        CGRect expected = CGRectOffset(DKPSLInkRect(row, cell), shifts[i], 0);
        BOOL fits = CGRectContainsRect(CGRectInset(cell.bounds, -1, -1), expected);
        for (UIView *parent = row.superview; fits && parent && parent != cell; parent = parent.superview)
            if (parent.clipsToBounds && !CGRectContainsRect(CGRectInset([parent convertRect:parent.bounds toView:cell], -1, -1), expected)) fits = NO;
        if (!fits) return NO;
    }
    for (NSUInteger i = 0; i < rows.count; i++) DKAdjustTransform(rows[i], CGAffineTransformMakeTranslation(shifts[i], 0));
    for (NSUInteger i = 0; i < rows.count; i++) {
        CGRect actual = DKPSLInkRect(rows[i], cell);
        if (!DKPSLFiniteRect(actual) || fabs(CGRectGetMinX(actual) - rects[i].x - shifts[i]) > 1 ||
            fabs(CGRectGetMinY(actual) - rects[i].y) > 1) {
            for (UIView *row in rows) DKAdjustTransform(row, CGAffineTransformIdentity);
            return NO;
        }
    }
    state.detailRows = rows; return YES;
}
static void DKPSLCenterMultilineText(DKPSLState *state, UIView *group) {
    NSMutableArray *saved = [NSMutableArray array];
    for (UIView *view in DKPSLSubtree(group)) {
        if (![view isKindOfClass:UILabel.class] || view.hidden || view.alpha <= .01) continue;
        UILabel *label = (id)view;
        if (label.numberOfLines == 1 || (![(label.text ?: label.attributedText.string) containsString:@"\n"] &&
            CGRectGetHeight(label.bounds) < label.font.lineHeight * 1.35)) continue;
        DKPSLTextAlignment *alignment = [DKPSLTextAlignment new]; alignment.label = label;
        alignment.alignment = label.textAlignment; alignment.attributed = label.attributedText;
        label.textAlignment = NSTextAlignmentCenter;
        if (label.attributedText.length) {
            NSMutableAttributedString *text = [label.attributedText mutableCopy];
            [alignment.attributed enumerateAttribute:NSParagraphStyleAttributeName inRange:NSMakeRange(0, text.length)
                options:0 usingBlock:^(NSParagraphStyle *style, NSRange range, __unused BOOL *stop) {
                    NSMutableParagraphStyle *center = [style mutableCopy] ?: [NSMutableParagraphStyle new];
                    center.alignment = NSTextAlignmentCenter; [text addAttribute:NSParagraphStyleAttributeName value:center range:range];
                }];
            alignment.applied = text; label.attributedText = text;
        }
        [saved addObject:alignment];
    }
    state.textAlignments = saved;
}
static BOOL DKPSLApplyStack(DKPSLState *state, UICollectionView *collection, UICollectionViewCell *avatar,
                           UICollectionViewCell *name, DKPSLAvatar *info, UIView *nameLabel, NSArray<UIView *> *headerTree) {
    DKPSLRestorePlacement(state); DKPSLRemoveEdit(state);
    if (state.collection && state.collection != collection) {
        DKProfileStudioStackRestore(state.collection); DKProfileStudioHeaderHeightRestore(state.header);
        DKProfileStudioStackSetAccessoryFrames(state.collection, @{});
        state.accessoryCell = state.styledAccessoryCell = nil;
        state.accessoryPath = state.styledAccessoryPath = nil;
    }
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
    if (!reserved) {
        CGFloat added = DKProfileStudioStackAddedHeight(collection);
        if (added <= .5) DKProfileStudioHeaderHeightRestore(state.header);
        BOOL heightReserved = added > .5 && DKProfileStudioHeaderHeightReserve(state.header, collection, added);
        state.status = heightReserved ? @"原生页面正在应用资料新增高度" : DKProfileStudioStackStatus(collection);
        if (added > .5 && state.headerHeightAttempts < 6) {
            state.headerHeightAttempts++; __weak DKPSLState *weak = state;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                DKPSLState *live = weak; if (live.enabled && !live.centered && live.header.window) DKPSLQueue(live);
            });
        }
        DKPSLReport(state); return NO;
    }
    state.headerHeightAttempts = 0;
    // The exact header owner may already have a reservation from a previous
    // pending pass. Keep it while this same native layout remains active.
    CGFloat addedHeight = DKProfileStudioStackAddedHeight(collection);
    if (addedHeight <= .5) DKProfileStudioHeaderHeightRestore(state.header);
    UICollectionViewCell *shortcut = nil;
    BOOL ambiguousShortcut = NO;
    Class shortcutClass = NSClassFromString(@"AWEProfileHeaderHomeShortcutCell");
    for (UIView *view in headerTree) {
        if (![view isKindOfClass:shortcutClass] || ![view isKindOfClass:UICollectionViewCell.class] ||
            ![view isDescendantOfView:collection] || view.hidden || view.alpha <= .01) continue;
        if (shortcut) { ambiguousShortcut = YES; break; }
        shortcut = (id)view;
    }
    BOOL movedEdit = !ambiguousShortcut && DKPSLInstallEdit(state, nameGroup, shortcut);
    UICollectionViewCell *statistics = DKPSLStatisticsCell(state, headerTree);
    NSMutableDictionary *accessories = [NSMutableDictionary dictionary];
    if (statistics) {
        NSIndexPath *path = [collection indexPathForCell:statistics];
        CGRect base = DKProfileStudioStackBaseFrame(collection, statistics);
        CGFloat left = collection.adjustedContentInset.left;
        CGFloat width = CGRectGetWidth(collection.bounds) - left - collection.adjustedContentInset.right;
        CGRect desired = CGRectZero;
        if ((!shortcut || movedEdit) && path && DKPSLFiniteRect(base) && width > 0 && fabs(CGRectGetWidth(base) - width) > 1) {
            desired = CGRectMake(left, CGRectGetMinY(base), width, CGRectGetHeight(base));
            accessories[path] = [NSValue valueWithCGRect:desired];
        }
        if (!DKProfileStudioStackSetAccessoryFrames(collection, accessories)) {
            [accessories removeAllObjects]; DKProfileStudioStackSetAccessoryFrames(collection, @{});
        }
        state.accessoryCell = accessories.count ? statistics : nil;
        state.accessoryPath = accessories.count ? path : nil;
        state.accessoryRect = accessories.count ? desired : CGRectZero;
        if (accessories.count) DKPSLRefreshAfterAccessory(state, statistics, path, desired);
    } else {
        state.accessoryCell = nil; state.accessoryPath = nil;
        state.accessoryRect = CGRectZero; state.styledAccessoryCell = nil; state.styledAccessoryPath = nil;
        state.styledAccessoryRect = CGRectZero;
        DKProfileStudioStackSetAccessoryFrames(collection, @{});
    }
    [collection layoutIfNeeded];
    if (statistics) DKPSLPlaceStatistics(state, statistics);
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
    // Center every text band before positioning the full details group. Using
    // only the nickname as the horizontal anchor can push a long ID/bio out.
    DKPSLCenterMultilineText(state, nameGroup);
    BOOL namePlaced = DKPSLCenterDetailRows(state, nameGroup, nameLabel) &&
        DKPSLPlace(nameGroup,nameGroup,nil,name,nameTop,YES);
    CGRect a = DKPSLInkRect(avatarTarget,collection), n = DKPSLInkRect(nameGroup,collection);
    if (separateBadge && !badge.hidden && badge.alpha > .01) a = CGRectUnion(a,[badge convertRect:badge.bounds toView:collection]);
    state.centered = avatarPlaced && namePlaced && DKPSLFiniteRect(a) && DKPSLFiniteRect(n) && CGRectGetMinY(n) >= CGRectGetMaxY(a) + 3;
    if (!state.centered) { DKPSLDeactivate(state,@"原生资料的可见区域未通过居中核对"); return NO; }
    state.status = movedEdit ? @"头像居中，昵称与编辑成组，资料逐行居中" : @"头像与资料逐行居中，保留原生编辑入口";
    DKPSLReport(state); return YES;
}

BOOL DKProfileStudioLayoutApply(UIView *header, BOOL enabled) {
    if (!NSThread.isMainThread || !header) return NO;
    if (!enabled || !DKProfileStudioIsOwnHeader(header)) { DKProfileStudioLayoutRestore(header); return NO; }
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
        NSArray<UIView *> *headerTree = DKPSLSubtree(header);
        for (UIView *view in headerTree) if (rowClass && [view isKindOfClass:rowClass] && DKPSLMine(DKPSLObject(view, @"context"))) {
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
            return DKPSLApplyStack(state,collection,avatar,name,info,nameTarget,headerTree);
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

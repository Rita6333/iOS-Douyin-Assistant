#import "DKMessageStudio.h"
#import "DKMessageStudioGlassView.h"
#import "DKMessageStudioInteraction.h"
#import "DKMessageStudioDatePolicy.h"
#import "DKMessageStudioRowPolicy.h"
#import "DY778Core.h"
#import "DKLicense.h"
#import "DKRuntimeLog.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <string.h>

NSNotificationName const DKMessageStudioChangedNotification = @"DKMessageStudioChanged";
static NSString *const DKStudioAccountsKey = @"message.studio.accounts";
static NSHashTable *DKStudioStates;
static NSString *DKStudioHookStatus = @"尚未打开消息主页";
static BOOL DKStudioFilterHooksReady;
static char DKStudioStateKey, DKStudioCellKey, DKStudioCanvasKey;

// The wallpaper canvas covers the whole message page. Native containers above
// the table paint opaque surfaces that would hide it; clearing is tracked per
// view so leaving the page restores exactly what we changed.
@interface DKStudioCanvasState : NSObject
@property(nonatomic, strong) UIColor *background;
@property(nonatomic, strong) UIColor *layerColor;
@property(nonatomic, strong) UIImage *fillImage;
@end
@implementation DKStudioCanvasState @end
static void DKStudioClearCanvas(UIView *view, NSHashTable<UIView *> *tracked) {
    if (!view) return;
    UIColor *color = view.backgroundColor;
    BOOL painted = color && CGColorGetAlpha(color.CGColor) > 0;
    CGColorRef layerColor = painted ? NULL : view.layer.backgroundColor;
    BOOL paintedLayer = layerColor && CGColorGetAlpha(layerColor) > 0;
    UIImageView *imageView = [view isKindOfClass:UIImageView.class] ? (UIImageView *)view : nil;
    UIImage *fill = imageView.image;
    // The host also uses stretched solid pixels for its themed backing.
    if (fill.size.width > 1 || fill.size.height > 1) fill = nil;
    if (!painted && !paintedLayer && !fill) return;
    DKStudioCanvasState *saved = objc_getAssociatedObject(view, &DKStudioCanvasKey);
    if (!saved) {
        saved = [DKStudioCanvasState new];
        objc_setAssociatedObject(view, &DKStudioCanvasKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [tracked addObject:view];
    }
    if (paintedLayer) {
        saved.layerColor = [UIColor colorWithCGColor:layerColor];
        view.layer.backgroundColor = nil;
    }
    if (fill) { saved.fillImage = fill; imageView.image = nil; }
    if (painted) { saved.background = color; view.backgroundColor = UIColor.clearColor; }
}
static void DKStudioRestoreCanvas(UIView *view) {
    DKStudioCanvasState *saved = objc_getAssociatedObject(view, &DKStudioCanvasKey); if (!saved) return;
    if (saved.background && [view.backgroundColor isEqual:UIColor.clearColor]) view.backgroundColor = saved.background;
    if (saved.layerColor && !view.layer.backgroundColor) view.layer.backgroundColor = saved.layerColor.CGColor;
    if (saved.fillImage && !((UIImageView *)view).image) ((UIImageView *)view).image = saved.fillImage;
    objc_setAssociatedObject(view, &DKStudioCanvasKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void DKStudioClearBacking(UIView *view, CGFloat width, NSHashTable<UIView *> *tracked, NSInteger depth) {
    if (!view || depth <= 0 || [view isKindOfClass:UITableView.class] || [view isKindOfClass:UITableViewCell.class] ||
        [view isKindOfClass:UILabel.class] || [view isKindOfClass:UITextView.class] ||
        [view isKindOfClass:UIVisualEffectView.class] || [view isKindOfClass:DKMessageStudioGlassView.class] ||
        [view isKindOfClass:DKMessageStudioHeaderView.class]) return;
    CGSize size = view.bounds.size;
    BOOL item = [view isKindOfClass:UICollectionViewCell.class];
    if (!item && !DKMessageStudioBackingSize(size.width, size.height, width)) return;
    DKStudioClearCanvas(view, tracked);
    if ([view isKindOfClass:UIImageView.class] || [view isKindOfClass:UIButton.class]) return;
    if (item) {
        DKStudioClearCanvas(((UICollectionViewCell *)view).contentView, tracked);
        DKStudioClearCanvas(((UICollectionViewCell *)view).backgroundView, tracked);
        return;
    }
    for (UIView *child in view.subviews) DKStudioClearBacking(child, width, tracked, depth - 1);
}
static void DKStudioUpdate(id state, BOOL reload);

static NSDictionary *DKStudioDictionary(id value) { return [value isKindOfClass:NSDictionary.class] ? value : @{}; }
static NSDictionary *DKStudioDefaults(void) {
    return @{@"enabled":@NO, @"anniversaryEnabled":@NO, @"meetingEnabled":@NO,
        @"title":@"相恋纪念", @"selfName":@"我", @"peerName":@"对方", @"selfAvatar":@"", @"peerAvatar":@"",
        @"anniversaryDate":@"", @"meetingDate":@"", @"showAvatars":@YES, @"gradient":@YES,
        @"glassStyle":@"clear", @"wallpaper":@""};
}
NSDictionary *DKMessageStudioConfig(void) {
    NSString *account = DY778CurrentAccountID();
    NSMutableDictionary *config = [DKStudioDefaults() mutableCopy];
    if (account.length) [config addEntriesFromDictionary:DKStudioDictionary(DKStudioDictionary([DY778Preferences() objectForKey:DKStudioAccountsKey])[account])];
    config[@"account"] = account ?: @"";
    return config;
}
BOOL DKMessageStudioSaveConfig(NSDictionary *config) {
    NSString *account = DY778CurrentAccountID();
    if (!NSThread.isMainThread || !account.length || ![config isKindOfClass:NSDictionary.class]) return NO;
    if (config[@"account"] && ![config[@"account"] isEqual:account]) return NO;
    NSDictionary *defaults = DKStudioDefaults();
    id previousWallpaper = DKStudioDictionary(DKStudioDictionary([DY778Preferences() objectForKey:DKStudioAccountsKey])[account])[@"wallpaper"];
    NSMutableDictionary *clean = [NSMutableDictionary dictionary];
    for (NSString *key in defaults) {
        id value = config[key] ?: defaults[key];
        if ([defaults[key] isKindOfClass:NSNumber.class]) {
            if (![value isKindOfClass:NSNumber.class]) return NO; clean[key] = @([value boolValue]); continue;
        }
        if (![value isKindOfClass:NSString.class]) return NO;
        NSUInteger limit = [key hasSuffix:@"Avatar"] || [key isEqual:@"wallpaper"] ? 2048 : [key isEqual:@"title"] ? 30 : [key hasSuffix:@"Date"] ? 10 : 20;
        if ([value length] > limit || [value rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return NO;
        if ([key isEqual:@"glassStyle"] && ![@[@"clear", @"regular"] containsObject:value]) return NO;
        if ([key isEqual:@"wallpaper"] && [value length]) {
            BOOL directory = NO;
            if (![value isAbsolutePath]) return NO;
            // A vanished prior image already falls back to the default canvas;
            // it must not block disabling the feature or editing other settings.
            if (![value isEqual:previousWallpaper] &&
                (![NSFileManager.defaultManager fileExistsAtPath:value isDirectory:&directory] || directory)) return NO;
        }
        if ([key hasSuffix:@"Date"] && [value length] && !DKMessageStudioParseDate(value, NSTimeZone.localTimeZone)) return NO;
        clean[key] = value;
    }
    NSMutableDictionary *accounts = [DKStudioDictionary([DY778Preferences() objectForKey:DKStudioAccountsKey]) mutableCopy];
    accounts[account] = clean; DY778Set(DKStudioAccountsKey, accounts);
    [NSNotificationCenter.defaultCenter postNotificationName:DKMessageStudioChangedNotification object:nil];
    DKMessageStudioRefresh(); return YES;
}

static BOOL DKStudioMethod(Class cls, SEL selector, char result, const char *arguments) {
    Method method = class_getInstanceMethod(cls, selector); if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.methodReturnType[0] != result || signature.numberOfArguments != strlen(arguments) + 2) return NO;
    for (NSUInteger i = 0; arguments[i]; i++) if ([signature getArgumentTypeAtIndex:i + 2][0] != arguments[i]) return NO;
    return YES;
}
static UIUserInterfaceStyle DKStudioInterfaceStyle(UIView *view) {
    // Douyin's in-app theme does not change UIKit's traits. Read the same
    // theme that supplies the native conversation text, without plugin overrides.
    Class manager = NSClassFromString(@"AWEUIThemeManager");
    SEL selector = NSSelectorFromString(@"isLightTheme");
    if (DKStudioMethod(object_getClass(manager), selector, 'B', "") || DKStudioMethod(object_getClass(manager), selector, 'c', "")) {
        @try { return ((BOOL (*)(id, SEL))objc_msgSend)(manager, selector) ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark; }
        @catch (__unused NSException *exception) {}
    }
    return view.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
}
static id DKStudioObject(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (!object || !DKStudioMethod(object_getClass(object), selector, '@', "")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, selector); } @catch (__unused NSException *exception) { return nil; }
}
static NSNumber *DKStudioNumber(id object, NSString *name, BOOL boolean) {
    if (!object) return nil; SEL selector = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(object_getClass(object), selector); if (!method) return nil;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != 2) return nil;
    char type = signature.methodReturnType[0];
    @try {
        if (boolean && strchr("Bc", type)) return @(((BOOL (*)(id, SEL))objc_msgSend)(object, selector));
        if (!boolean && strchr("qQ", type)) return @(((long long (*)(id, SEL))objc_msgSend)(object, selector));
        if (!boolean && strchr("iI", type)) return @(((int (*)(id, SEL))objc_msgSend)(object, selector));
    } @catch (__unused NSException *exception) {}
    return nil;
}

@interface DKStudioCellState : NSObject
@property(nonatomic, strong) UIView *nativeBackground;
@property(nonatomic) BOOL nativeBackgroundHidden;
@property(nonatomic, strong) DKMessageStudioGlassView *decoration;
@property(nonatomic, weak) DKMessageStudioInteraction *interaction;
@property(nonatomic, weak) id model;
@property(nonatomic, weak) id ownerState;
@property(nonatomic) BOOL originalHidden, appliedHidden;
@property(nonatomic, strong) NSHashTable<UIView *> *cleared;
@end
@implementation DKStudioCellState @end

@interface DKStudioNativeState : NSObject
@property(nonatomic, weak) UIViewController *owner;
@property(nonatomic, weak) UITableView *table;
@property(nonatomic, strong) UIView *originalHeader;
@property(nonatomic) CGRect originalHeaderFrame, appliedHeaderFrame;
@property(nonatomic) BOOL originalHeaderHidden, appliedHeaderHidden;
@property(nonatomic, strong) UIView *wrapper;
@property(nonatomic, strong) DKMessageStudioHeaderView *header;
@property(nonatomic, strong) DKMessageStudioInteraction *interaction;
@property(nonatomic, strong) UIView *originalBackground;
@property(nonatomic, strong) UIColor *originalColor;
@property(nonatomic, strong) UIView *background;
@property(nonatomic, weak) UIView *host;
@property(nonatomic, strong) NSHashTable<UIView *> *canvases;
@property(nonatomic, strong) NSHashTable *cells;
@property(nonatomic, strong) NSMapTable *verifiedRows;
@property(nonatomic, copy) NSString *account;
@property(nonatomic) NSInteger filter;
@property(nonatomic) NSUInteger available;
@property(nonatomic) BOOL attached, refreshing, queued, reloadQueued, verifying, heightRouteVerified;
@property(nonatomic) NSTimeInterval lastUpdate;
@property(nonatomic) BOOL deferredLayout;
@property(nonatomic) BOOL offscreen;
@property(nonatomic) BOOL pendingData;
@property(nonatomic, copy) NSArray *models;
@property(nonatomic, strong) NSMutableArray<NSNumber *> *matches;
@property(nonatomic, copy) NSArray<NSNumber *> *counts;
@property(nonatomic, copy) NSDictionary *appliedConfig;
@end
@implementation DKStudioNativeState @end

static void DKStudioClearAround(DKStudioNativeState *state);
static void DKStudioMountBackground(DKStudioNativeState *state, UITableView *table);

static void DKStudioApplyTheme(DKStudioNativeState *state) {
    UIUserInterfaceStyle style = DKStudioInterfaceStyle(state.table);
    // The wrapper also contains the native header; only override our own views.
    if (state.background.overrideUserInterfaceStyle != style) state.background.overrideUserInterfaceStyle = style;
    if (state.header.overrideUserInterfaceStyle != style) state.header.overrideUserInterfaceStyle = style;
}

static void DKStudioQueueReload(DKStudioNativeState *state);
static void DKStudioSchedule(UIViewController *owner);
static void DKStudioDetach(DKStudioNativeState *state);
static BOOL DKStudioEnabled(void) { return DKLicenseIsAuthorized() && [DKMessageStudioConfig()[@"enabled"] boolValue]; }
static DKStudioNativeState *DKStudioState(UIViewController *owner, BOOL create) {
    DKStudioNativeState *state = objc_getAssociatedObject(owner, &DKStudioStateKey);
    if (!state && create) {
        state = [DKStudioNativeState new]; state.owner = owner; state.cells = [NSHashTable weakObjectsHashTable];
        state.canvases = [NSHashTable weakObjectsHashTable];
        state.interaction = [DKMessageStudioInteraction new];
        state.verifiedRows = [NSMapTable strongToWeakObjectsMapTable]; state.available = 1;
        objc_setAssociatedObject(owner, &DKStudioStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!DKStudioStates) DKStudioStates = [NSHashTable weakObjectsHashTable]; [DKStudioStates addObject:state];
    }
    return state;
}
static UITableView *DKStudioTable(UIViewController *owner) {
    id value = DKStudioObject(owner, @"tableView"); return [value isKindOfClass:UITableView.class] ? value : nil;
}
static NSArray *DKStudioModels(DKStudioNativeState *state) {
    // UITableView can ask its delegate for heights while rebuilding row metadata.
    // Keep those callbacks on the native path, including during first attachment.
    BOOL wasVerifying = state.verifying; state.verifying = YES;
    @try {
        id value = DKStudioObject(state.owner, @"chatList");
        if (![value isKindOfClass:NSArray.class] || [value count] > 20000 || state.table.dataSource != (id)state.owner) return nil;
        // Newer Douyin builds hand the table's delegate to an optimization proxy
        // instead of the chat controller itself. The proxy is only trusted after
        // our real height hook fired for this table: without that proof the
        // height filter cannot be enforced and rows would stay native.
        if (state.table.delegate != (id)state.owner && !state.heightRouteVerified) return nil;
        if (state.table.numberOfSections != 1 || [state.table numberOfRowsInSection:0] != (NSInteger)[value count]) return nil;
        return value;
    } @catch (__unused NSException *exception) { return nil; }
    @finally { state.verifying = wasVerifying; }
}
static BOOL DKStudioGroup(id chat, BOOL *known) {
    NSNumber *group = DKStudioNumber(chat, @"isGroupChat", YES);
    if (group) { *known = YES; return group.boolValue; }
    NSString *cid = DKStudioObject(chat, @"sessionId");
    if (![cid isKindOfClass:NSString.class] || !cid.length) return NO;
    for (NSString *name in @[@"conversation", @"con"]) {
        id conversation = DKStudioObject(chat, name);
        NSString *nativeID = DKStudioObject(conversation, @"identifier") ?: DKStudioObject(conversation, @"conversationID");
        if (![nativeID isEqual:cid]) continue;
        group = DKStudioNumber(conversation, @"isGroupChat", YES);
        if (group) { *known = YES; return group.boolValue; }
    }
    return NO;
}
static BOOL DKStudioSameModels(NSArray *left, NSArray *right) {
    if (left == right) return YES;
    if (!left || !right || left.count != right.count) return NO;
    for (NSUInteger i = 0; i < left.count; i++) if (left[i] != right[i]) return NO;
    return YES;
}
static BOOL DKStudioCollect(DKStudioNativeState *state) {
    NSArray *models = DKStudioModels(state);
    BOOL changed = !DKStudioSameModels(models,state.models); if (changed) [state.verifiedRows removeAllObjects];
    NSMutableArray *matches = [NSMutableArray array]; NSUInteger counts[] = {models.count,0,0,0};
    BOOL unreadKnown = models != nil, pinnedKnown = models != nil, groupsKnown = models != nil;
    for (id chat in models) {
        NSNumber *unread = DKStudioNumber(chat,@"unreadCount",NO), *pinned = DKStudioNumber(chat,@"stickOnTop",YES);
        BOOL known = NO, group = DKStudioGroup(chat,&known);
        unreadKnown &= unread != nil && unread.longLongValue >= 0; pinnedKnown &= pinned != nil; groupsKnown &= known;
        unsigned bits = 1 | (unread.longLongValue > 0 ? 2 : 0) | (pinned.boolValue ? 4 : 0) | (group ? 8 : 0);
        for (NSUInteger i=1;i<4;i++) if (bits & (1u<<i)) counts[i]++;
        [matches addObject:@(bits)];
    }
    unsigned available = DKMessageStudioAvailableFilters(models != nil && DKStudioFilterHooksReady,unreadKnown,pinnedKnown,groupsKnown);
    changed |= available != state.available || ![matches isEqual:state.matches];
    state.models = [models copy]; state.matches = matches; state.available = available;
    // An unknown mapping is not an empty inbox. Missing counts omit the number.
    state.counts = models ? @[@(counts[0]),@(counts[1]),@(counts[2]),@(counts[3])] : @[];
    if (!(available & (1u << state.filter))) state.filter = 0;
    return changed;
}
static BOOL DKStudioKeep(DKStudioNativeState *state, NSIndexPath *path) {
    if (!state.attached || !state.filter || state.refreshing || state.verifying || !DKStudioEnabled() || ![state.account isEqual:DY778CurrentAccountID()] || path.section != 0 || path.row < 0) return YES;
    // Cover both the model validation and the final live row-count check below.
    // A nested height callback must not start another metadata query.
    state.verifying = YES;
    @try {
        NSArray *models = DKStudioModels(state); NSUInteger row = (NSUInteger)path.row;
        id model = row < models.count ? models[row] : nil;
        BOOL exact = model && [state.verifiedRows objectForKey:@(row)] == model;
        unsigned matches = row < state.matches.count ? state.matches[row].unsignedIntValue : 1;
        // Native metadata can change on an existing model before setChatList/layout is called.
        if (exact && state.filter == 1) {
            NSNumber *unread = DKStudioNumber(model,@"unreadCount",NO); if (!unread || unread.longLongValue < 0) return YES;
            matches = unread.longLongValue > 0 ? matches | 2u : matches & ~2u;
        } else if (exact && state.filter == 2) {
            NSNumber *pinned = DKStudioNumber(model,@"stickOnTop",YES); if (!pinned) return YES;
            matches = pinned.boolValue ? matches | 4u : matches & ~4u;
        } else if (exact && state.filter == 3) {
            BOOL known = NO, group = DKStudioGroup(model,&known); if (!known) return YES;
            matches = group ? matches | 8u : matches & ~8u;
        }
        return !DKMessageStudioRowHidden((unsigned)state.filter,(unsigned)state.available,matches,
            state.table.dataSource == (id)state.owner,state.table.numberOfSections,[state.table numberOfRowsInSection:0],models.count,row,
            DKStudioSameModels(models,state.models),exact);
    } @catch (__unused NSException *exception) { return YES; }
    @finally { state.verifying = NO; }
}
static void DKStudioRestoreCell(UITableViewCell *cell) {
    DKStudioCellState *saved = objc_getAssociatedObject(cell,&DKStudioCellKey); if (!saved) return;
    objc_setAssociatedObject(cell,&DKStudioCellKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (cell.hidden == saved.appliedHidden) cell.hidden = saved.originalHidden;
    if (saved.nativeBackground.hidden) saved.nativeBackground.hidden = saved.nativeBackgroundHidden;
    for (UIView *canvas in saved.cleared) DKStudioRestoreCanvas(canvas); saved.cleared = nil;
    [saved.interaction releaseRow:cell];
    [saved.decoration removeFromSuperview];
}
static BOOL DKStudioVerifyCell(DKStudioNativeState *state, id chat, NSIndexPath *path) {
    if (!chat || path.section != 0 || path.row < 0) return NO;
    NSArray *models = DKStudioModels(state); NSUInteger row = (NSUInteger)path.row;
    if (!models || row >= models.count || chat != models[row] || !DKStudioSameModels(models,state.models)) return NO;
    if ([state.verifiedRows objectForKey:@(row)] == chat) return YES;
    for (NSNumber *otherRow in state.verifiedRows.keyEnumerator.allObjects) {
        if (otherRow.unsignedIntegerValue != row && [state.verifiedRows objectForKey:otherRow] == chat) [state.verifiedRows removeObjectForKey:otherRow];
    }
    [state.verifiedRows setObject:chat forKey:@(row)]; if (state.filter) DKStudioQueueReload(state);
    return YES;
}
// The host can update unread and pinned flags on an existing model. Update
// the verified row's counters without enumerating unrelated conversations.
static void DKStudioUpdateRowCounts(DKStudioNativeState *state, id chat, NSUInteger row) {
    if (row >= state.matches.count || state.counts.count != 4) return;
    unsigned old = state.matches[row].unsignedIntValue;
    NSNumber *unread = DKStudioNumber(chat,@"unreadCount",NO), *pin = DKStudioNumber(chat,@"stickOnTop",YES);
    if (((state.available & 2) && (!unread || unread.longLongValue < 0)) || ((state.available & 4) && !pin)) {
        DKStudioSchedule(state.owner); return;
    }
    unsigned next = (old & ~6u) | (unread.longLongValue > 0 ? 2u : 0u) | (pin.boolValue ? 4u : 0u);
    if (next == old) return;
    NSMutableArray *counts = [state.counts mutableCopy];
    state.matches[row] = @(next);
    for (NSUInteger i=1; i<=2; i++) {
        unsigned bit = 1u << i;
        if ((old ^ next) & bit) counts[i] = @([counts[i] integerValue] + ((next & bit) ? 1 : -1));
    }
    state.counts = counts;
    [state.header setCounts:counts availableFilters:state.available];
    if (state.filter && ((old ^ next) & (1u << state.filter))) DKStudioQueueReload(state);
}
static void DKStudioApplyCellBacking(UITableViewCell *cell, DKStudioCellState *saved) {
    if (!saved) return;
    if (saved.nativeBackground != cell.backgroundView) {
        if (saved.nativeBackground.hidden) saved.nativeBackground.hidden = saved.nativeBackgroundHidden;
        saved.nativeBackground = cell.backgroundView; saved.nativeBackgroundHidden = cell.backgroundView.hidden;
    }
    if (saved.nativeBackground && !saved.nativeBackground.hidden) {
        saved.nativeBackgroundHidden = NO;
        saved.nativeBackground.hidden = YES;
    }
    DKStudioClearCanvas(cell, saved.cleared);
    UIView *content = cell.contentView;
    for (UIView *child in cell.subviews) {
        if (child == content || child == cell.backgroundView || child == cell.selectedBackgroundView ||
            [content isDescendantOfView:child] || child.hidden || child.userInteractionEnabled) continue;
        DKStudioClearBacking(child, cell.bounds.size.width, saved.cleared, 3);
    }
    DKStudioClearBacking(content, content.bounds.size.width, saved.cleared, 8);
    if (saved.interaction) { [saved.interaction layoutRow:cell]; return; }
    // Keep the material above UIKit's cell background, below the avatar, labels and badge.
    if (saved.decoration.superview != content) [content insertSubview:saved.decoration atIndex:0];
    CGRect frame = CGRectInset(content.bounds, 12, 2);
    if (CGRectIsEmpty(frame)) frame = CGRectZero;
    if (!CGRectEqualToRect(saved.decoration.frame, frame)) saved.decoration.frame = frame;
}
static void DKStudioStyleCell(DKStudioNativeState *state, UITableViewCell *cell, NSIndexPath *path) {
    if (!state.attached || state.refreshing || state.verifying || !path || ![cell isKindOfClass:UITableViewCell.class]) return;
    if (![state.account isEqual:DY778CurrentAccountID()] || !DKLicenseIsAuthorized() || ![state.appliedConfig[@"enabled"] boolValue]) {
        DKStudioRestoreCell(cell); return;
    }
    id chat = DKStudioObject(DKStudioObject(cell,@"cellViewModel"),@"chat");
    BOOL verified = DKStudioVerifyCell(state,chat,path);
    if (verified) DKStudioUpdateRowCounts(state, chat, (NSUInteger)path.row);
    else {
        if (path.section == 0 && path.row >= 0) [state.verifiedRows removeObjectForKey:@(path.row)];
    }
    // The official 互动消息 row can use an unrelated cell class or omit cellViewModel.
    // A list-model fallback is sufficient for decoration only, never for hiding a row.
    Class nativeCell = NSClassFromString(@"AWEIMChatListCommonCell");
    BOOL nativeFamily = (nativeCell && [cell isKindOfClass:nativeCell]) ||
        [NSStringFromClass(cell.class) containsString:@"ChatList"];
    id candidate = chat;
    if (!candidate && path.section == 0 && (NSUInteger)path.row < state.models.count)
        candidate = state.models[(NSUInteger)path.row];
    BOOL interaction = DKMessageStudioInteractionRow(DKStudioNumber(candidate,@"type",NO).longLongValue,
        [DKStudioObject(candidate,@"sessionId") isEqual:@"-1003"],candidate != nil,
        !candidate && [DKMessageStudioInteraction hasInteractionTitleInCell:cell]);
    if (!DKMessageStudioDecorateRow(verified,nativeFamily,interaction,!interaction || state.interaction.enabled)) {
        DKStudioRestoreCell(cell); return;
    }
    id model = verified ? state.models[(NSUInteger)path.row] : nil;
    DKStudioCellState *saved = objc_getAssociatedObject(cell,&DKStudioCellKey);
    if (saved && (saved.model != model || saved.ownerState != state || interaction != (saved.interaction != nil))) {
        DKStudioRestoreCell(cell); saved = nil;
    }
    if (!saved) {
        saved = [DKStudioCellState new]; saved.cleared = [NSHashTable weakObjectsHashTable];
        saved.originalHidden = saved.appliedHidden = cell.hidden; saved.model = model; saved.ownerState = state;
        if (interaction) saved.interaction = state.interaction;
        else {
            saved.decoration = [DKMessageStudioGlassView new];
            saved.decoration.flexSourceView = cell;
            saved.decoration.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        }
        objc_setAssociatedObject(cell,&DKStudioCellKey,saved,OBJC_ASSOCIATION_RETAIN_NONATOMIC); [state.cells addObject:cell];
    }
    DKStudioApplyCellBacking(cell, saved);
    BOOL dark = state.background.overrideUserInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL clear = ![state.appliedConfig[@"glassStyle"] isEqual:@"regular"];
    if (interaction) [saved.interaction attachRow:cell dark:dark clearStyle:clear];
    else [saved.decoration configureDark:dark clearStyle:clear cornerRadius:20 highlight:YES];
    if (cell.hidden != saved.appliedHidden) saved.originalHidden = cell.hidden;
    saved.appliedHidden = saved.originalHidden || (verified && !DKStudioKeep(state,path)); cell.hidden = saved.appliedHidden;
}
static void DKStudioRestoreHeader(DKStudioNativeState *state) {
    UIView *header = state.originalHeader; if (!header) return;
    if (CGRectEqualToRect(header.frame,state.appliedHeaderFrame)) header.frame = state.originalHeaderFrame;
    if (header.hidden == state.appliedHeaderHidden) header.hidden = state.originalHeaderHidden;
}
static void DKStudioCaptureHeader(DKStudioNativeState *state, UIView *header) {
    state.originalHeader = header; state.originalHeaderFrame = header.frame; state.appliedHeaderFrame = header.frame;
    state.originalHeaderHidden = header.hidden; state.appliedHeaderHidden = header.hidden;
}
static void DKStudioUnmountPage(DKStudioNativeState *state) {
    [state.interaction detach];
    for (UIView *canvas in state.canvases) DKStudioRestoreCanvas(canvas);
    [state.canvases removeAllObjects];
    if (state.host && state.background.superview == state.host) [state.background removeFromSuperview];
    state.host = nil;
}
static void DKStudioDetach(DKStudioNativeState *state) {
    if (!state.attached) return; state.attached = NO; state.refreshing = YES;
    for (UITableViewCell *cell in state.cells.allObjects) DKStudioRestoreCell(cell); [state.cells removeAllObjects];
    DKStudioRestoreHeader(state);
    if (state.table.tableHeaderView == state.wrapper) { [state.originalHeader removeFromSuperview]; state.table.tableHeaderView = state.originalHeader; }
    else if (state.originalHeader.superview == state.wrapper) [state.originalHeader removeFromSuperview];
    DKStudioUnmountPage(state);
    if (state.table.backgroundView == state.background || state.table.backgroundView == nil) state.table.backgroundView = state.originalBackground;
    if ([state.table.backgroundColor isEqual:UIColor.clearColor]) state.table.backgroundColor = state.originalColor;
    state.header.filterChanged = nil; state.header.openSettings = nil;
    [state.background removeFromSuperview];
    [state.wrapper removeFromSuperview]; state.wrapper = nil; state.header = nil; state.background = nil; state.host = nil;
    state.originalHeader = nil; state.originalBackground = nil; state.appliedConfig = nil;
    state.filter = 0; state.models = nil; state.matches = nil; [state.verifiedRows removeAllObjects]; state.refreshing = NO;
    [state.table reloadData];
}
static void DKStudioLayout(DKStudioNativeState *state) {
    CGFloat width = state.table.bounds.size.width;
    UIView *original = state.originalHeader;
    if (original && !CGRectEqualToRect(original.frame,state.appliedHeaderFrame)) state.originalHeaderFrame = original.frame;
    if (original && original.hidden != state.appliedHeaderHidden) state.originalHeaderHidden = original.hidden;
    BOOL show = !state.originalHeaderHidden;
    CGFloat top = original && show ? MAX(0,state.originalHeaderFrame.size.height) : 0;
    if (original) {
        state.appliedHeaderHidden = !show; original.hidden = state.appliedHeaderHidden;
        state.appliedHeaderFrame = CGRectMake(0,0,width,state.originalHeaderFrame.size.height); original.frame = state.appliedHeaderFrame;
    }
    CGFloat height = [state.header preferredHeightForWidth:width]; state.header.frame = CGRectMake(0,top,width,height);
    CGRect frame = CGRectMake(0,0,width,top+height);
    if (!CGRectEqualToRect(state.wrapper.frame,frame)) { state.wrapper.frame = frame; state.table.tableHeaderView = state.wrapper; }
}
static void DKStudioClearAround(DKStudioNativeState *state) {
    CGFloat width = state.table.bounds.size.width;
    // Some builds put the skylight inside tableHeaderView, others beside the list.
    DKStudioClearBacking(state.originalHeader, width, state.canvases, 12);
    UIView *host = state.host;
    if (!host || ![state.table isDescendantOfView:host]) return;
    // Only visit the branches above the list and its direct ancestors. Never
    // descend through the table itself or into a neighbouring tab.
    for (UIView *branch = state.table; branch && branch != host; branch = branch.superview) {
        UIView *container = branch.superview;
        DKStudioClearCanvas(container, state.canvases);
        for (UIView *sibling in container.subviews) {
            if (sibling == branch || sibling == state.background || !CGRectIntersectsRect(container.bounds, sibling.frame)) continue;
            CGRect area = [sibling convertRect:sibling.bounds toView:host];
            if (CGRectGetMinY(area) > CGRectGetMinY(host.bounds) + host.bounds.size.height * .4) continue;
            DKStudioClearBacking(sibling, width, state.canvases, 10);
        }
    }
}
static UIView *DKStudioPageRoot(DKStudioNativeState *state) {
    UIViewController *owner = state.owner;
    UIView *root = owner.viewIfLoaded;
    if (!root.window || ![state.table isDescendantOfView:root]) return nil;
    // AWEIMChatListViewController may only own the region below the native
    // message navigation bar. Stop at the enclosing message page.
    for (UIViewController *parent = owner.parentViewController; parent; parent = parent.parentViewController) {
        UIView *page = parent.viewIfLoaded;
        if (!page || [parent isKindOfClass:UINavigationController.class] || [parent isKindOfClass:UITabBarController.class] ||
            [parent isKindOfClass:UIPageViewController.class] || [parent isKindOfClass:UISplitViewController.class] ||
            [page isKindOfClass:UIScrollView.class] || ![root isDescendantOfView:page]) break;
        NSString *name = NSStringFromClass(parent.class);
        BOOL messagePage = [name containsString:@"MessageTab"] || [name containsString:@"ChatList"] ||
            [name containsString:@"MessageCenter"] || [name containsString:@"MessageHome"];
        CGRect region = [root convertRect:root.bounds toView:page];
        BOOL fillsLowerRegion = CGRectGetMinY(region) > CGRectGetMinY(page.bounds) + 1 &&
            CGRectGetWidth(region) >= CGRectGetWidth(page.bounds) * .95 &&
            CGRectGetHeight(region) >= CGRectGetHeight(page.bounds) * .55;
        if (!messagePage && !fillsLowerRegion) break;
        root = page;
        if (CGRectGetMinY([page convertRect:page.bounds toView:page.window]) <= 1) break;
    }
    return root == state.table ? nil : root;
}
static void DKStudioMountBackground(DKStudioNativeState *state, UITableView *table) {
    // The page root carries one canvas for everything: navigation bar, stories
    // strip and the list. Without a usable root the canvas falls back to the
    // table alone, and a later pass can still upgrade to the page root.
    UIView *root = state.offscreen ? nil : DKStudioPageRoot(state);
    if (state.host != root) {
        DKStudioUnmountPage(state);
        state.host = root;
    }
    if (!root) {
        if (table.backgroundView != state.background) {
            if (table.backgroundView) state.originalBackground = table.backgroundView;
            table.backgroundView = state.background;
        }
        return;
    }
    if (table.backgroundView) {
        if (table.backgroundView != state.background) state.originalBackground = table.backgroundView;
        table.backgroundView = nil;
    }
    if (state.background.superview != root) {
        state.background.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [root insertSubview:state.background atIndex:0];
    }
    if (!CGRectEqualToRect(state.background.frame, root.bounds)) state.background.frame = root.bounds;
}
static void DKStudioRefreshEntry(DKStudioNativeState *state) {
    if (state.offscreen) return;
    UIView *entry = [state.interaction refreshEntryInHost:state.host table:state.table nativeHeader:state.originalHeader
        dark:state.background.overrideUserInterfaceStyle == UIUserInterfaceStyleDark
        clearStyle:![state.appliedConfig[@"glassStyle"] isEqual:@"regular"]];
    if (!entry) return;
    DKStudioClearBacking(entry, state.table.bounds.size.width, state.canvases, 8);
    // A section's native backing may sit between its content and the table.
    for (UIView *parent = entry.superview; parent && parent != state.table && parent != state.host; parent = parent.superview) {
        if ([parent isKindOfClass:UITableViewHeaderFooterView.class]) {
            DKStudioClearCanvas(((UITableViewHeaderFooterView *)parent).backgroundView,state.canvases);
        }
        DKStudioClearCanvas(parent,state.canvases);
    }
}
static void DKStudioUpdate(DKStudioNativeState *state, BOOL reload) {
    if (!state || state.refreshing || !NSThread.isMainThread) return;
    NSTimeInterval started = NSProcessInfo.processInfo.systemUptime;
    UITableView *table = DKStudioTable(state.owner); NSDictionary *config = DKMessageStudioConfig(); NSString *account = config[@"account"];
    BOOL enabled = DKLicenseIsAuthorized() && account.length && [config[@"enabled"] boolValue];
    if (!enabled || !table || (state.table && state.table != table) || (state.attached && ![state.account isEqual:account])) DKStudioDetach(state);
    if (!enabled || !table) return;
    state.table = table; state.refreshing = YES; state.lastUpdate = started;
    if (!state.attached) {
        state.attached = YES; state.account = account; DKStudioCaptureHeader(state,table.tableHeaderView);
        state.originalBackground = table.backgroundView; state.originalColor = table.backgroundColor;
        state.background = DKMessageStudioMakeBackgroundView();
        // One wallpaper canvas for the whole page: the page-root mount also
        // reaches the navigation bar and the stories strip above the table.
        DKStudioMountBackground(state, table);
        table.backgroundColor = UIColor.clearColor;
        state.wrapper = [UIView new]; state.header = [DKMessageStudioHeaderView new];
        if (state.originalHeader) [state.wrapper addSubview:state.originalHeader]; [state.wrapper addSubview:state.header]; table.tableHeaderView = state.wrapper;
        __weak DKStudioNativeState *weakState = state;
        state.header.filterChanged = ^(NSInteger filter) {
            DKStudioNativeState *live = weakState; if (!live || filter < 0 || filter > 3 || !(live.available & (1u << filter))) return;
            live.filter = filter; DKStudioUpdate(live,YES);
        };
        state.header.openSettings = ^{
            UIViewController *owner = weakState.owner; if (!owner || owner.presentedViewController) return;
            UIViewController *page = DKMessageStudioSettingsController();
            if (owner.navigationController) [owner.navigationController pushViewController:page animated:YES];
            else {
                UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
                page.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleDone target:page action:NSSelectorFromString(@"dismissSettings")];
                [owner presentViewController:navigation animated:YES completion:nil];
            }
        };
    } else {
        if (table.tableHeaderView != state.wrapper) {
            DKStudioRestoreHeader(state); [state.originalHeader removeFromSuperview]; DKStudioCaptureHeader(state,table.tableHeaderView);
            if (state.originalHeader) [state.wrapper insertSubview:state.originalHeader atIndex:0]; table.tableHeaderView = state.wrapper;
        }
        DKStudioMountBackground(state, table);
        if (![table.backgroundColor isEqual:UIColor.clearColor]) { state.originalColor = table.backgroundColor; table.backgroundColor = UIColor.clearColor; }
    }
    // The table background is below cells; keep the wrapper itself clear so its header can reveal it.
    state.wrapper.backgroundColor = UIColor.clearColor;
    DKStudioApplyTheme(state);
    DKStudioClearAround(state);
    NSInteger previousFilter = state.filter;
    BOOL changed = DKStudioCollect(state);
    DKRuntimeLogEventThrottled(@"message_studio", @"binding_status", @{
        @"wallpaper_host":state.host ? NSStringFromClass(state.host.class) : @"table",
        @"wallpaper_height":@(CGRectGetHeight(state.background.bounds)),
        @"models_validated":@(state.models != nil), @"model_count":state.models ? @(state.models.count) : @(-1),
        @"height_routed":@(state.heightRouteVerified),
        @"available_filters":@(state.available), @"host_style":@(state.background.overrideUserInterfaceStyle),
        @"glass_style":config[@"glassStyle"] ?: @"clear", @"wallpaper_configured":@([config[@"wallpaper"] isKindOfClass:NSString.class] && [config[@"wallpaper"] length] > 0),
        @"data_source_class":state.table.dataSource ? NSStringFromClass([state.table.dataSource class]) : @"nil",
        @"delegate_class":state.table.delegate ? NSStringFromClass([state.table.delegate class]) : @"nil"}, 30);
    // Keep native offscreen/reuse cells clean before UIKit configures them for another row.
    NSSet *visible = [NSSet setWithArray:table.indexPathsForVisibleRows ?: @[]];
    for (UITableViewCell *cell in state.cells.allObjects) {
        NSIndexPath *path = [table indexPathForCell:cell]; if (!path || ![visible containsObject:path]) DKStudioRestoreCell(cell);
    }
    if (![state.appliedConfig isEqual:config]) { state.appliedConfig = config; [state.header applyConfig:config]; }
    else [state.header updateNow];
    [state.header setCounts:state.counts availableFilters:state.available]; [state.header setFilter:state.filter];
    DKStudioLayout(state); state.refreshing = NO;
    if (reload) [table reloadData];
    for (NSIndexPath *path in table.indexPathsForVisibleRows) DKStudioStyleCell(state,[table cellForRowAtIndexPath:path],path);
    DKStudioRefreshEntry(state);
    if (changed && (state.filter || previousFilter) && !reload) DKStudioQueueReload(state);
    NSTimeInterval elapsed = (NSProcessInfo.processInfo.systemUptime - started) * 1000;
    if (elapsed >= 16) DKRuntimeLogEventThrottled(@"message_studio", @"slow_refresh", @{
        @"duration_ms":@((NSInteger)elapsed), @"model_count":@(state.models.count),
        @"visible_count":@(visible.count), @"reload":@(reload)}, 5);
}
static void DKStudioQueueReload(DKStudioNativeState *state) {
    if (!state || state.reloadQueued) return; state.reloadQueued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ state.reloadQueued = NO; if (state.attached && !state.refreshing) DKStudioUpdate(state,YES); });
}
static BOOL DKStudioRefreshLayout(DKStudioNativeState *state) {
    UITableView *table = state.table;
    if (!state.attached || !state.host || !state.models || !table || table != DKStudioTable(state.owner) ||
        table.tableHeaderView != state.wrapper || DKStudioPageRoot(state) != state.host ||
        state.background.overrideUserInterfaceStyle != DKStudioInterfaceStyle(table) ||
        !DKLicenseIsAuthorized() || ![state.account isEqual:DY778CurrentAccountID()] ||
        !DKStudioSameModels(state.models,DKStudioModels(state))) return NO;
    state.lastUpdate = NSProcessInfo.processInfo.systemUptime;
    state.refreshing = YES;
    DKStudioMountBackground(state,table);
    if (![table.backgroundColor isEqual:UIColor.clearColor]) { state.originalColor = table.backgroundColor; table.backgroundColor = UIColor.clearColor; }
    if (state.wrapper.bounds.size.width != table.bounds.size.width ||
        (state.originalHeader && (!CGRectEqualToRect(state.originalHeader.frame,state.appliedHeaderFrame) ||
                                  state.originalHeader.hidden != state.appliedHeaderHidden))) DKStudioLayout(state);
    DKStudioClearAround(state);
    state.refreshing = NO;
    for (UITableViewCell *cell in table.visibleCells) {
        DKStudioCellState *saved = objc_getAssociatedObject(cell,&DKStudioCellKey);
        NSIndexPath *path = [table indexPathForCell:cell];
        BOOL bound = path && path.section == 0 && (NSUInteger)path.row < state.models.count &&
            saved.model && state.models[(NSUInteger)path.row] == saved.model;
        if (!bound || (saved.interaction && (state.interaction.row != cell || !state.interaction.enabled))) {
            DKStudioStyleCell(state,cell,path);
        } else {
            DKStudioApplyCellBacking(cell,saved);
            DKStudioUpdateRowCounts(state,saved.model,(NSUInteger)path.row);
        }
    }
    DKStudioRefreshEntry(state);
    return YES;
}
static void DKStudioEnqueue(UIViewController *owner, BOOL data) {
    if (!owner) return;
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKStudioEnqueue(owner,data); }); return; }
    DKStudioNativeState *state = DKStudioState(owner,YES);
    if (state.refreshing) return;
    state.pendingData |= data;
    if (state.queued) return;
    state.queued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL changed = state.pendingData;
        state.queued = NO; state.pendingData = NO;
        if (changed || !DKStudioRefreshLayout(state)) DKStudioUpdate(state, NO);
    });
}
static void DKStudioSchedule(UIViewController *owner) {
    DKStudioEnqueue(owner,YES);
}
static void DKStudioScheduleLayout(UIViewController *owner) {
    DKStudioNativeState *state = DKStudioState(owner, NO);
    if (state.refreshing || state.queued || state.offscreen) return;
    // A single scroll/layout burst should not re-read every chat's metadata every frame.
    // Changes to the model, header, settings and filter still update immediately.
    NSTimeInterval delay = state.lastUpdate + .35 - NSProcessInfo.processInfo.systemUptime;
    if (!state.attached || !state.models || !state.host || delay <= 0 ||
        state.table.tableHeaderView != state.wrapper || state.wrapper.bounds.size.width != state.table.bounds.size.width ||
        ![state.account isEqual:DY778CurrentAccountID()]) {
        DKStudioEnqueue(owner,NO);
        return;
    }
    if (state.deferredLayout) return;
    state.deferredLayout = YES;
    NSTimeInterval scheduled = state.lastUpdate;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        state.deferredLayout = NO;
        if (state.attached && state.lastUpdate == scheduled && state.owner.viewIfLoaded.window) DKStudioEnqueue(state.owner,NO);
    });
}
void DKMessageStudioRefresh(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKMessageStudioRefresh(); }); return; }
    for (DKStudioNativeState *state in DKStudioStates.allObjects) DKStudioUpdate(state,NO);
}
void DKMessageStudioReset(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKMessageStudioReset(); }); return; }
    DY778Set(DKStudioAccountsKey,nil);
    [NSNotificationCenter.defaultCenter postNotificationName:DKMessageStudioChangedNotification object:nil];
    DKMessageStudioRefresh();
}
NSString *DKMessageStudioStatus(void) {
    for (DKStudioNativeState *state in DKStudioStates.allObjects) if (state.attached)
        return state.available == 15 ? @"消息主页已适配 · 分类仅筛选已核对的原生条目" :
            state.available & 14 ? @"消息主页已生效 · 部分分类可用，未核对条目保留" : @"消息主页样式已生效 · 会话筛选暂不可用";
    return DKStudioHookStatus;
}

void DKMessageStudioInstall(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKMessageStudioInstall(); }); return; }
    Class cls = NSClassFromString(@"AWEIMChatListViewController");
    if (!cls || !DKStudioMethod(cls,NSSelectorFromString(@"tableView"),'@',"") || !DKStudioMethod(cls,NSSelectorFromString(@"chatList"),'@',"")) { DKStudioHookStatus = @"当前抖音版本尚未取得消息主页接口"; return; }
    static NSMutableSet *installed; if (!installed) installed = [NSMutableSet set];
    for (NSString *event in @[@"viewDidAppear:", @"viewDidDisappear:"]) {
        SEL callback = NSSelectorFromString(event);
        if ([installed containsObject:event] || (!DKStudioMethod(cls,callback,'v',"B") && !DKStudioMethod(cls,callback,'v',"c"))) continue;
        Method method = class_getInstanceMethod(cls,callback);
        IMP original = method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^(UIViewController *owner, BOOL animated) {
            ((void (*)(id,SEL,BOOL))original)(owner,callback,animated);
            DKStudioNativeState *state = DKStudioState(owner,YES);
            state.offscreen = callback == @selector(viewDidDisappear:);
            if (!state.offscreen) DKStudioSchedule(owner);
            else if (state.host && state.host != owner.viewIfLoaded) DKStudioUnmountPage(state);
        });
        class_replaceMethod(cls,callback,replacement,method_getTypeEncoding(method)); [installed addObject:event];
    }
    for (NSString *name in @[@"viewDidLayoutSubviews",@"tableViewHeaderChanged"]) {
        SEL selector = NSSelectorFromString(name); if ([installed containsObject:name] || !DKStudioMethod(cls,selector,'v',"")) continue;
        IMP original = method_getImplementation(class_getInstanceMethod(cls,selector));
        IMP replacement = imp_implementationWithBlock(^(UIViewController *owner) {
            ((void (*)(id,SEL))original)(owner,selector);
            if (selector == @selector(viewDidLayoutSubviews)) DKStudioScheduleLayout(owner);
            else DKStudioEnqueue(owner,NO);
        });
        class_replaceMethod(cls,selector,replacement,method_getTypeEncoding(class_getInstanceMethod(cls,selector))); [installed addObject:name];
    }
    NSString *name = @"setChatList:"; SEL selector = NSSelectorFromString(name);
    if (![installed containsObject:name] && DKStudioMethod(cls,selector,'v',"@")) {
        IMP original = method_getImplementation(class_getInstanceMethod(cls,selector));
        IMP replacement = imp_implementationWithBlock(^(UIViewController *owner,id chats) {
            DKStudioNativeState *state = DKStudioState(owner,NO);
            if (![chats isKindOfClass:NSArray.class] || !DKStudioSameModels(chats,state.models)) {
                if (state.filter) for (UITableViewCell *cell in state.cells.allObjects) DKStudioRestoreCell(cell);
                [state.verifiedRows removeAllObjects]; state.models = nil;
            }
            ((void (*)(id,SEL,id))original)(owner,selector,chats); DKStudioSchedule(owner);
        });
        class_replaceMethod(cls,selector,replacement,method_getTypeEncoding(class_getInstanceMethod(cls,selector))); [installed addObject:name];
    }
    for (NSString *heightName in @[@"tableView:heightForRowAtIndexPath:",@"tableView:estimatedHeightForRowAtIndexPath:"]) {
        SEL heightSelector = NSSelectorFromString(heightName); if ([installed containsObject:heightName] || !DKStudioMethod(cls,heightSelector,'d',"@@")) continue;
        IMP original = method_getImplementation(class_getInstanceMethod(cls,heightSelector));
        BOOL realHeight = [heightName isEqualToString:@"tableView:heightForRowAtIndexPath:"];
        IMP replacement = imp_implementationWithBlock(^CGFloat(UIViewController *owner,UITableView *table,NSIndexPath *path) {
            DKStudioNativeState *state = DKStudioState(owner,NO);
            if (state.table == table) {
                // Only the real height callback proves that the delegate proxy
                // routes enforced row heights back to the hooked controller.
                if (realHeight && !state.heightRouteVerified) {
                    state.heightRouteVerified = YES;
                    if (!state.models) DKStudioSchedule(owner);
                }
                if (!DKStudioKeep(state,path)) return 0;
            }
            return ((CGFloat (*)(id,SEL,id,id))original)(owner,heightSelector,table,path);
        });
        class_replaceMethod(cls,heightSelector,replacement,method_getTypeEncoding(class_getInstanceMethod(cls,heightSelector))); [installed addObject:heightName];
    }
    name = @"tableView:cellForRowAtIndexPath:"; selector = NSSelectorFromString(name);
    if (![installed containsObject:name] && DKStudioMethod(cls,selector,'@',"@@")) {
        IMP original = method_getImplementation(class_getInstanceMethod(cls,selector));
        IMP replacement = imp_implementationWithBlock(^id(UIViewController *owner,UITableView *table,NSIndexPath *path) {
            // A cell may still carry our hidden/background state from its prior native row.
            DKStudioNativeState *state = DKStudioState(owner,NO);
            for (UITableViewCell *known in state.cells.allObjects) if ([table indexPathForCell:known] == nil) DKStudioRestoreCell(known);
            id result = ((id (*)(id,SEL,id,id))original)(owner,selector,table,path);
            if (state.table == table && [result isKindOfClass:UITableViewCell.class]) DKStudioStyleCell(state,result,path);
            return result;
        });
        class_replaceMethod(cls,selector,replacement,method_getTypeEncoding(class_getInstanceMethod(cls,selector))); [installed addObject:name];
    }
    name = @"tableView:willDisplayCell:forRowAtIndexPath:"; selector = NSSelectorFromString(name);
    if (![installed containsObject:name] && DKStudioMethod(cls,selector,'v',"@@@")) {
        IMP original = method_getImplementation(class_getInstanceMethod(cls,selector));
        IMP replacement = imp_implementationWithBlock(^(UIViewController *owner,UITableView *table,UITableViewCell *cell,NSIndexPath *path) {
            ((void (*)(id,SEL,id,id,id))original)(owner,selector,table,cell,path);
            DKStudioNativeState *state = DKStudioState(owner,NO); if (state.table == table) DKStudioStyleCell(state,cell,path);
        });
        class_replaceMethod(cls,selector,replacement,method_getTypeEncoding(class_getInstanceMethod(cls,selector))); [installed addObject:name];
    }
    name = @"tableView:didEndDisplayingCell:forRowAtIndexPath:"; selector = NSSelectorFromString(name);
    if (![installed containsObject:name] && DKStudioMethod(cls,selector,'v',"@@@")) {
        IMP original = method_getImplementation(class_getInstanceMethod(cls,selector));
        IMP replacement = imp_implementationWithBlock(^(UIViewController *owner,UITableView *table,UITableViewCell *cell,NSIndexPath *path) {
            DKStudioRestoreCell(cell); ((void (*)(id,SEL,id,id,id))original)(owner,selector,table,cell,path);
        });
        class_replaceMethod(cls,selector,replacement,method_getTypeEncoding(class_getInstanceMethod(cls,selector))); [installed addObject:name];
    }
    Class cellClass = NSClassFromString(@"AWEIMChatListCommonCell");
    SEL layoutSelector = @selector(layoutSubviews);
    Class skylight = NSClassFromString(@"AWEIMSkylightListView");
    if (![installed containsObject:@"skylight.layout"] && DKStudioMethod(skylight,layoutSelector,'v',"")) {
        Method layout = class_getInstanceMethod(skylight,layoutSelector);
        IMP original = method_getImplementation(layout);
        IMP replacement = imp_implementationWithBlock(^(UIView *list) {
            ((void (*)(id,SEL))original)(list,layoutSelector);
            for (DKStudioNativeState *state in DKStudioStates) {
                if (!state.attached || state.offscreen || !state.host || ![list isDescendantOfView:state.host]) continue;
                DKStudioClearBacking(list, state.table.bounds.size.width, state.canvases, 8);
                break;
            }
        });
        class_replaceMethod(skylight,layoutSelector,replacement,method_getTypeEncoding(layout));
        [installed addObject:@"skylight.layout"];
    }
    if (![installed containsObject:@"cell.layout"] && DKStudioMethod(cellClass,layoutSelector,'v',"")) {
        Method layout = class_getInstanceMethod(cellClass,layoutSelector);
        IMP original = method_getImplementation(layout);
        IMP replacement = imp_implementationWithBlock(^(UITableViewCell *cell) {
            ((void (*)(id,SEL))original)(cell,layoutSelector);
            // The host can repaint the official row after willDisplayCell.
            DKStudioApplyCellBacking(cell, objc_getAssociatedObject(cell, &DKStudioCellKey));
        });
        class_replaceMethod(cellClass, layoutSelector, replacement, method_getTypeEncoding(layout));
        [installed addObject:@"cell.layout"];
    }
    NSString *cellHook = @"cell.prepareForReuse"; SEL reuseSelector = NSSelectorFromString(@"prepareForReuse");
    if (![installed containsObject:cellHook] && DKStudioMethod(cellClass,reuseSelector,'v',"")) {
        IMP original = method_getImplementation(class_getInstanceMethod(cellClass,reuseSelector));
        IMP replacement = imp_implementationWithBlock(^(UITableViewCell *cell) { DKStudioRestoreCell(cell); ((void (*)(id,SEL))original)(cell,reuseSelector); });
        class_replaceMethod(cellClass,reuseSelector,replacement,method_getTypeEncoding(class_getInstanceMethod(cellClass,reuseSelector))); [installed addObject:cellHook];
    }
    static dispatch_once_t once; dispatch_once(&once, ^{
        for (NSNotificationName notification in @[UIApplicationDidBecomeActiveNotification,UIApplicationSignificantTimeChangeNotification,
            NSSystemTimeZoneDidChangeNotification,UIContentSizeCategoryDidChangeNotification,DKLicenseChangedNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:notification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DKMessageStudioRefresh(); }];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            NSDictionary *config = DKMessageStudioConfig();
            for (DKStudioNativeState *state in DKStudioStates.allObjects) {
                if (state.attached ? ![state.appliedConfig isEqual:config] : [config[@"enabled"] boolValue]) DKStudioUpdate(state,NO);
            }
        }];
        [NSTimer scheduledTimerWithTimeInterval:60 repeats:YES block:^(__unused NSTimer *timer) {
            if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
            for (DKStudioNativeState *state in DKStudioStates.allObjects) if (state.owner.viewIfLoaded.window) DKStudioUpdate(state,NO);
        }];
    });
    DKStudioHookStatus = @"已装载消息主页接口，请打开消息页";
    DKStudioFilterHooksReady = [installed containsObject:@"tableView:heightForRowAtIndexPath:"] && [installed containsObject:@"tableView:cellForRowAtIndexPath:"];
}

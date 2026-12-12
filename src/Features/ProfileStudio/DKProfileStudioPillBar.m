#import "DKProfileStudioPillBar.h"
#import "DKProfileStudioScope.h"
#import "DKMessageStudioGlassView.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <string.h>

// The native tab remains the sole scrollable, interactive and accessible item.
// Its material lives behind its title, so scrolling needs no offset observer.
@interface DKProfileStudioPill : DKMessageStudioGlassView
@property(nonatomic, weak) DKProfileStudioPillBar *owner;
@property(nonatomic, weak) UIView *item, *container;
@property(nonatomic, strong) UIView *fill;
@property(nonatomic) BOOL pearl, clearStyle, pillStyled;
@property(nonatomic) CGFloat pillRadius;
- (void)styleInFrame:(CGRect)frame pearl:(BOOL)pearl clearStyle:(BOOL)clear;
@end

@interface DKProfileStudioPillBar ()
@property(nonatomic, weak) UIView *root;
@property(nonatomic, strong) NSHashTable<DKProfileStudioPill *> *pills;
@property(nonatomic, strong) NSHashTable<UIGestureRecognizer *> *observers;
@property(nonatomic) BOOL scheduled;
- (void)nativeChanged:(id)sender;
@end

@implementation DKProfileStudioPill
- (void)styleInFrame:(CGRect)frame pearl:(BOOL)pearl clearStyle:(BOOL)clear {
    if (!CGRectEqualToRect(self.frame, frame)) self.frame = frame;
    CGFloat radius = MIN(CGRectGetHeight(frame), CGRectGetWidth(frame)) * .5;
    if (self.pillStyled && self.pearl == pearl && self.clearStyle == clear && self.pillRadius == radius) return;
    self.pearl = pearl; self.clearStyle = clear; self.pillRadius = radius; self.pillStyled = YES;
    [self configureDark:!pearl clearStyle:clear cornerRadius:radius highlight:YES];
    self.effectView.overrideUserInterfaceStyle = pearl ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
    self.effectView.layer.borderWidth = pearl ? .8 : .5;
    self.effectView.layer.borderColor = [UIColor colorWithWhite:1 alpha:pearl ? .72 : .28].CGColor;
    if (!self.fill) {
        self.fill = [[UIView alloc] initWithFrame:self.contentView.bounds];
        self.fill.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.fill.userInteractionEnabled = NO;
        self.fill.hidden = YES;
        [self.contentView addSubview:self.fill];
    }
    self.fill.backgroundColor = [UIColor colorWithWhite:1 alpha:pearl ? .97 : .25];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) self.hidden = !self.container || !DKProfileStudioSamePage(self.owner.root, self.item) ||
        ![self.item isDescendantOfView:self.container];
}
@end

static BOOL DKPSPillGetter(id receiver, SEL selector, const char *result) {
    Method method = receiver ? class_getInstanceMethod(object_getClass(receiver), selector) : NULL;
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    char type[16] = {0};
    method_getReturnType(method, type, sizeof(type));
    return strcmp(type, result) == 0;
}

// A native index is relative to the complete button array. Never reinterpret
// it as an index into the visible subset of a horizontally scrolled strip.
static UIView *DKPSPillIndexedItem(UIView *container) {
    SEL list = NSSelectorFromString(@"buttonArray"), selection = NSSelectorFromString(@"selectedIndex");
    if (!DKPSPillGetter(container, list, @encode(id)) || !DKPSPillGetter(container, selection, @encode(NSInteger))) return nil;
    @try {
        NSArray *items = ((id (*)(id, SEL))objc_msgSend)(container, list);
        NSInteger index = ((NSInteger (*)(id, SEL))objc_msgSend)(container, selection);
        if (![items isKindOfClass:NSArray.class] || index < 0 || (NSUInteger)index >= items.count) return nil;
        id item = items[(NSUInteger)index];
        return [item isKindOfClass:UIView.class] && [item isDescendantOfView:container] ? item : nil;
    } @catch (__unused NSException *exception) { return nil; }
}

static BOOL DKPSPillSelected(UIView *item) {
    if (item.accessibilityTraits & UIAccessibilityTraitSelected) return YES;
    if (!DKPSPillGetter(item, @selector(isSelected), @encode(BOOL))) return NO;
    @try { return ((BOOL (*)(id, SEL))objc_msgSend)(item, @selector(isSelected)); }
    @catch (__unused NSException *exception) { return NO; }
}

static const UIControlEvents DKPSPillEvents = UIControlEventTouchUpInside | UIControlEventValueChanged;

@implementation DKProfileStudioPillBar
- (instancetype)init {
    if ((self = [super init])) {
        _pills = [NSHashTable weakObjectsHashTable];
        _observers = [NSHashTable weakObjectsHashTable];
    }
    return self;
}
- (void)detach:(DKProfileStudioPill *)pill {
    [self.pills removeObject:pill];
    if (pill.owner != self) return;
    if ([pill.item isKindOfClass:UIControl.class])
        [(UIControl *)pill.item removeTarget:self action:@selector(nativeChanged:) forControlEvents:DKPSPillEvents];
    pill.owner = nil;
    [pill removeFromSuperview];
}
- (void)restore {
    for (DKProfileStudioPill *pill in self.pills.allObjects) [self detach:pill];
    for (UIGestureRecognizer *gesture in self.observers)
        [gesture removeTarget:self action:@selector(nativeChanged:)];
    [self.observers removeAllObjects];
    self.root = nil;
}
- (BOOL)hasSelectionInContainer:(UIView *)container {
    for (DKProfileStudioPill *pill in self.pills)
        if (pill.owner == self && pill.container == container && !pill.hidden && !pill.fill.hidden) return YES;
    return NO;
}
- (void)syncSelection {
    UIView *previous = nil, *selected = nil;
    for (DKProfileStudioPill *pill in self.pills.allObjects) {
        if (pill.owner != self || !self.root.window || !pill.container || ![pill.item isDescendantOfView:pill.container] ||
            !DKProfileStudioSamePage(self.root, pill.item)) { [self detach:pill]; continue; }
        if (previous != pill.container) {
            previous = pill.container;
            selected = DKPSPillIndexedItem(previous);
        }
        BOOL active = selected ? selected == pill.item : DKPSPillSelected(pill.item);
        if (pill.fill.hidden == active) pill.fill.hidden = !active;
    }
}
- (void)nativeChanged:(id)sender {
    if (self.scheduled || ([sender isKindOfClass:UIGestureRecognizer.class] &&
        ((UIGestureRecognizer *)sender).state != UIGestureRecognizerStateEnded)) return;
    // Defer until native targets finish. A tab switch must not rescan the page.
    self.scheduled = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        weakSelf.scheduled = NO;
        [weakSelf syncSelection];
    });
}
- (BOOL)applyRoot:(UIView *)root containers:(NSArray<UIView *> *)containers items:(NSArray<UIView *> *)items
            pearl:(BOOL)pearl clearStyle:(BOOL)clear {
    if (!NSThread.isMainThread) return NO;
    if (root != self.root || !root.window || !containers.count || !items.count) [self restore];
    if (!root.window || !containers.count || !items.count) return NO;
    self.root = root;
    NSMutableSet *unused = [NSMutableSet setWithArray:self.pills.allObjects];
    NSMutableSet *gestures = [NSMutableSet set];
    for (UIView *item in items) {
        UIView *container = item.superview;
        while (container && container != root && ![containers containsObject:container]) container = container.superview;
        if (!container || container == root || !DKProfileStudioSamePage(root, item)) continue;
        UIView *host = [item isKindOfClass:UICollectionViewCell.class] ? ((UICollectionViewCell *)item).contentView : item;
        CGFloat width = CGRectGetWidth(host.bounds), height = CGRectGetHeight(host.bounds);
        if (!isfinite(width) || !isfinite(height) || width < 24 || width > 180 || height < 20 || height > 96) continue;
        DKProfileStudioPill *pill = nil;
        for (UIView *child in host.subviews)
            if ([child isKindOfClass:DKProfileStudioPill.class]) { pill = (id)child; break; }
        if (pill && (pill.owner != self || pill.item != item)) {
            if (pill.owner) [pill.owner detach:pill]; else [pill removeFromSuperview];
            pill = nil;
        }
        if (!pill) {
            pill = [DKProfileStudioPill new];
            pill.owner = self; pill.item = item; pill.flexSourceView = item;
            pill.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
            if ([item isKindOfClass:UIControl.class])
                [(UIControl *)item addTarget:self action:@selector(nativeChanged:) forControlEvents:DKPSPillEvents];
            [self.pills addObject:pill];
        }
        [unused removeObject:pill];
        pill.container = container;
        CGFloat inset = MIN(4, width * .07);
        CGFloat h = MIN(34, height - 4);
        CGRect frame = CGRectMake(CGRectGetMinX(host.bounds) + inset, CGRectGetMidY(host.bounds) - h * .5, width - 2 * inset, h);
        [pill styleInFrame:frame pearl:pearl clearStyle:clear];
        if (pill.superview != host) [host insertSubview:pill atIndex:0];
        else if (pill.hidden) pill.hidden = NO;
        // Observe existing recognizers only. Never replace a delegate, add a
        // recognizer or write the native scroll position or selected index.
        for (UIView *node = item; node; node = node.superview) {
            for (UIGestureRecognizer *gesture in node.gestureRecognizers)
                if ([gesture isKindOfClass:UITapGestureRecognizer.class] ||
                    ([node isKindOfClass:UIScrollView.class] && gesture == ((UIScrollView *)node).panGestureRecognizer))
                    [gestures addObject:gesture];
            if (node == container) break;
        }
    }
    for (DKProfileStudioPill *pill in unused) [self detach:pill];
    for (UIGestureRecognizer *gesture in self.observers.allObjects) if (![gestures containsObject:gesture]) {
        [gesture removeTarget:self action:@selector(nativeChanged:)];
        [self.observers removeObject:gesture];
    }
    for (UIGestureRecognizer *gesture in gestures) if (![self.observers containsObject:gesture]) {
        [gesture addTarget:self action:@selector(nativeChanged:)];
        [self.observers addObject:gesture];
    }
    [self syncSelection];
    return self.pills.count > 0;
}
@end

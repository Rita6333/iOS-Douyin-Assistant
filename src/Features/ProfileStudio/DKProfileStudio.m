#import "DKProfileStudio.h"
#import "DKProfileStudioChrome.h"
#import "DKProfileStudioLayout.h"
#import "DKInsGlassView.h"
#import "DKMessageStudioGlassView.h"
#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKRuntimeLog.h"
#import "DY778Core.h"
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <string.h>
#import <math.h>

NSNotificationName const DKProfileStudioChangedNotification = @"DKProfileStudioChanged";
static NSHashTable<UIView *> *DKProfileStudioHeaders;
static NSMutableSet *DKProfileStudioHooks;
static char DKProfileStudioSessionKey, DKProfileStudioVisualKey, DKProfileStudioGlassKey;
static BOOL DKProfileStudioApplying;
@class DKProfileStudioSession;

static NSUserDefaults *DKProfileStudioPreferences(void) {
    static NSUserDefaults *preferences; static dispatch_once_t once;
    dispatch_once(&once, ^{ preferences = [[NSUserDefaults alloc] initWithSuiteName:@"com.dy778.profileStudio"]; }); return preferences;
}
NSDictionary *DKProfileStudioConfig(void) {
    NSString *account = DY778CurrentAccountID();
    NSDictionary *all = [DKProfileStudioPreferences() dictionaryForKey:@"accounts"];
    NSDictionary *saved = [all[account] isKindOfClass:NSDictionary.class] ? all[account] : @{};
    NSMutableDictionary *config = [@{@"enabled":@NO, @"glassStats":@YES, @"glassTabs":@YES, @"centerInfo":@YES, @"glassStyle":@"clear", @"background":@""} mutableCopy];
    [config addEntriesFromDictionary:saved]; return config;
}
BOOL DKProfileStudioSaveConfig(NSDictionary *config) {
    if (!NSThread.isMainThread || !DY778CurrentAccountID().length || ![config isKindOfClass:NSDictionary.class]) return NO;
    NSMutableDictionary *clean = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"enabled", @"glassStats", @"glassTabs", @"centerInfo"]) {
        if (![config[key] isKindOfClass:NSNumber.class]) return NO; clean[key] = @([config[key] boolValue]);
    }
    NSString *background = config[@"background"];
    id previous = DKProfileStudioConfig()[@"background"];
    if (![background isKindOfClass:NSString.class] || background.length > 2048 ||
        (background.length && (![background isAbsolutePath] ||
            (![background isEqual:previous] && ![NSFileManager.defaultManager fileExistsAtPath:background])))) return NO;
    clean[@"background"] = background;
    NSString *glassStyle = config[@"glassStyle"] ?: @"clear";
    if (![@[@"clear", @"regular"] containsObject:glassStyle]) return NO;
    clean[@"glassStyle"] = glassStyle;
    NSMutableDictionary *all = [[DKProfileStudioPreferences() dictionaryForKey:@"accounts"] mutableCopy] ?: [NSMutableDictionary dictionary];
    all[DY778CurrentAccountID()] = clean; [DKProfileStudioPreferences() setObject:all forKey:@"accounts"];
    BOOL success = [DKProfileStudioPreferences() synchronize];
    if (success) { DKProfileStudioRefresh(); [NSNotificationCenter.defaultCenter postNotificationName:DKProfileStudioChangedNotification object:nil]; }
    return success;
}
void DKProfileStudioReset(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKProfileStudioReset(); }); return; }
    [DKProfileStudioPreferences() removeObjectForKey:@"accounts"]; [DKProfileStudioPreferences() synchronize];
    DKProfileStudioRefresh(); [NSNotificationCenter.defaultCenter postNotificationName:DKProfileStudioChangedNotification object:nil];
}

static BOOL DKProfileStudioMethod(Class cls, SEL selector, const char *result, const char *arguments) {
    Method method = class_getInstanceMethod(cls, selector); if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != strlen(arguments) + 2 || strcmp(signature.methodReturnType, result)) return NO;
    for (NSUInteger i = 0; arguments[i]; i++) if ([signature getArgumentTypeAtIndex:i + 2][0] != arguments[i]) return NO;
    return YES;
}
static id DKProfileStudioObject(id object, NSString *key) {
    SEL selector = NSSelectorFromString(key);
    if (!object || !DKProfileStudioMethod(object_getClass(object), selector, "@", "")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, selector); } @catch (__unused NSException *error) { return nil; }
}
@interface DKProfileStudioVisual : NSObject
@property(nonatomic, strong) UIColor *background;
@property(nonatomic, strong) UIColor *text;
@property(nonatomic, strong) NSAttributedString *attributed;
@property(nonatomic, strong) NSAttributedString *appliedAttributed;
@property(nonatomic) BOOL backgroundChanged, textChanged, transformChanged;
@property(nonatomic) BOOL alphaChanged;
@property(nonatomic) CGFloat alpha;
@property(nonatomic) CGAffineTransform transform, appliedTransform;
@property(nonatomic, strong) UIColor *shadow;
@property(nonatomic) CGSize shadowOffset;
@end
@implementation DKProfileStudioVisual @end

static DKProfileStudioVisual *DKProfileStudioVisualFor(UIView *view) {
    DKProfileStudioVisual *state = objc_getAssociatedObject(view, &DKProfileStudioVisualKey);
    if (!state) { state = [DKProfileStudioVisual new]; objc_setAssociatedObject(view, &DKProfileStudioVisualKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    return state;
}
static void DKProfileStudioClear(UIView *view) {
    if (!view) return; DKProfileStudioVisual *state = DKProfileStudioVisualFor(view);
    if (!state.backgroundChanged || ![view.backgroundColor isEqual:UIColor.clearColor]) state.background = view.backgroundColor;
    state.backgroundChanged = YES; if (![view.backgroundColor isEqual:UIColor.clearColor]) view.backgroundColor = UIColor.clearColor;
}
static void DKProfileStudioInk(UILabel *label) {
    DKProfileStudioVisual *state = DKProfileStudioVisualFor(label);
    if (!state.textChanged || ![label.textColor isEqual:UIColor.whiteColor]) state.text = label.textColor;
    if (label.attributedText && ![label.attributedText isEqual:state.appliedAttributed]) state.attributed = label.attributedText;
    if (!state.textChanged) { state.shadow = label.shadowColor; state.shadowOffset = label.shadowOffset; }
    state.textChanged = YES; label.textColor = UIColor.whiteColor;
    label.shadowColor = [UIColor colorWithWhite:0 alpha:.32]; label.shadowOffset = CGSizeMake(0, 1);
    if (label.attributedText.length) {
        NSMutableAttributedString *text = [label.attributedText mutableCopy];
        [text addAttribute:NSForegroundColorAttributeName value:UIColor.whiteColor range:NSMakeRange(0, text.length)];
        state.appliedAttributed = text; if (![label.attributedText isEqual:text]) label.attributedText = text;
    }
}
static void DKProfileStudioHideBackdrop(UIView *view, DKProfileStudioSession *session);
static void DKProfileStudioRestoreTransform(UIView *view) {
    DKProfileStudioVisual *state = objc_getAssociatedObject(view, &DKProfileStudioVisualKey);
    if (state.transformChanged && CGAffineTransformEqualToTransform(view.transform, state.appliedTransform)) view.transform = state.transform;
    state.transformChanged = NO;
}
static void DKProfileStudioRestore(UIView *view) {
    DKProfileStudioVisual *state = objc_getAssociatedObject(view, &DKProfileStudioVisualKey); if (!state) return;
    if (state.backgroundChanged && [view.backgroundColor isEqual:UIColor.clearColor]) view.backgroundColor = state.background;
    if (state.textChanged && [view isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)view;
        if ([label.textColor isEqual:UIColor.whiteColor]) label.textColor = state.text;
        if (state.appliedAttributed && [label.attributedText isEqual:state.appliedAttributed]) label.attributedText = state.attributed;
        if ([label.shadowColor isEqual:[UIColor colorWithWhite:0 alpha:.32]] && CGSizeEqualToSize(label.shadowOffset, CGSizeMake(0, 1))) {
            label.shadowColor = state.shadow; label.shadowOffset = state.shadowOffset;
        }
    }
    if (state.transformChanged && CGAffineTransformEqualToTransform(view.transform, state.appliedTransform)) view.transform = state.transform;
    if (state.alphaChanged && view.alpha == 0) view.alpha = state.alpha;
    objc_setAssociatedObject(view, &DKProfileStudioVisualKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static NSArray<UIView *> *DKProfileStudioSubtree(UIView *root, NSUInteger limit) {
    if (!root) return @[]; NSMutableArray *list = [NSMutableArray arrayWithObject:root];
    for (NSUInteger index = 0; index < list.count && list.count < limit; index++) {
        UIView *view = list[index];
        if ([view isKindOfClass:UIVisualEffectView.class] || [view isKindOfClass:DKInsGlassView.class] || [view isKindOfClass:DKMessageStudioGlassView.class]) continue;
        for (UIView *child in view.subviews) { if (list.count >= limit) break; [list addObject:child]; }
    }
    return list;
}
static BOOL DKProfileStudioCanvas(UIView *view) {
    // Custom profile containers also paint the large rounded black sheet. Keep
    // image content, text fields, controls and our material above the page image.
    return ![view isKindOfClass:UIControl.class] && ![view isKindOfClass:UIImageView.class] &&
        ![view isKindOfClass:UILabel.class] && ![view isKindOfClass:UITextView.class] &&
        ![view isKindOfClass:UIVisualEffectView.class] && ![view isKindOfClass:DKInsGlassView.class] &&
        ![view isKindOfClass:DKMessageStudioGlassView.class];
}
static NSArray<UIView *> *DKProfileStudioBackgroundTree(UIView *root) {
    NSMutableArray<UIView *> *views = [NSMutableArray array]; if (root) [views addObject:root];
    Class workCell = NSClassFromString(@"AWEUserWorkCollectionViewComponentCell");
    for (NSUInteger i = 0; i < views.count && views.count < 1600; i++) {
        UIView *view = views[i];
        if ((workCell && [view isKindOfClass:workCell]) || [view isKindOfClass:UIImageView.class] ||
            [view isKindOfClass:UIVisualEffectView.class] || [view isKindOfClass:DKInsGlassView.class] ||
            [view isKindOfClass:DKMessageStudioGlassView.class]) continue;
        for (UIView *child in view.subviews) { if (views.count == 1600) break; [views addObject:child]; }
    }
    return views;
}
static CGRect DKProfileStudioStatisticsBounds(UIView *target) {
    CGRect bounds = target.bounds;
    if (!target || CGRectIsEmpty(bounds) || !isfinite(bounds.origin.x) || !isfinite(bounds.origin.y) ||
        !isfinite(bounds.size.width) || !isfinite(bounds.size.height)) return CGRectZero;
    CGRect content = bounds;
    // Native statistics labels can extend beyond their layout cell, especially
    // at larger text sizes. Enclose their real ink without moving the controls.
    for (UIView *view in DKProfileStudioSubtree(target, 120)) {
        if (![view isKindOfClass:UILabel.class]) continue;
        UILabel *label = (UILabel *)view;
        if (!label.text.length && !label.attributedText.length) continue;
        BOOL visible = YES;
        for (UIView *node = label; node; node = node.superview) {
            if (node.hidden || node.alpha <= .01) { visible = NO; break; }
            if (node == target) break;
        }
        if (!visible) continue;
        CGRect rect = [label convertRect:label.bounds toView:target];
        if (CGRectIsEmpty(rect) || !isfinite(rect.origin.x) || !isfinite(rect.origin.y) ||
            !isfinite(rect.size.width) || !isfinite(rect.size.height) ||
            CGRectGetMinX(rect) < CGRectGetMinX(bounds) - 12 || CGRectGetMaxX(rect) > CGRectGetMaxX(bounds) + 12 ||
            CGRectGetMinY(rect) < CGRectGetMinY(bounds) - 80 || CGRectGetMaxY(rect) > CGRectGetMaxY(bounds) + 80) continue;
        content = CGRectUnion(content, rect);
    }
    return CGRectInset(content, -2, -6);
}
static BOOL DKProfileStudioCenter(UIView *view, UIView *boundary) {
    if (!view.superview || !boundary || CGRectIsEmpty(view.bounds)) return NO;
    DKProfileStudioVisual *state = DKProfileStudioVisualFor(view);
    CGAffineTransform base = state.transformChanged && CGAffineTransformEqualToTransform(view.transform, state.appliedTransform) ? state.transform : view.transform;
    // Do not interfere with a native scale/rotation transition; a stable row may have a translation.
    if (fabs(base.a - 1) > .001 || fabs(base.d - 1) > .001 || fabs(base.b) > .001 || fabs(base.c) > .001) return NO;
    CGPoint middle = [boundary convertPoint:CGPointMake(CGRectGetMidX(boundary.bounds), 0) toView:view.superview];
    CGFloat shift = middle.x - (view.center.x + base.tx);
    if (fabs(shift) > CGRectGetWidth(boundary.bounds) * .45) return NO;
    state.transform = base; state.appliedTransform = CGAffineTransformMake(1, 0, 0, 1, base.tx + shift, base.ty);
    state.transformChanged = YES; if (!CGAffineTransformEqualToTransform(view.transform, state.appliedTransform)) view.transform = state.appliedTransform;
    return YES;
}

@interface DKProfileStudioBackdrop : UIView
@property(nonatomic, strong) UIImageView *photo;
@property(nonatomic, strong) CAGradientLayer *gradient;
@property(nonatomic, copy) NSString *path;
- (void)applyPath:(NSString *)path;
@end
@implementation DKProfileStudioBackdrop
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO; self.accessibilityElementsHidden = YES; self.clipsToBounds = YES;
        _photo = [UIImageView new]; _photo.contentMode = UIViewContentModeScaleAspectFill; [self addSubview:_photo];
        _gradient = [CAGradientLayer layer]; _gradient.colors = @[(id)[UIColor colorWithRed:.08 green:.40 blue:.66 alpha:1].CGColor,
            (id)[UIColor colorWithRed:.06 green:.24 blue:.45 alpha:1].CGColor, (id)[UIColor colorWithRed:.025 green:.11 blue:.27 alpha:1].CGColor];
        _gradient.locations = @[@0,@.48,@1]; [self.layer insertSublayer:_gradient atIndex:0];
        UIView *shade = [[UIView alloc] initWithFrame:self.bounds]; shade.tag = 74391; shade.backgroundColor = [UIColor colorWithWhite:0 alpha:.25];
        shade.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; [self addSubview:shade];
    } return self;
}
- (void)layoutSubviews { [super layoutSubviews]; self.photo.frame = self.bounds; [CATransaction begin]; [CATransaction setDisableActions:YES]; self.gradient.frame = self.bounds; [CATransaction commit]; }
- (void)applyPath:(NSString *)path {
    if ([self.path isEqual:path]) return; self.path = path; self.photo.image = nil;
    if (!path.length) return; __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSNumber *size = nil; NSURL *url = [NSURL fileURLWithPath:path]; [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        CGImageSourceRef source = size.unsignedLongLongValue <= 12 * 1024 * 1024 ? CGImageSourceCreateWithURL((__bridge CFURLRef)url,
            (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageSourceShouldCache:@NO}) : NULL;
        CGImageRef thumb = source ? CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{
            (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES, (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
            (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@1800}) : NULL;
        UIImage *image = thumb ? [UIImage imageWithCGImage:thumb] : nil; if (thumb) CGImageRelease(thumb); if (source) CFRelease(source);
        dispatch_async(dispatch_get_main_queue(), ^{ if ([weakSelf.path isEqual:path]) weakSelf.photo.image = image; });
    });
}
@end

@interface DKProfileStudioSession : NSObject
@property(nonatomic, weak) UIView *header;
@property(nonatomic, weak) UIView *root;
@property(nonatomic, copy) NSString *account;
@property(nonatomic, strong) DKProfileStudioBackdrop *backdrop;
@property(nonatomic, strong) NSHashTable<UIView *> *modified;
@property(nonatomic, strong) NSHashTable<UIView *> *glasses;
@property(nonatomic) BOOL statistics, tabs, centered;
@property(nonatomic, copy) NSDictionary *config;
@property(nonatomic, weak) UIView *statisticsTarget;
@property(nonatomic, weak) UIView *centeredAvatar;
@property(nonatomic, weak) UIView *centeredName;
@end
@implementation DKProfileStudioSession @end

static void DKProfileStudioHideBackdrop(UIView *view, DKProfileStudioSession *session) {
    if (!view || view == session.backdrop || view.userInteractionEnabled || CGRectGetWidth(view.bounds) < 180 || CGRectGetHeight(view.bounds) < 80) return;
    DKProfileStudioVisual *state = DKProfileStudioVisualFor(view);
    if (!state.alphaChanged || view.alpha != 0) state.alpha = view.alpha;
    state.alphaChanged = YES; view.alpha = 0; [session.modified addObject:view];
}

static UIView *DKProfileStudioHeaderOf(UIView *view) {
    Class cls = NSClassFromString(@"AWEProfileHeaderMyProfileView");
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview) if (cls && [ancestor isKindOfClass:cls]) return ancestor;
    return nil;
}
static UIView *DKProfileStudioRoot(UIView *header) {
    UIViewController *controller = nil;
    for (UIResponder *responder = header; responder; responder = responder.nextResponder)
        if ([responder isKindOfClass:UIViewController.class]) { controller = (UIViewController *)responder; break; }
    UIView *fallback = header, *base = nil;
    Class profileBase = NSClassFromString(@"AWEProfileBaseContainerViewController");
    Class tabs = NSClassFromString(@"AWESlidingTabbarView");
    // A generic pager/wrapper can separate the header controller from the page
    // controller. Keep walking until the navigation/tab boundary, and choose
    // the lowest verified profile scope that also owns the works tabs.
    for (UIViewController *node = controller; node; node = node.parentViewController) {
        if ([node isKindOfClass:UINavigationController.class] || [node isKindOfClass:UITabBarController.class]) break;
        UIView *view = node.viewIfLoaded;
        if (!view || ![header isDescendantOfView:view] || CGRectGetHeight(view.bounds) < CGRectGetHeight(header.bounds)) continue;
        if (profileBase && [node isKindOfClass:profileBase] && !base) base = view;
        for (UIView *child in DKProfileStudioSubtree(view, 2400))
            if (tabs && [child isKindOfClass:tabs]) return view;
        NSString *name = NSStringFromClass(node.class);
        if ([name containsString:@"Profile"] || [name containsString:@"UserHome"]) fallback = view;
    }
    return base ?: fallback;
}
static void DKProfileStudioRestoreSession(DKProfileStudioSession *session) {
    DKProfileStudioLayoutRestore(session.header);
    for (UIView *view in session.modified.allObjects) DKProfileStudioRestore(view);
    for (UIView *glass in session.glasses.allObjects) [glass removeFromSuperview];
    [session.modified removeAllObjects]; [session.glasses removeAllObjects]; [session.backdrop removeFromSuperview];
    session.statistics = session.tabs = session.centered = NO;
    session.statisticsTarget = nil;
    session.centeredAvatar = session.centeredName = nil;
}
static BOOL DKProfileStudioGlassInBounds(UIView *target, CGRect bounds, DKProfileStudioSession *session) {
    if (!target || !session) return NO;
    if (!isfinite(bounds.origin.x) || !isfinite(bounds.origin.y) ||
        !isfinite(bounds.size.width) || !isfinite(bounds.size.height) ||
        CGRectGetHeight(bounds) < 12 || CGRectGetWidth(bounds) < 24) return NO;
    CGRect frame = CGRectInset(bounds, 2, 3);
    CGFloat radius = MIN(22, MIN(CGRectGetWidth(frame), CGRectGetHeight(frame)) * .5);
    DKMessageStudioGlassView *glass = objc_getAssociatedObject(target, &DKProfileStudioGlassKey);
    if (!glass) {
        glass = [DKMessageStudioGlassView new];
        glass.flexSourceView = target;
        objc_setAssociatedObject(target, &DKProfileStudioGlassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (glass.superview != target) [target insertSubview:glass atIndex:0];
    else if (target.subviews.firstObject != glass) [target sendSubviewToBack:glass];
    if (!CGRectEqualToRect(glass.frame, frame)) glass.frame = frame;
    [glass configureDark:YES clearStyle:![session.config[@"glassStyle"] isEqual:@"regular"] cornerRadius:radius highlight:YES];
    UIView *backgroundOwner = target;
    if ([target.superview isKindOfClass:UICollectionViewCell.class] && ((UICollectionViewCell *)target.superview).contentView == target)
        backgroundOwner = target.superview;
    UIView *background = DKProfileStudioObject(backgroundOwner, @"backgroundView");
    if ([background isKindOfClass:UIView.class] && background != target && background != glass &&
        [background isDescendantOfView:backgroundOwner] && ![background isDescendantOfView:glass]) {
        DKProfileStudioVisual *saved = DKProfileStudioVisualFor(background);
        if (!saved.alphaChanged || background.alpha != 0) saved.alpha = background.alpha;
        saved.alphaChanged = YES; background.alpha = 0; [session.modified addObject:background];
    }
    [session.glasses addObject:glass];
    DKProfileStudioClear(target); [session.modified addObject:target];
    return glass.superview == target;
}
static BOOL DKProfileStudioGlass(UIView *target, DKProfileStudioSession *session) {
    return DKProfileStudioGlassInBounds(target, target.bounds, session);
}
static void DKProfileStudioApplyHeader(UIView *header) {
    if (!NSThread.isMainThread || DKProfileStudioApplying) return;
    DKProfileStudioApplying = YES;
    @try {
        DKProfileStudioSession *session = objc_getAssociatedObject(header, &DKProfileStudioSessionKey);
        NSDictionary *config = DKProfileStudioConfig(); NSString *account = DY778CurrentAccountID();
        BOOL enabled = account.length && [config[@"enabled"] boolValue] && DKLicenseIsAuthorized() && header.window;
        if (!enabled) { if (session) DKProfileStudioRestoreSession(session); return; }
        UIView *root = DKProfileStudioRoot(header);
        if (!session) {
            session = [DKProfileStudioSession new]; session.header = header;
            session.modified = [NSHashTable weakObjectsHashTable]; session.glasses = [NSHashTable weakObjectsHashTable];
            session.backdrop = [DKProfileStudioBackdrop new]; objc_setAssociatedObject(header, &DKProfileStudioSessionKey, session, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (![session.account isEqual:account] || session.root != root) DKProfileStudioRestoreSession(session);
        if (![session.config isEqual:config]) DKProfileStudioRestoreSession(session);
        session.config = config;
        UIView *previousAvatar = session.centeredAvatar, *previousName = session.centeredName;
        session.account = account; session.root = root; session.statistics = session.tabs = session.centered = NO;
        if (session.backdrop.superview != root) [root insertSubview:session.backdrop atIndex:0]; else [root sendSubviewToBack:session.backdrop];
        session.backdrop.frame = root.bounds; session.backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [session.backdrop applyPath:config[@"background"]];
        DKRuntimeLogEventThrottled(@"profile_studio", @"background_scope", @{
            @"header_class":NSStringFromClass(header.class), @"root_class":NSStringFromClass(root.class),
            @"header_height":@(CGRectGetHeight(header.bounds)), @"root_height":@(CGRectGetHeight(root.bounds)),
            @"glass_style":config[@"glassStyle"] ?: @"clear"}, 5);
        for (UIView *view = header; view; view = view.superview) {
            DKProfileStudioClear(view); [session.modified addObject:view];
            if (view == root) break;
        }
        // Only native cover/backdrop properties on this verified own-profile header may be faded.
        for (UIView *owner = header; owner; owner = owner.superview) {
            for (NSString *key in @[@"backgroundImageView", @"coverImageView", @"backgroundView"]) {
                UIView *cover = DKProfileStudioObject(owner, key);
                if ([cover isKindOfClass:UIView.class] && [cover isDescendantOfView:root] && cover != header) DKProfileStudioHideBackdrop(cover, session);
            }
            if (owner == root) break;
        }
        // The profile uses custom UIView subclasses for the body sheet and
        // collection backgrounds. Clearing only plain UIView left the lower
        // half opaque even though the full-page backdrop was already attached.
        Class workCell = NSClassFromString(@"AWEUserWorkCollectionViewComponentCell");
        for (UIView *view in DKProfileStudioBackgroundTree(root)) {
            if (view == session.backdrop || [view isDescendantOfView:session.backdrop]) continue;
            if (workCell && [view isKindOfClass:workCell]) continue;
            if (DKProfileStudioCanvas(view)) { DKProfileStudioClear(view); [session.modified addObject:view]; }
        }
        NSArray<UIView *> *headerTree = DKProfileStudioSubtree(header, 600);
        NSMutableArray<UICollectionViewCell *> *statisticsCells = [NSMutableArray array];
        for (UIView *view in headerTree) if ([view isKindOfClass:NSClassFromString(@"AWEProfileHeaderSocialStatisticCollectionViewCellV2")]) [statisticsCells addObject:(UICollectionViewCell *)view];
        UIView *statisticsTarget = nil;
        if (statisticsCells.count == 1) statisticsTarget = statisticsCells.firstObject.contentView;
        else if (statisticsCells.count > 1 && statisticsCells.count <= 4) {
            UIView *parent = statisticsCells.firstObject.superview;
            BOOL common = [parent isKindOfClass:UICollectionView.class] && CGRectGetHeight(parent.bounds) <= 160 && CGRectGetHeight(parent.bounds) >= 32;
            for (UIView *cell in statisticsCells) if (cell.superview != parent) common = NO;
            if (common) for (UICollectionViewCell *cell in ((UICollectionView *)parent).visibleCells)
                if (![cell isKindOfClass:NSClassFromString(@"AWEProfileHeaderSocialStatisticCollectionViewCellV2")]) common = NO;
            if (common) statisticsTarget = parent;
        }
        if (session.statisticsTarget && session.statisticsTarget != statisticsTarget) {
            UIView *glass = objc_getAssociatedObject(session.statisticsTarget, &DKProfileStudioGlassKey); [glass removeFromSuperview];
        }
        session.statisticsTarget = statisticsTarget;
        for (UIView *view in headerTree) {
            if (view == session.backdrop || [view isDescendantOfView:session.backdrop]) continue;
            if ([view isKindOfClass:UILabel.class]) { DKProfileStudioInk((UILabel *)view); [session.modified addObject:view]; }
            if (DKProfileStudioCanvas(view)) { DKProfileStudioClear(view); [session.modified addObject:view]; }
        }
        if ([config[@"glassStats"] boolValue] && statisticsTarget)
            session.statistics = DKProfileStudioGlassInBounds(statisticsTarget, DKProfileStudioStatisticsBounds(statisticsTarget), session);
        if ([config[@"glassStats"] boolValue]) for (UIView *view in headerTree)
            if ([view isKindOfClass:NSClassFromString(@"AWEProfileHeaderHomeShortcutCell")]) {
                UIView *target = ((UICollectionViewCell *)view).contentView;
                DKProfileStudioGlass(target, session);
                for (UIView *child in DKProfileStudioSubtree(target, 40)) if ([child isKindOfClass:UIControl.class]) {
                    DKProfileStudioClear(child); [session.modified addObject:child];
                }
            }
        // The full native tab strip gets one material. Its buttons, selection
        // indicator, horizontal scrolling and callbacks remain in place.
        if ([config[@"glassTabs"] boolValue]) {
            NSArray *containers = DKProfileStudioTabContainers(root), *buttons = DKProfileStudioTabTargets(root);
            for (UIView *view in containers) {
                session.tabs |= DKProfileStudioGlass(view, session);
                for (UIView *child in DKProfileStudioSubtree(view, 120)) {
                    if (DKProfileStudioCanvas(child)) { DKProfileStudioClear(child); [session.modified addObject:child]; }
                    if ([child isKindOfClass:UILabel.class]) { DKProfileStudioInk((UILabel *)child); [session.modified addObject:child]; }
                }
            }
            for (UIView *button in buttons) { DKProfileStudioClear(button); [session.modified addObject:button]; }
            DKRuntimeLogEventThrottled(@"profile_studio", @"tab_material", @{
                @"container_count":@(containers.count), @"item_count":@(buttons.count), @"glass_applied":@(session.tabs)}, 5);
        }
        for (UIView *target in DKProfileStudioChromeTargets(root)) {
            DKProfileStudioGlass(target, session);
            for (UIView *child in DKProfileStudioSubtree(target, 60)) {
                if ([child isKindOfClass:UILabel.class]) { DKProfileStudioInk((UILabel *)child); [session.modified addObject:child]; }
                if (DKProfileStudioCanvas(child) || [child isKindOfClass:UIControl.class]) {
                    DKProfileStudioClear(child); [session.modified addObject:child];
                }
            }
        }
        BOOL arranged = DKProfileStudioLayoutApply(header, [config[@"centerInfo"] boolValue]);
        if (arranged) {
            session.centered = YES; session.centeredAvatar = session.centeredName = nil;
        } else if ([config[@"centerInfo"] boolValue]) {
            // Only explicit native avatar/name getters with non-overlapping rows can move.
            UIView *avatar = DKProfileStudioObject(header, @"avatarView"), *name = DKProfileStudioObject(header, @"nameLabel");
            if ([avatar isKindOfClass:UIView.class] && [name isKindOfClass:UIView.class] &&
                [avatar isDescendantOfView:header] && [name isDescendantOfView:header]) {
                CGRect a = [avatar convertRect:avatar.bounds toView:header], n = [name convertRect:name.bounds toView:header];
                if (CGRectGetMinY(n) >= CGRectGetMaxY(a) - 2) {
                    BOOL movedAvatar = DKProfileStudioCenter(avatar, header), movedName = DKProfileStudioCenter(name, header);
                    [session.modified addObject:avatar]; [session.modified addObject:name]; session.centered = movedAvatar && movedName;
                    if (session.centered) { session.centeredAvatar = avatar; session.centeredName = name; }
                    else { DKProfileStudioRestoreTransform(avatar); DKProfileStudioRestoreTransform(name); }
                }
            }
        }
        if (!session.centered || session.centeredAvatar != previousAvatar) DKProfileStudioRestoreTransform(previousAvatar);
        if (!session.centered || session.centeredName != previousName) DKProfileStudioRestoreTransform(previousName);
        if (!session.centered) session.centeredAvatar = session.centeredName = nil;
    } @finally { DKProfileStudioApplying = NO; }
}
void DKProfileStudioRefresh(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKProfileStudioRefresh(); }); return; }
    for (UIView *header in DKProfileStudioHeaders.allObjects) DKProfileStudioApplyHeader(header);
}
NSString *DKProfileStudioStatus(void) {
    if (!DKLicenseIsAuthorized()) return @"授权未生效 · 个人主页装扮未加载";
    NSString *account = DY778CurrentAccountID();
    if (!account.length) return @"请先登录抖音账号";
    if (!DKProfileStudioHeaders.count) return DKProfileStudioHooks.count ? @"等待打开自己的主页以识别原生布局" : @"当前抖音版本尚未识别到个人主页入口";
    for (UIView *header in DKProfileStudioHeaders.allObjects) if (header.window) {
        DKProfileStudioSession *session = objc_getAssociatedObject(header, &DKProfileStudioSessionKey);
        if (![DKProfileStudioConfig()[@"enabled"] boolValue]) return @"已识别自己的主页 · 装扮关闭";
        BOOL mounted = session && [session.account isEqual:account] && session.root.window == header.window &&
            session.backdrop.superview == session.root && [header isDescendantOfView:session.root] &&
            !session.backdrop.hidden && session.backdrop.alpha > .01 && !CGRectIsEmpty(session.backdrop.bounds);
        DKRuntimeLogEventThrottled(@"profile_studio", @"material_status", @{@"header_class": NSStringFromClass(header.class),
            @"root_class": session.root ? NSStringFromClass(session.root.class) : @"", @"background_mounted": @(mounted),
            @"statistics_glass": @(session.statistics), @"tabs_glass": @(session.tabs), @"centered": @(session.centered)}, 2);
        if (!mounted) return @"已识别自己的主页 · 等待装扮完成挂载";
        NSString *layout = session.centered ? @"资料居中" : [DKProfileStudioConfig()[@"centerInfo"] boolValue]
            ? DKProfileStudioLayoutStatus(header) : @"原生资料布局";
        return [NSString stringWithFormat:@"背景已挂载 · 数据栏%@ · 作品标签%@ · %@", session.statistics ? @"玻璃" : @"保持原生",
            session.tabs ? @"玻璃" : @"保持原生", layout];
    }
    return @"已识别个人主页，等待返回该页面";
}
static void DKProfileStudioTrack(UIView *view, BOOL header) {
    if (!NSThread.isMainThread) return;
    if (header) {
        if (!DKProfileStudioHeaders) DKProfileStudioHeaders = [NSHashTable weakObjectsHashTable]; [DKProfileStudioHeaders addObject:view];
        DKProfileStudioApplyHeader(view);
    } else {
        UIView *owner = DKProfileStudioHeaderOf(view);
        if (owner) DKProfileStudioApplyHeader(owner);
        else if ([view isKindOfClass:NSClassFromString(@"AWESlidingTabbarView")]) {
            UIView *root = nil; for (UIView *header in DKProfileStudioHeaders.allObjects) {
                DKProfileStudioSession *session = objc_getAssociatedObject(header, &DKProfileStudioSessionKey);
                if (session.root && [view isDescendantOfView:session.root]) { root = session.root; break; }
            }
            if (root) DKProfileStudioRefresh();
        }
    }
}
static void DKProfileStudioHook(NSString *name, NSString *methodName, BOOL header) {
    Class cls = NSClassFromString(name); SEL selector = NSSelectorFromString(methodName);
    NSString *key = [name stringByAppendingString:methodName];
    if (!cls || ![cls isSubclassOfClass:UIView.class] || [DKProfileStudioHooks containsObject:key] || !DKProfileStudioMethod(cls, selector, "v", "")) return;
    Method method = class_getInstanceMethod(cls, selector); IMP original = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^(UIView *view) { ((void (*)(id, SEL))original)(view, selector); DKProfileStudioTrack(view, header); });
    class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method)); [DKProfileStudioHooks addObject:key];
}
void DKProfileStudioInstall(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKProfileStudioInstall(); }); return; }
    if (!DKProfileStudioHooks) DKProfileStudioHooks = [NSMutableSet set];
    for (NSString *name in @[@"AWEProfileHeaderMyProfileView", @"AWEProfileHeaderSocialStatisticCollectionViewCellV2", @"AWEProfileHeaderNameAreaSectionCell_New", @"AWESlidingTabbarView"])
        for (NSString *method in @[@"layoutSubviews", @"didMoveToWindow"]) DKProfileStudioHook(name, method, [name isEqualToString:@"AWEProfileHeaderMyProfileView"]);
    Class pageClass = NSClassFromString(@"AWEProfileBaseContainerViewController");
    SEL pageLayout = @selector(viewDidLayoutSubviews);
    NSString *pageHook = @"AWEProfileBaseContainerViewController.viewDidLayoutSubviews";
    if (pageClass && ![DKProfileStudioHooks containsObject:pageHook] && DKProfileStudioMethod(pageClass,pageLayout,"v","")) {
        Method method = class_getInstanceMethod(pageClass,pageLayout); IMP original = method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^(UIViewController *owner) {
            ((void (*)(id,SEL))original)(owner,pageLayout);
            if (!DKProfileStudioApplying && owner.viewIfLoaded.window) DKProfileStudioRefresh();
        });
        class_replaceMethod(pageClass,pageLayout,replacement,method_getTypeEncoding(method)); [DKProfileStudioHooks addObject:pageHook];
    }
    DKProfileStudioRefresh();
}
__attribute__((constructor)) static void DKProfileStudioStart(void) {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        DKProfileStudioInstall();
        for (NSNumber *delay in @[@1,@3,@10]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ DKProfileStudioInstall(); });
        for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification, DKLicenseChangedNotification, DY778PreferencesChangedNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DKProfileStudioInstall(); }];
    });
}

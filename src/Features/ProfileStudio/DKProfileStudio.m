#import "DKProfileStudio.h"
#import "DKProfileStudioChrome.h"
#import "DKProfileStudioIdentityView.h"
#import "DKProfileStudioSnapshot.h"
#import "DKProfileStudioPillBar.h"
#import "DKDySkinTheme.h"
#import "DKProfileStudioLayout.h"
#import "DKProfileStudioScope.h"
#import "DKProfileStudioWorksLayout.h"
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
static char DKProfileStudioSessionKey, DKProfileStudioVisualKey, DKProfileStudioGlassKey, DKProfileStudioQueuedKey;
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
    NSMutableDictionary *config = [@{@"enabled":@NO, @"glassStats":@YES, @"glassTabs":@YES, @"centerInfo":@YES, @"glassStyle":@"clear", @"appearance":@"pearl", @"background":@""} mutableCopy];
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
    NSString *appearance = config[@"appearance"] ?: @"pearl";
    if (![@[@"pearl", @"ocean"] containsObject:appearance]) return NO;
    clean[@"appearance"] = appearance;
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
@property(nonatomic, weak) DKProfileStudioSession *owner;
@property(nonatomic, strong) UIColor *background;
@property(nonatomic, strong) UIColor *text;
@property(nonatomic, strong) UIColor *appliedText, *tint, *appliedTint;
@property(nonatomic, copy) NSDictionary<NSNumber *, UIColor *> *buttonColors;
@property(nonatomic, strong) NSAttributedString *attributed;
@property(nonatomic, strong) NSAttributedString *appliedAttributed;
@property(nonatomic) BOOL backgroundChanged, textChanged, transformChanged;
@property(nonatomic) BOOL tintChanged, cornersChanged;
@property(nonatomic) CGFloat cornerRadius, appliedCornerRadius;
@property(nonatomic) BOOL clips;
@property(nonatomic, copy) CALayerCornerCurve cornerCurve;
@property(nonatomic) BOOL alphaChanged;
@property(nonatomic) CGFloat alpha;
@property(nonatomic) CGAffineTransform transform, appliedTransform;
@property(nonatomic, strong) UIColor *shadow;
@property(nonatomic, strong) UIColor *appliedShadow;
@property(nonatomic) CGSize shadowOffset;
@end
@implementation DKProfileStudioVisual @end

static void DKProfileStudioRestore(UIView *view);
static DKProfileStudioVisual *DKProfileStudioVisualFor(UIView *view, DKProfileStudioSession *owner) {
    DKProfileStudioVisual *state = objc_getAssociatedObject(view, &DKProfileStudioVisualKey);
    if (state && state.owner != owner) {
        // A native item may be reused by a second live profile session before
        // the first one receives its disappear callback. Release the first
        // appearance before capturing a new baseline; its later restore must
        // never overwrite the new session's colors or transform.
        // A destination session may have glass disabled. Remove the previous
        // owner's material now; a requested new material is attached below.
        UIView *glass = objc_getAssociatedObject(view, &DKProfileStudioGlassKey); [glass removeFromSuperview];
        DKProfileStudioRestore(view); state = nil;
    }
    if (!state) { state = [DKProfileStudioVisual new]; objc_setAssociatedObject(view, &DKProfileStudioVisualKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    state.owner = owner;
    return state;
}
static BOOL DKProfileStudioOwnedBy(UIView *view, DKProfileStudioSession *owner) {
    DKProfileStudioVisual *state = objc_getAssociatedObject(view, &DKProfileStudioVisualKey);
    return state && state.owner == owner;
}
static void DKProfileStudioClear(UIView *view, DKProfileStudioSession *owner) {
    if (!view || !view.backgroundColor || [view.backgroundColor isEqual:UIColor.clearColor]) return;
    DKProfileStudioVisual *state = DKProfileStudioVisualFor(view, owner);
    state.background = view.backgroundColor;
    state.backgroundChanged = YES; view.backgroundColor = UIColor.clearColor;
}
static UIColor *DKProfileStudioForeground(BOOL pearl) {
    return pearl ? [UIColor colorWithRed:.12 green:.14 blue:.18 alpha:1] : UIColor.whiteColor;
}
static void DKProfileStudioInk(UILabel *label, BOOL pearl, DKProfileStudioSession *owner) {
    DKProfileStudioVisual *state = DKProfileStudioVisualFor(label, owner);
    UIColor *ink = DKProfileStudioForeground(pearl);
    if (state.textChanged && [state.appliedText isEqual:ink] && [label.textColor isEqual:ink] &&
        (label.attributedText == state.appliedAttributed || [label.attributedText isEqual:state.appliedAttributed]) &&
        (label.shadowColor == state.appliedShadow || [label.shadowColor isEqual:state.appliedShadow])) return;
    if (!state.textChanged || ![label.textColor isEqual:state.appliedText]) state.text = label.textColor;
    if (label.attributedText && ![label.attributedText isEqual:state.appliedAttributed]) state.attributed = label.attributedText;
    if (!state.textChanged) { state.shadow = label.shadowColor; state.shadowOffset = label.shadowOffset; }
    state.textChanged = YES; state.appliedText = ink; label.textColor = ink;
    state.appliedShadow = pearl ? nil : [UIColor colorWithWhite:0 alpha:.32];
    label.shadowColor = state.appliedShadow; label.shadowOffset = CGSizeMake(0, 1);
    if (label.attributedText.length) {
        NSMutableAttributedString *text = [label.attributedText mutableCopy];
        [text addAttribute:NSForegroundColorAttributeName value:ink range:NSMakeRange(0, text.length)];
        state.appliedAttributed = text; if (![label.attributedText isEqual:text]) label.attributedText = text;
    }
}
static void DKProfileStudioControlInk(UIView *view, BOOL pearl, DKProfileStudioSession *owner) {
    // Template icons follow tint; photographs and raster artwork keep their pixels.
    if (![view isKindOfClass:UIControl.class] && !([view isKindOfClass:UIImageView.class] &&
        ((UIImageView *)view).image.renderingMode == UIImageRenderingModeAlwaysTemplate)) return;
    DKProfileStudioVisual *state = DKProfileStudioVisualFor(view, owner);
    UIColor *ink = DKProfileStudioForeground(pearl);
    if (!state.tintChanged || ![view.tintColor isEqual:state.appliedTint]) state.tint = view.tintColor;
    state.tintChanged = YES; state.appliedTint = ink;
    if (![view.tintColor isEqual:ink]) view.tintColor = ink;
    if ([view isKindOfClass:UIButton.class]) {
        UIButton *button = (id)view;
        NSMutableDictionary *colors = [state.buttonColors mutableCopy] ?: [NSMutableDictionary dictionary];
        for (NSNumber *number in @[@(UIControlStateNormal), @(UIControlStateSelected), @(UIControlStateHighlighted)]) {
            UIControlState controlState = number.unsignedIntegerValue;
            UIColor *color = [button titleColorForState:controlState];
            if (!colors[number] || ![color isEqual:state.appliedText]) colors[number] = color ?: (id)NSNull.null;
        }
        for (NSNumber *number in colors) if (![[button titleColorForState:number.unsignedIntegerValue] isEqual:ink])
            [button setTitleColor:ink forState:number.unsignedIntegerValue];
        state.buttonColors = colors; state.appliedText = ink;
    }
}
static void DKProfileStudioRoundCover(UIView *view, DKProfileStudioSession *owner) {
    CGFloat radius = MIN(16, CGRectGetWidth(view.bounds) * .11);
    if (radius < 4) return;
    DKProfileStudioVisual *state = DKProfileStudioVisualFor(view, owner);
    if (state.cornersChanged && view.layer.cornerRadius == radius && view.clipsToBounds &&
        [view.layer.cornerCurve isEqual:kCACornerCurveContinuous]) return;
    if (!state.cornersChanged || view.layer.cornerRadius != state.appliedCornerRadius) {
        state.cornerRadius = view.layer.cornerRadius; state.cornerCurve = view.layer.cornerCurve; state.clips = view.clipsToBounds;
    }
    state.cornersChanged = YES; state.appliedCornerRadius = radius;
    view.layer.cornerRadius = radius; view.layer.cornerCurve = kCACornerCurveContinuous; view.clipsToBounds = YES;
}
static void DKProfileStudioHideBackdrop(UIView *view, DKProfileStudioSession *session);
static void DKProfileStudioRestoreTransform(UIView *view, DKProfileStudioSession *owner) {
    DKProfileStudioVisual *state = objc_getAssociatedObject(view, &DKProfileStudioVisualKey);
    if (!state || state.owner != owner) return;
    if (state.transformChanged && CGAffineTransformEqualToTransform(view.transform, state.appliedTransform)) view.transform = state.transform;
    state.transformChanged = NO;
}
static void DKProfileStudioRestore(UIView *view) {
    DKProfileStudioVisual *state = objc_getAssociatedObject(view, &DKProfileStudioVisualKey); if (!state) return;
    if (state.backgroundChanged && [view.backgroundColor isEqual:UIColor.clearColor]) view.backgroundColor = state.background;
    if (state.textChanged && [view isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)view;
        if ([label.textColor isEqual:state.appliedText]) label.textColor = state.text;
        if (state.appliedAttributed && [label.attributedText isEqual:state.appliedAttributed]) label.attributedText = state.attributed;
        if ((label.shadowColor == state.appliedShadow || [label.shadowColor isEqual:state.appliedShadow]) && CGSizeEqualToSize(label.shadowOffset, CGSizeMake(0, 1))) {
            label.shadowColor = state.shadow; label.shadowOffset = state.shadowOffset;
        }
    }
    if (state.tintChanged && [view.tintColor isEqual:state.appliedTint]) view.tintColor = state.tint;
    if (state.buttonColors && [view isKindOfClass:UIButton.class]) {
        UIButton *button = (id)view;
        for (NSNumber *number in state.buttonColors) if ([[button titleColorForState:number.unsignedIntegerValue] isEqual:state.appliedText]) {
            id color = state.buttonColors[number]; [button setTitleColor:color == NSNull.null ? nil : color forState:number.unsignedIntegerValue];
        }
    }
    if (state.cornersChanged && view.layer.cornerRadius == state.appliedCornerRadius) {
        view.layer.cornerRadius = state.cornerRadius;
        if ([view.layer.cornerCurve isEqual:kCACornerCurveContinuous]) view.layer.cornerCurve = state.cornerCurve;
        if (view.clipsToBounds) view.clipsToBounds = state.clips;
    }
    if (state.transformChanged && CGAffineTransformEqualToTransform(view.transform, state.appliedTransform)) view.transform = state.transform;
    if (state.alphaChanged && view.alpha == 0) view.alpha = state.alpha;
    objc_setAssociatedObject(view, &DKProfileStudioVisualKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static NSArray<UIView *> *DKProfileStudioSubtree(UIView *root, NSUInteger limit) {
    if (!root) return @[]; NSMutableArray *list = [NSMutableArray arrayWithObject:root];
    for (NSUInteger index = 0; index < list.count && list.count < limit; index++) {
        UIView *view = list[index];
        if ([view isKindOfClass:UIVisualEffectView.class] || [view isKindOfClass:DKInsGlassView.class] ||
            [view isKindOfClass:DKMessageStudioGlassView.class] || [view isKindOfClass:DKProfileStudioIdentityView.class]) continue;
        for (UIView *child in view.subviews) { if (list.count >= limit) break; if (DKProfileStudioCanDescend(root, child)) [list addObject:child]; }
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
static NSArray<UIView *> *DKProfileStudioBackgroundTree(UIView *root, UIView *backdrop) {
    NSMutableArray<UIView *> *views = [NSMutableArray array]; if (root) [views addObject:root];
    Class workCell = NSClassFromString(@"AWEUserWorkCollectionViewComponentCell");
    for (NSUInteger i = 0; i < views.count && views.count < 1600; i++) {
        UIView *view = views[i];
        if ((workCell && [view isKindOfClass:workCell]) || [view isKindOfClass:UIImageView.class] || [view isKindOfClass:UILabel.class] ||
            [view isKindOfClass:UIVisualEffectView.class] || [view isKindOfClass:DKInsGlassView.class] ||
            [view isKindOfClass:DKMessageStudioGlassView.class]) continue;
        for (UIView *child in view.subviews) {
            if (views.count == 1600) break;
            if (child != backdrop && ![child isKindOfClass:DKProfileStudioIdentityView.class] &&
                DKProfileStudioCanDescend(root, child)) [views addObject:child];
        }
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
static BOOL DKProfileStudioCenter(UIView *view, UIView *boundary, DKProfileStudioSession *owner) {
    if (!view.superview || !boundary || CGRectIsEmpty(view.bounds)) return NO;
    DKProfileStudioVisual *state = DKProfileStudioVisualFor(view, owner);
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
@property(nonatomic, strong) CAGradientLayer *folds, *glow;
@property(nonatomic, copy) NSString *path;
@property(nonatomic) BOOL pearl;
- (void)applyAppearance:(BOOL)pearl;
- (void)applyPath:(NSString *)path;
@end
@implementation DKProfileStudioBackdrop
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO; self.accessibilityElementsHidden = YES; self.clipsToBounds = YES;
        _photo = [UIImageView new]; _photo.contentMode = UIViewContentModeScaleAspectFill; [self addSubview:_photo];
        _gradient = [CAGradientLayer layer];
        _gradient.locations = @[@0,@.48,@1]; [self.layer insertSublayer:_gradient atIndex:0];
        _folds = [CAGradientLayer layer]; _folds.startPoint = CGPointMake(0, .5); _folds.endPoint = CGPointMake(1, .5);
        NSMutableArray *colors = [NSMutableArray array];
        for (NSUInteger i = 0; i < 37; i++) [colors addObject:(id)[UIColor colorWithWhite:i % 3 == 0 ? .55 : 1 alpha:i % 3 == 0 ? .07 : .12].CGColor];
        _folds.colors = colors; [self.layer insertSublayer:_folds above:_gradient];
        _glow = [CAGradientLayer layer]; _glow.type = kCAGradientLayerRadial;
        _glow.colors = @[(id)[UIColor colorWithWhite:1 alpha:.86].CGColor, (id)[UIColor colorWithWhite:1 alpha:0].CGColor];
        _glow.startPoint = CGPointMake(.5, .5); _glow.endPoint = CGPointMake(1, 1); [self.layer insertSublayer:_glow above:_folds];
        UIView *shade = [[UIView alloc] initWithFrame:self.bounds]; shade.tag = 74391;
        shade.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; [self addSubview:shade];
        [self applyAppearance:YES];
    } return self;
}
- (void)layoutSubviews {
    [super layoutSubviews]; self.photo.frame = self.bounds;
    [CATransaction begin]; [CATransaction setDisableActions:YES]; self.gradient.frame = self.folds.frame = self.bounds;
    CGFloat width = CGRectGetWidth(self.bounds), height = CGRectGetHeight(self.bounds);
    self.glow.frame = CGRectMake(width * .48, height * .17, width * .85, height * .75); [CATransaction commit];
}
- (void)applyAppearance:(BOOL)pearl {
    if (self.pearl == pearl && self.gradient.colors.count) return;
    self.pearl = pearl;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.gradient.colors = pearl ? @[(id)[UIColor colorWithRed:.83 green:.83 blue:.82 alpha:1].CGColor,
        (id)[UIColor colorWithRed:.72 green:.73 blue:.73 alpha:1].CGColor, (id)[UIColor colorWithRed:.59 green:.60 blue:.59 alpha:1].CGColor]
        : @[(id)[UIColor colorWithRed:.08 green:.40 blue:.66 alpha:1].CGColor,
        (id)[UIColor colorWithRed:.06 green:.24 blue:.45 alpha:1].CGColor, (id)[UIColor colorWithRed:.025 green:.11 blue:.27 alpha:1].CGColor];
    self.folds.hidden = self.glow.hidden = !pearl; [CATransaction commit];
    [self viewWithTag:74391].backgroundColor = pearl ? [UIColor colorWithWhite:1 alpha:.08] : [UIColor colorWithWhite:0 alpha:.25];
}
- (void)applyPath:(NSString *)path {
    if ([self.path isEqual:path]) return; self.path = path; self.photo.image = nil;
    if (!path.length) return; __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSNumber *size = nil; NSURL *url = [NSURL fileURLWithPath:path]; [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        CGImageSourceRef source = size.unsignedLongLongValue <= 12 * 1024 * 1024 ? CGImageSourceCreateWithURL((__bridge CFURLRef)url,
            (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageSourceShouldCache:@NO}) : NULL;
        CGImageRef thumb = source ? CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{
            (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES, (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
            (__bridge NSString *)kCGImageSourceShouldCacheImmediately:@YES,
            (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@1800}) : NULL;
        UIImage *image = thumb ? [UIImage imageWithCGImage:thumb] : nil; if (thumb) CGImageRelease(thumb); if (source) CFRelease(source);
        dispatch_async(dispatch_get_main_queue(), ^{ if ([weakSelf.path isEqual:path]) weakSelf.photo.image = image; });
    });
}
@end

// The profile has its own white rim and selected-tab fill. Message-page glass
// retains its existing material and colors.
@interface DKProfileStudioGlassView : DKMessageStudioGlassView
@property(nonatomic, weak) DKProfileStudioSession *owner;
@property(nonatomic, strong) UIView *selection;
@property(nonatomic, strong) NSMutableArray<UIView *> *separators;
@property(nonatomic) BOOL pearl, selected;
@property(nonatomic) BOOL styled, clearStyle;
@property(nonatomic) CGFloat styledRadius;
@property(nonatomic) NSUInteger columns;
@end
@implementation DKProfileStudioGlassView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _selection = [UIView new]; _selection.userInteractionEnabled = NO; _selection.accessibilityElementsHidden = YES;
        [self.contentView addSubview:_selection]; _separators = [NSMutableArray array];
    } return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.effectView.layer.borderWidth = self.pearl ? .8 : .5;
    self.effectView.layer.borderColor = [UIColor colorWithWhite:1 alpha:self.pearl ? .78 : .24].CGColor;
    self.selection.frame = self.contentView.bounds;
    self.selection.backgroundColor = self.selected ? [UIColor colorWithWhite:1 alpha:.96] : UIColor.clearColor;
    NSUInteger count = self.pearl && self.columns >= 2 && self.columns <= 4 ? self.columns - 1 : 0;
    while (self.separators.count > count) { [self.separators.lastObject removeFromSuperview]; [self.separators removeLastObject]; }
    while (self.separators.count < count) {
        UIView *line = [UIView new]; line.userInteractionEnabled = NO; line.accessibilityElementsHidden = YES;
        [self.contentView addSubview:line]; [self.separators addObject:line];
    }
    CGFloat width = CGRectGetWidth(self.contentView.bounds), height = CGRectGetHeight(self.contentView.bounds);
    for (NSUInteger i = 0; i < count; i++) {
        UIView *line = self.separators[i]; line.backgroundColor = [UIColor colorWithWhite:.25 alpha:.16];
        line.frame = CGRectMake(round(width * (i + 1) / self.columns), height * .27, .5, height * .46);
    }
}
@end

@interface DKProfileStudioSession : NSObject
@property(nonatomic, weak) UIView *header;
@property(nonatomic, weak) UIView *root;
@property(nonatomic, copy) NSString *account;
@property(nonatomic, strong) DKProfileStudioBackdrop *backdrop;
@property(nonatomic, strong) DKProfileStudioIdentityView *identityView;
@property(nonatomic, strong) DKProfileStudioPillBar *pillBar;
@property(nonatomic) BOOL legacyLayout;
@property(nonatomic) BOOL dySkin;
@property(nonatomic, strong) NSHashTable<UIView *> *modified;
@property(nonatomic, strong) NSHashTable<UIView *> *glasses;
@property(nonatomic) BOOL statistics, tabs, centered;
@property(nonatomic) BOOL threeColumns;
@property(nonatomic) BOOL suspended;
@property(nonatomic, copy) NSDictionary *config;
@property(nonatomic, weak) UIView *statisticsTarget;
@property(nonatomic, weak) UIView *centeredAvatar;
@property(nonatomic, weak) UIView *centeredName;
@end
@implementation DKProfileStudioSession @end

static void DKProfileStudioHideBackdrop(UIView *view, DKProfileStudioSession *session) {
    if (!view || view == session.backdrop || !DKProfileStudioSamePage(session.root, view) ||
        (view.userInteractionEnabled && ![view isKindOfClass:UIImageView.class]) ||
        CGRectGetWidth(view.bounds) < 180 || CGRectGetHeight(view.bounds) < 80 ||
        [session.header isDescendantOfView:view]) return;
    for (UIView *child in DKProfileStudioSubtree(view, 60)) {
        if (child != view && ([child isKindOfClass:UIControl.class] || [child isKindOfClass:UILabel.class] ||
            [child isKindOfClass:UIScrollView.class])) return;
    }
    DKProfileStudioVisual *state = DKProfileStudioVisualFor(view, session);
    if (!state.alphaChanged || view.alpha != 0) state.alpha = view.alpha;
    state.alphaChanged = YES; view.alpha = 0; [session.modified addObject:view];
}

// The native cover can be a sibling of the header with no exposed cover getter.
static BOOL DKProfileStudioCoverFrame(CGRect frame, CGRect page, CGRect header) {
    CGFloat width = CGRectGetWidth(page), height = CGRectGetHeight(frame);
    if (width < 200 || CGRectIsEmpty(header) || !isfinite(frame.origin.x) || !isfinite(frame.origin.y) ||
        !isfinite(frame.size.width) || !isfinite(height)) return NO;
    CGFloat top = CGRectGetMinY(page);
    return CGRectGetWidth(frame) >= width * .9 && height >= 90 &&
        CGRectGetMinX(frame) <= CGRectGetMinX(page) + width * .06 &&
        CGRectGetMaxX(frame) >= CGRectGetMaxX(page) - width * .06 &&
        CGRectGetMinY(frame) <= top + 72 && CGRectGetMaxY(frame) >= top + 90 &&
        CGRectGetMaxY(frame) <= MAX(CGRectGetMaxY(header) + 24, top + CGRectGetHeight(page) * .5);
}

static BOOL DKProfileStudioCover(UIView *view, DKProfileStudioSession *session, CGRect headerFrame) {
    if (view == session.root || view == session.backdrop || view.hidden ||
        CGRectGetWidth(view.bounds) < CGRectGetWidth(session.root.bounds) * .9 || CGRectGetHeight(view.bounds) < 90) return NO;
    if (![view isKindOfClass:UIImageView.class] && ![view isKindOfClass:UIVisualEffectView.class]) return NO;
    CGRect rect = [view convertRect:view.bounds toView:session.root];
    if (!DKProfileStudioCoverFrame(rect, session.root.bounds, headerFrame)) return NO;
    for (UIView *node = view.superview; node && node != session.root; node = node.superview) {
        if ([node isKindOfClass:UIControl.class] || [node isKindOfClass:UITableViewCell.class] ||
            [node isKindOfClass:DKMessageStudioGlassView.class] || [node isKindOfClass:DKInsGlassView.class]) return NO;
        if ([node isKindOfClass:UICollectionViewCell.class] && ![session.header isDescendantOfView:node]) return NO;
    }
    DKProfileStudioHideBackdrop(view, session);
    return view.alpha == 0;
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
    UIView *fallback = header;
    Class profileBase = NSClassFromString(@"AWEProfileBaseContainerViewController");
    Class tabs = NSClassFromString(@"AWESlidingTabbarView");
    // A generic pager/wrapper can separate the header controller from the page
    // controller. Keep walking until the navigation/tab boundary, and choose
    // the lowest verified profile scope that also owns the works tabs.
    for (UIViewController *node = controller; node; node = node.parentViewController) {
        if ([node isKindOfClass:UINavigationController.class] || [node isKindOfClass:UITabBarController.class]) break;
        UIView *view = node.viewIfLoaded;
        if (!view || ![header isDescendantOfView:view] || CGRectGetHeight(view.bounds) < CGRectGetHeight(header.bounds)) continue;
        if (profileBase && [node isKindOfClass:profileBase]) return view;
        for (UIView *child in DKProfileStudioSubtree(view, 2400))
            if (tabs && [child isKindOfClass:tabs]) return view;
        NSString *name = NSStringFromClass(node.class);
        if ([name containsString:@"Profile"] || [name containsString:@"UserHome"]) fallback = view;
    }
    return fallback;
}
static void DKProfileStudioRestoreSession(DKProfileStudioSession *session) {
    [session.identityView restore]; [session.pillBar restore]; session.legacyLayout = NO;
    DKProfileStudioWorksRestore(session.root);
    DKProfileStudioLayoutRestore(session.header);
    for (UIView *view in session.modified.allObjects) {
        if (!DKProfileStudioOwnedBy(view, session)) continue;
        DKProfileStudioRestore(view);
    }
    for (DKProfileStudioGlassView *glass in session.glasses.allObjects) if (glass.owner == session) [glass removeFromSuperview];
    [session.modified removeAllObjects]; [session.glasses removeAllObjects]; [session.backdrop removeFromSuperview];
    session.statistics = session.tabs = session.centered = session.threeColumns = NO;
    session.statisticsTarget = nil;
    session.centeredAvatar = session.centeredName = nil;
}
static void DKProfileStudioPruneSession(DKProfileStudioSession *session) {
    // Native cells/navigation items can move to another page without the old
    // header leaving its window. Remove our saved appearance at that boundary.
    for (UIView *view in session.modified.allObjects) if (!DKProfileStudioOwnedBy(view, session)) [session.modified removeObject:view];
    else if (!DKProfileStudioSamePage(session.root, view)) {
        DKProfileStudioRestore(view); [session.modified removeObject:view];
    }
    for (DKProfileStudioGlassView *glass in session.glasses.allObjects) if (glass.owner != session) [session.glasses removeObject:glass];
    else if (!DKProfileStudioSamePage(session.root, glass.superview)) {
        [glass removeFromSuperview]; [session.glasses removeObject:glass];
    }
}
static BOOL DKProfileStudioGlassInBounds(UIView *target, CGRect bounds, DKProfileStudioSession *session) {
    if (!target || !session) return NO;
    if (!isfinite(bounds.origin.x) || !isfinite(bounds.origin.y) ||
        !isfinite(bounds.size.width) || !isfinite(bounds.size.height) ||
        CGRectGetHeight(bounds) < 12 || CGRectGetWidth(bounds) < 24) return NO;
    CGRect frame = CGRectInset(bounds, 2, 3);
    DKProfileStudioVisualFor(target, session);
    BOOL pearl = ![session.config[@"appearance"] isEqual:@"ocean"];
    CGFloat radius = MIN(pearl ? CGFLOAT_MAX : 22, MIN(CGRectGetWidth(frame), CGRectGetHeight(frame)) * .5);
    DKProfileStudioGlassView *glass = objc_getAssociatedObject(target, &DKProfileStudioGlassKey);
    if (!glass) {
        glass = [DKProfileStudioGlassView new];
        glass.flexSourceView = target;
        objc_setAssociatedObject(target, &DKProfileStudioGlassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    glass.owner = session;
    if (glass.superview != target) [target insertSubview:glass atIndex:0];
    else if (target.subviews.firstObject != glass) [target sendSubviewToBack:glass];
    if (!CGRectEqualToRect(glass.frame, frame)) glass.frame = frame;
    BOOL clear = ![session.config[@"glassStyle"] isEqual:@"regular"];
    if (!glass.styled || glass.pearl != pearl || glass.clearStyle != clear || glass.styledRadius != radius) {
        glass.pearl = pearl; glass.clearStyle = clear; glass.styledRadius = radius; glass.styled = YES;
        [glass configureDark:!pearl clearStyle:clear cornerRadius:radius highlight:YES];
        if (pearl) glass.effectView.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        [glass setNeedsLayout];
    }
    UIView *backgroundOwner = target;
    if ([target.superview isKindOfClass:UICollectionViewCell.class] && ((UICollectionViewCell *)target.superview).contentView == target)
        backgroundOwner = target.superview;
    UIView *background = DKProfileStudioObject(backgroundOwner, @"backgroundView");
    if ([background isKindOfClass:UIView.class] && background != target && background != glass &&
        [background isDescendantOfView:backgroundOwner] && ![background isDescendantOfView:glass]) {
        DKProfileStudioVisual *saved = DKProfileStudioVisualFor(background, session);
        if (!saved.alphaChanged || background.alpha != 0) saved.alpha = background.alpha;
        saved.alphaChanged = YES; background.alpha = 0; [session.modified addObject:background];
    }
    [session.glasses addObject:glass];
    DKProfileStudioClear(target, session); [session.modified addObject:target];
    return glass.superview == target;
}
static BOOL DKProfileStudioGlass(UIView *target, DKProfileStudioSession *session) {
    return DKProfileStudioGlassInBounds(target, target.bounds, session);
}
static void DKProfileStudioStyleTree(UIView *target, NSUInteger limit, DKProfileStudioSession *session) {
    BOOL pearl = ![session.config[@"appearance"] isEqual:@"ocean"];
    for (UIView *child in DKProfileStudioSubtree(target, limit)) {
        if (child == session.backdrop || child == session.identityView || [child isDescendantOfView:session.backdrop]) continue;
        if ([child isKindOfClass:UIVisualEffectView.class] || [child isKindOfClass:DKInsGlassView.class] ||
            [child isKindOfClass:DKMessageStudioGlassView.class]) continue;
        if ([child isKindOfClass:UILabel.class]) DKProfileStudioInk((UILabel *)child, pearl, session);
        DKProfileStudioControlInk(child, pearl, session);
        if (DKProfileStudioCanvas(child) || [child isKindOfClass:UIControl.class]) DKProfileStudioClear(child, session);
        if (DKProfileStudioOwnedBy(child, session)) [session.modified addObject:child];
    }
}
static void DKProfileStudioHideTabIndicator(UIView *tab, DKProfileStudioSession *session) {
    for (NSString *key in @[@"indicatorView", @"selectedIndicatorView", @"underlineView", @"bottomLineView"]) {
        UIView *line = DKProfileStudioObject(tab, key);
        if (![line isKindOfClass:UIView.class] || ![line isDescendantOfView:tab] ||
            CGRectGetHeight(line.bounds) <= 0 || CGRectGetHeight(line.bounds) > 6 ||
            CGRectGetWidth(line.bounds) > CGRectGetWidth(tab.bounds) * .5) continue;
        DKProfileStudioVisual *state = DKProfileStudioVisualFor(line, session);
        if (!state.alphaChanged || line.alpha != 0) state.alpha = line.alpha;
        state.alphaChanged = YES; line.alpha = 0; [session.modified addObject:line];
    }
}
static void DKProfileStudioApplyHeader(UIView *header) {
    if (!header || !NSThread.isMainThread || DKProfileStudioApplying) return;
    objc_setAssociatedObject(header, &DKProfileStudioQueuedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DKProfileStudioApplying = YES;
    CFTimeInterval started = CACurrentMediaTime();
    @try {
        DKProfileStudioSession *session = objc_getAssociatedObject(header, &DKProfileStudioSessionKey);
        NSDictionary *config = DKProfileStudioConfig(); NSString *account = DY778CurrentAccountID();
        BOOL enabled = account.length && [config[@"enabled"] boolValue] && !session.suspended && DKLicenseIsAuthorized() && DKProfileStudioIsOwnHeader(header);
        if (!enabled) { if (session) DKProfileStudioRestoreSession(session); return; }
        UIView *root = DKProfileStudioRoot(header);
        if (!root || !DKProfileStudioSamePage(root, header)) { if (session) DKProfileStudioRestoreSession(session); return; }
        if (!session) {
            session = [DKProfileStudioSession new]; session.header = header;
            session.modified = [NSHashTable weakObjectsHashTable]; session.glasses = [NSHashTable weakObjectsHashTable];
            session.backdrop = [DKProfileStudioBackdrop new]; objc_setAssociatedObject(header, &DKProfileStudioSessionKey, session, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        BOOL dySkin = DKDySkinEnabled();
        if (session.config && (![session.account isEqual:account] || session.root != root ||
            ![session.config isEqual:config] || session.dySkin != dySkin))
            DKProfileStudioRestoreSession(session);
        session.dySkin = dySkin;
        session.config = config;
        BOOL pearl = ![config[@"appearance"] isEqual:@"ocean"];
        UIView *previousAvatar = session.centeredAvatar, *previousName = session.centeredName;
        session.account = account; session.root = root; session.statistics = session.tabs = session.centered = session.threeColumns = NO;
        DKProfileStudioPruneSession(session);
        if (session.backdrop.superview != root) [root insertSubview:session.backdrop atIndex:0];
        else if (root.subviews.firstObject != session.backdrop) [root sendSubviewToBack:session.backdrop];
        if (!CGRectEqualToRect(session.backdrop.frame, root.bounds)) session.backdrop.frame = root.bounds;
        session.backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [session.backdrop applyAppearance:pearl];
        [session.backdrop applyPath:config[@"background"]];
        DKRuntimeLogEventThrottled(@"profile_studio", @"background_scope", @{
            @"header_class":NSStringFromClass(header.class), @"root_class":NSStringFromClass(root.class),
            @"header_height":@(CGRectGetHeight(header.bounds)), @"root_height":@(CGRectGetHeight(root.bounds)),
            @"glass_style":config[@"glassStyle"] ?: @"clear"}, 5);
        for (UIView *view = header; view; view = view.superview) {
            DKProfileStudioClear(view, session); [session.modified addObject:view];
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
        // Some releases keep the native cover on the header controller rather
        // than the header view. That image used to remain over the custom wallpaper.
        for (UIResponder *responder = header.nextResponder; responder; responder = responder.nextResponder) {
            if (![responder isKindOfClass:UIViewController.class]) continue;
            UIViewController *controller = (id)responder;
            if (!controller.viewIfLoaded || ![header isDescendantOfView:controller.viewIfLoaded] ||
                ![controller.viewIfLoaded isDescendantOfView:root]) break;
            for (NSString *key in @[@"backgroundImageView", @"coverImageView"]) {
                id cover = DKProfileStudioObject(controller, key);
                if ([cover isKindOfClass:UIImageView.class]) DKProfileStudioHideBackdrop(cover, session);
            }
            if (controller.viewIfLoaded == root) break;
        }
        // The profile uses custom UIView subclasses for the body sheet and
        // collection backgrounds. Clearing only plain UIView left the lower
        // half opaque even though the full-page backdrop was already attached.
        Class workCell = NSClassFromString(@"AWEUserWorkCollectionViewComponentCell");
        NSArray<UIView *> *pageTree = DKProfileStudioBackgroundTree(root, session.backdrop);
        CGRect headerFrame = [header convertRect:header.bounds toView:root];
        NSUInteger covers = 0;
        for (UIView *view in pageTree) {
            if (workCell && [view isKindOfClass:workCell]) {
                // Styling stays with a verified native work cell; cover images,
                // play counts, photo badges and native taps stay inside it.
                if (pearl) { DKProfileStudioRoundCover(view, session); [session.modified addObject:view]; }
                continue;
            }
            if (DKProfileStudioCover(view, session, headerFrame)) { covers++; continue; }
            if (DKProfileStudioCanvas(view) && view.backgroundColor && ![view.backgroundColor isEqual:UIColor.clearColor]) {
                DKProfileStudioClear(view, session); [session.modified addObject:view];
            }
        }
        DKProfileStudioStyleTree(header, 600, session);
        __block BOOL arranged = NO, independent = NO;
        DKProfileStudioWithVerifiedHeader(header, ^{
            BOOL center = [config[@"centerInfo"] boolValue];
            DKProfileStudioSnapshot *snapshot = center && dySkin ? [DKProfileStudioSnapshot captureHeader:header] : nil;
            if (session.legacyLayout && (snapshot || !center)) {
                DKProfileStudioLayoutRestore(header);
                session.legacyLayout = NO;
                if (snapshot) snapshot = [DKProfileStudioSnapshot captureHeader:header];
            }
            if (snapshot && !session.identityView) session.identityView = [DKProfileStudioIdentityView new];
            independent = [session.identityView applySnapshot:snapshot header:header pearl:pearl
                glassStats:[config[@"glassStats"] boolValue] clearStyle:![config[@"glassStyle"] isEqual:@"regular"]];
            arranged = independent;
            // The original native layout is still available outside this theme.
            if (center && !dySkin) {
                session.legacyLayout = YES;
                arranged = DKProfileStudioLayoutApply(header, YES);
            }
            session.threeColumns = DKProfileStudioWorksApply(root, header, pearl, pageTree);
        });
        if (independent) session.statistics = [config[@"glassStats"] boolValue];
        DKRuntimeLogEventThrottled(@"profile_studio", @"identity_layout", @{
            @"independent":@(independent), @"legacy":@(session.legacyLayout), @"centered":@(arranged),
            @"height":@(CGRectGetHeight(session.identityView.bounds))}, 5);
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
        if (independent) statisticsTarget = nil;
        if (session.statisticsTarget && session.statisticsTarget != statisticsTarget) {
            DKProfileStudioGlassView *glass = objc_getAssociatedObject(session.statisticsTarget, &DKProfileStudioGlassKey);
            if (glass.owner == session) [glass removeFromSuperview];
        }
        session.statisticsTarget = statisticsTarget;
        if ([config[@"glassStats"] boolValue] && statisticsTarget) {
            session.statistics = DKProfileStudioGlassInBounds(statisticsTarget, DKProfileStudioStatisticsBounds(statisticsTarget), session);
            NSMutableSet *captions = [NSMutableSet set];
            for (UIView *view in DKProfileStudioSubtree(statisticsTarget, 120)) if ([view isKindOfClass:UILabel.class]) {
                NSString *text = ((UILabel *)view).text ?: ((UILabel *)view).attributedText.string;
                if ([@[@"获赞", @"互关", @"关注", @"粉丝"] containsObject:text ?: @""]) [captions addObject:text];
            }
            DKProfileStudioGlassView *glass = objc_getAssociatedObject(statisticsTarget, &DKProfileStudioGlassKey);
            if (glass.columns != captions.count) { glass.columns = captions.count; [glass setNeedsLayout]; }
        }
        if ([config[@"glassStats"] boolValue]) for (UIView *view in headerTree)
            if ([view isKindOfClass:NSClassFromString(@"AWEProfileHeaderHomeShortcutCell")]) {
                UIView *target = ((UICollectionViewCell *)view).contentView;
                if (independent) {
                    DKProfileStudioGlassView *glass = objc_getAssociatedObject(target, &DKProfileStudioGlassKey);
                    if (glass.owner == session) [glass removeFromSuperview];
                    continue;
                }
                DKProfileStudioGlass(target, session);
                for (UIView *child in DKProfileStudioSubtree(target, 40)) if ([child isKindOfClass:UIControl.class]) {
                    DKProfileStudioClear(child, session); [session.modified addObject:child];
                }
            }
        NSArray *containers = DKProfileStudioTabContainers(root, pageTree);
        if ([config[@"glassTabs"] boolValue]) {
            NSArray *buttons = DKProfileStudioTabTargets(root, containers);
            if (!session.pillBar) session.pillBar = [DKProfileStudioPillBar new];
            session.tabs = [session.pillBar applyRoot:root containers:containers items:buttons pearl:pearl
                clearStyle:![config[@"glassStyle"] isEqual:@"regular"]];
            for (UIView *view in containers) {
                DKProfileStudioStyleTree(view, 120, session);
                if ([session.pillBar hasSelectionInContainer:view]) DKProfileStudioHideTabIndicator(view, session);
            }
            for (UIView *button in buttons) {
                DKProfileStudioClear(button, session); [session.modified addObject:button];
            }
            DKRuntimeLogEventThrottled(@"profile_studio", @"tab_material", @{
                @"container_count":@(containers.count), @"item_count":@(buttons.count), @"glass_applied":@(session.tabs),
                @"cover_count":@(covers), @"page_views":@(pageTree.count)}, 5);
        } else [session.pillBar restore];
        for (UIView *target in DKProfileStudioChromeTargets(root, pageTree, containers)) {
            DKProfileStudioGlass(target, session);
            DKProfileStudioStyleTree(target, 60, session);
        }
        if (arranged) {
            session.centered = YES; session.centeredAvatar = session.centeredName = nil;
        } else if (!dySkin && [config[@"centerInfo"] boolValue]) {
            // Only explicit native avatar/name getters with non-overlapping rows can move.
            UIView *avatar = DKProfileStudioObject(header, @"avatarView"), *name = DKProfileStudioObject(header, @"nameLabel");
            if ([avatar isKindOfClass:UIView.class] && [name isKindOfClass:UIView.class] &&
                [avatar isDescendantOfView:header] && [name isDescendantOfView:header]) {
                CGRect a = [avatar convertRect:avatar.bounds toView:header], n = [name convertRect:name.bounds toView:header];
                if (CGRectGetMinY(n) >= CGRectGetMaxY(a) - 2) {
                    BOOL movedAvatar = DKProfileStudioCenter(avatar, header, session), movedName = DKProfileStudioCenter(name, header, session);
                    [session.modified addObject:avatar]; [session.modified addObject:name]; session.centered = movedAvatar && movedName;
                    if (session.centered) { session.centeredAvatar = avatar; session.centeredName = name; }
                    else { DKProfileStudioRestoreTransform(avatar, session); DKProfileStudioRestoreTransform(name, session); }
                }
            }
        }
        if (!session.centered || session.centeredAvatar != previousAvatar) DKProfileStudioRestoreTransform(previousAvatar, session);
        if (!session.centered || session.centeredName != previousName) DKProfileStudioRestoreTransform(previousName, session);
        if (!session.centered) session.centeredAvatar = session.centeredName = nil;
        NSTimeInterval elapsed = (CACurrentMediaTime() - started) * 1000;
        if (elapsed >= 16) DKRuntimeLogEventThrottled(@"profile_studio", @"slow_refresh", @{
            @"duration_ms":@(round(elapsed)), @"page_views":@(pageTree.count), @"centered":@(session.centered),
            @"tabs":@(session.tabs), @"columns_applied":@(session.threeColumns)}, 5);
    } @finally { DKProfileStudioApplying = NO; }
}
void DKProfileStudioQueueHeader(UIView *header) {
    if (!header || DKProfileStudioApplying || !NSThread.isMainThread) return;
    DKProfileStudioSession *session = objc_getAssociatedObject(header, &DKProfileStudioSessionKey);
    if (!header.window || session.suspended) {
        objc_setAssociatedObject(header, &DKProfileStudioQueuedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (session.backdrop.superview) DKProfileStudioRestoreSession(session);
        return;
    }
    if (objc_getAssociatedObject(header, &DKProfileStudioQueuedKey)) return;
    objc_setAssociatedObject(header, &DKProfileStudioQueuedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakHeader = header;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *target = weakHeader;
        if (target && objc_getAssociatedObject(target, &DKProfileStudioQueuedKey)) DKProfileStudioApplyHeader(target);
    });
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
    for (UIView *header in DKProfileStudioHeaders.allObjects) if (header.window && DKProfileStudioIsOwnHeader(header)) {
        DKProfileStudioSession *session = objc_getAssociatedObject(header, &DKProfileStudioSessionKey);
        if (![DKProfileStudioConfig()[@"enabled"] boolValue]) return @"已识别自己的主页 · 装扮关闭";
        BOOL mounted = session && [session.account isEqual:account] && session.root.window == header.window &&
            session.backdrop.superview == session.root && [header isDescendantOfView:session.root] &&
            !session.backdrop.hidden && session.backdrop.alpha > .01 && !CGRectIsEmpty(session.backdrop.bounds);
        DKRuntimeLogEventThrottled(@"profile_studio", @"material_status", @{@"header_class": NSStringFromClass(header.class),
            @"root_class": session.root ? NSStringFromClass(session.root.class) : @"", @"background_mounted": @(mounted),
            @"statistics_glass": @(session.statistics), @"tabs_glass": @(session.tabs), @"centered": @(session.centered)}, 2);
        if (!mounted) return @"已识别自己的主页 · 等待装扮完成挂载";
        NSString *layout = session.centered ? (session.identityView.superview ? @"居中资料卡" : @"资料居中") :
            [session.config[@"centerInfo"] boolValue] ? (session.dySkin ? @"等待完整资料，暂用原布局" :
            DKProfileStudioLayoutStatus(header)) : @"原生资料布局";
        NSString *appearance = [session.config[@"appearance"] isEqual:@"ocean"] ? @"海蓝玻璃" : @"浅灰玻璃";
        return [NSString stringWithFormat:@"%@ · 背景已挂载 · 数据栏%@ · 作品标签%@ · %@ · %@", appearance, session.statistics ? @"玻璃" : @"保持原生",
            session.tabs ? @"玻璃" : @"保持原生", layout, session.threeColumns ? @"三列作品" : @"原生作品布局"];
    }
    return @"已识别个人主页，等待返回该页面";
}
static void DKProfileStudioTrack(UIView *view, BOOL header) {
    if (!NSThread.isMainThread) return;
    if ([view isKindOfClass:NSClassFromString(@"AWEUserWorkCollectionViewComponentCell")]) {
        // Work cells lay out while scrolling. Style that one surface without
        // walking the entire header and page for every visible thumbnail.
        for (UIView *owner in DKProfileStudioHeaders.allObjects) {
            DKProfileStudioSession *session = objc_getAssociatedObject(owner, &DKProfileStudioSessionKey);
            if (!session.root || !DKProfileStudioSamePage(session.root, view)) continue;
            if (!session.suspended && DKProfileStudioIsOwnHeader(owner) && [session.account isEqual:DY778CurrentAccountID()] && [session.config[@"enabled"] boolValue] &&
                ![session.config[@"appearance"] isEqual:@"ocean"] && DKLicenseIsAuthorized()) {
                DKProfileStudioRoundCover(view, session); [session.modified addObject:view];
            } else if (DKProfileStudioOwnedBy(view, session)) DKProfileStudioRestore(view);
            return;
        }
        DKProfileStudioRestore(view); return;
    }
    if (header) {
        if (!DKProfileStudioHeaders) DKProfileStudioHeaders = [NSHashTable weakObjectsHashTable]; [DKProfileStudioHeaders addObject:view];
        DKProfileStudioQueueHeader(view);
    } else {
        UIView *owner = DKProfileStudioHeaderOf(view);
        if (owner) DKProfileStudioQueueHeader(owner);
        else {
            for (UIView *header in DKProfileStudioHeaders.allObjects) {
                DKProfileStudioSession *session = objc_getAssociatedObject(header, &DKProfileStudioSessionKey);
                if (session.root && DKProfileStudioSamePage(session.root, view)) { DKProfileStudioQueueHeader(header); break; }
            }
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
static void DKProfileStudioHookSelection(void) {
    Class cls = NSClassFromString(@"AWESlidingTabbarView"); SEL selector = NSSelectorFromString(@"setSelectedIndex:");
    NSString *key = @"AWESlidingTabbarView.setSelectedIndex:";
    if (!cls || [DKProfileStudioHooks containsObject:key] || !DKProfileStudioMethod(cls, selector, "v", @encode(NSInteger))) return;
    Method method = class_getInstanceMethod(cls, selector); IMP original = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^(UIView *view, NSInteger index) {
        ((void (*)(id, SEL, NSInteger))original)(view, selector, index); DKProfileStudioTrack(view, NO);
    });
    class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method)); [DKProfileStudioHooks addObject:key];
}
static void DKProfileStudioHookReuse(NSString *name) {
    Class cls = NSClassFromString(name); SEL selector = @selector(prepareForReuse);
    BOOL work = [name isEqualToString:@"AWEUserWorkCollectionViewComponentCell"];
    NSString *key = [name stringByAppendingString:@".prepareForReuse"];
    if (![cls isSubclassOfClass:UICollectionViewCell.class] || [DKProfileStudioHooks containsObject:key] ||
        !DKProfileStudioMethod(cls, selector, "v", "")) return;
    Method method = class_getInstanceMethod(cls, selector); IMP original = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^(UIView *view) {
        if (!work) [DKProfileStudioIdentityView releaseReusedCell:view];
        ((void (*)(id, SEL))original)(view, selector);
        if (work) DKProfileStudioRestore(view);
    });
    class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method)); [DKProfileStudioHooks addObject:key];
}
static void DKProfileStudioHookPageLifecycle(void) {
    Class cls = NSClassFromString(@"AWEProfileBaseContainerViewController");
    for (NSString *name in @[@"viewWillAppear:", @"viewWillDisappear:"]) {
        SEL selector = NSSelectorFromString(name); NSString *key = [@"profile.lifecycle." stringByAppendingString:name];
        if (!cls || [DKProfileStudioHooks containsObject:key] || !DKProfileStudioMethod(cls, selector, "v", @encode(BOOL))) continue;
        Method method = class_getInstanceMethod(cls, selector); IMP original = method_getImplementation(method);
        BOOL leaving = [name isEqual:@"viewWillDisappear:"];
        IMP replacement = imp_implementationWithBlock(^(UIViewController *owner, BOOL animated) {
            for (UIView *header in DKProfileStudioHeaders.allObjects) {
                DKProfileStudioSession *session = objc_getAssociatedObject(header, &DKProfileStudioSessionKey);
                if (session && owner.viewIfLoaded && [header isDescendantOfView:owner.viewIfLoaded]) {
                    session.suspended = leaving;
                    if (leaving) DKProfileStudioRestoreSession(session);
                }
            }
            ((void (*)(id, SEL, BOOL))original)(owner, selector, animated);
            if (!leaving) DKProfileStudioRefresh();
        });
        class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method)); [DKProfileStudioHooks addObject:key];
    }
}
void DKProfileStudioInstall(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKProfileStudioInstall(); }); return; }
    if (!DKProfileStudioHooks) DKProfileStudioHooks = [NSMutableSet set];
    for (NSString *name in @[@"AWEProfileHeaderMyProfileView", @"AWEProfileAvatarCollectionViewCellV2",
        @"AWEProfileHeaderHomeShortcutCell", @"AWEProfileHeaderSocialStatisticCollectionViewCellV2",
        @"AWEProfileHeaderNameAreaSectionCell_New", @"AWESlidingTabbarView", @"AWEUserWorkCollectionViewComponentCell",
        @"AWEProfileNavigationContainerView", @"AWEProfileNavigationPlatformV2ContainerView"])
        for (NSString *method in @[@"layoutSubviews", @"didMoveToWindow"]) DKProfileStudioHook(name, method, [name isEqualToString:@"AWEProfileHeaderMyProfileView"]);
    for (NSString *name in @[@"AWEUserWorkCollectionViewComponentCell", @"AWEProfileAvatarCollectionViewCellV2",
        @"AWEProfileHeaderHomeShortcutCell", @"AWEProfileHeaderSocialStatisticCollectionViewCellV2",
        @"AWEProfileHeaderNameAreaSectionCell_New", @"AWEProfileHeaderSignatureCell"]) DKProfileStudioHookReuse(name);
    DKProfileStudioHookSelection(); DKProfileStudioHookPageLifecycle();
    Class pageClass = NSClassFromString(@"AWEProfileBaseContainerViewController");
    SEL pageLayout = @selector(viewDidLayoutSubviews);
    NSString *pageHook = @"AWEProfileBaseContainerViewController.viewDidLayoutSubviews";
    if (pageClass && ![DKProfileStudioHooks containsObject:pageHook] && DKProfileStudioMethod(pageClass,pageLayout,"v","")) {
        Method method = class_getInstanceMethod(pageClass,pageLayout); IMP original = method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^(UIViewController *owner) {
            ((void (*)(id,SEL))original)(owner,pageLayout);
            if (!DKProfileStudioApplying && owner.viewIfLoaded.window) {
                for (UIView *header in DKProfileStudioHeaders.allObjects)
                    if ([header isDescendantOfView:owner.viewIfLoaded]) DKProfileStudioQueueHeader(header);
            }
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

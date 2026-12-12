#import "DKProfileStudioIdentityView.h"
#import "DKProfileStudioIdentityGeometry.h"
#import "DKProfileStudioSnapshot.h"
#import "DKProfileStudioScope.h"
#import "DKProfileStudio.h"
#import "DKMessageStudioGlassView.h"
#import "DKDySkinTheme.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

// Native views stay in their collection so the host still owns data updates,
// reuse, gesture recognizers and the targets for each individual statistic.
@interface DKPSIdentityAction : UIControl
@property(nonatomic, weak) UIView *source;
@property(nonatomic, weak) UIView *header;
@end

@implementation DKPSIdentityAction
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self addTarget:self action:@selector(activateSource) forControlEvents:UIControlEventTouchUpInside];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return self;
}
- (UIView *)nativeTarget {
    if (!self.header.window || ![self.source isDescendantOfView:self.header]) return nil;
    UIView *native = self.source;
    for (UIView *cell = native; cell && cell != self.header; cell = cell.superview) {
        if (![cell isKindOfClass:UICollectionViewCell.class]) continue;
        CGPoint center = CGPointMake(CGRectGetMidX(native.bounds), CGRectGetMidY(native.bounds));
        UIView *hit = [cell hitTest:[native convertPoint:center toView:cell] withEvent:nil];
        if (hit && ![native isKindOfClass:UIControl.class]) native = hit;
        break;
    }
    for (UIView *node = native; node && node != self.header; node = node.superview) {
        if ([node isKindOfClass:UIControl.class] && ((UIControl *)node).allControlEvents) return node;
        for (UIGestureRecognizer *gesture in node.gestureRecognizers)
            if (gesture.enabled && [gesture isKindOfClass:UITapGestureRecognizer.class]) return node;
        if ([node isKindOfClass:UICollectionViewCell.class]) return node;
    }
    return nil;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (!hit) return nil;
    UIView *target = [self nativeTarget];
    if (target.userInteractionEnabled && ![target isKindOfClass:UIControl.class] &&
        ![target isKindOfClass:UICollectionViewCell.class] && DKProfileStudioIsOwnHeader(self.header))
        return target;
    return self;
}
- (void)activateSource {
    UIView *target = [self nativeTarget];
    if (!target || !DKProfileStudioIsOwnHeader(self.header) || !DKProfileStudioSamePage(self.header, target)) return;
    if ([target isKindOfClass:UIControl.class]) {
        UIControl *control = (id)target;
        if (!control.enabled) return;
        UIControlEvents events = control.allControlEvents;
        if (events & UIControlEventTouchUpInside) [control sendActionsForControlEvents:UIControlEventTouchUpInside];
        else if (events & UIControlEventPrimaryActionTriggered) [control sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
        return;
    }
    if ([target accessibilityActivate]) return;
    if (![target isKindOfClass:UICollectionViewCell.class]) return;
    for (UIView *view = target.superview; view && view != self.header; view = view.superview) {
        if (![view isKindOfClass:UICollectionView.class]) continue;
        UICollectionView *list = (id)view;
        NSIndexPath *path = [list indexPathForCell:(id)target];
        id<UICollectionViewDelegate> delegate = list.delegate;
        if (path && list.allowsSelection && [delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)] &&
            (![delegate respondsToSelector:@selector(collectionView:shouldSelectItemAtIndexPath:)] ||
                [delegate collectionView:list shouldSelectItemAtIndexPath:path]))
            [delegate collectionView:list didSelectItemAtIndexPath:path];
        break;
    }
}
@end

static UILabel *DKPSIdentityLabel(UIView *owner, CGFloat size, UIFontWeight weight) {
    UILabel *label = [UILabel new];
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.adjustsFontSizeToFitWidth = YES; label.minimumScaleFactor = .7;
    label.textAlignment = NSTextAlignmentCenter;
    [owner addSubview:label];
    return label;
}

static DKPSIdentityAction *DKPSIdentityButton(UIView *owner) {
    DKPSIdentityAction *button = [DKPSIdentityAction new];
    [owner addSubview:button]; return button;
}

static DKMessageStudioGlassView *DKPSIdentityGlass(UIView *owner) {
    DKMessageStudioGlassView *glass = [DKMessageStudioGlassView new];
    glass.flexSourceView = owner;
    [owner insertSubview:glass atIndex:0];
    return glass;
}

static void DKPSIdentityStyle(DKMessageStudioGlassView *glass, BOOL pearl, BOOL clear, CGRect frame) {
    glass.frame = frame;
    [glass configureDark:!pearl clearStyle:clear cornerRadius:CGRectGetHeight(frame) / 2 highlight:YES];
    glass.effectView.layer.borderWidth = .75;
    glass.effectView.layer.borderColor = DKDySkinRim(!pearl).CGColor;
}

static void *DKPSIdentityAvatarObservation = &DKPSIdentityAvatarObservation;
static char DKPSIdentityMaskOwnerKey;
@interface DKPSIdentityMaskOwner : NSObject
@property(nonatomic, weak) DKProfileStudioIdentityView *card;
@end
@implementation DKPSIdentityMaskOwner @end

@interface DKProfileStudioIdentityView ()
@property(nonatomic, weak) UIView *header;
@property(nonatomic, strong) UIImageView *observedAvatar;
@property(nonatomic, strong) UIImageView *photo;
@property(nonatomic, strong) DKPSIdentityAction *portrait, *badge, *nameButton, *editButton, *accountButton, *bioButton;
@property(nonatomic, strong) UILabel *nameLabel, *accountLabel, *bioLabel, *editLabel, *plus;
@property(nonatomic, strong) UIView *stats;
@property(nonatomic, strong) DKMessageStudioGlassView *statsGlass, *editGlass, *badgeGlass;
@property(nonatomic, copy) NSArray<DKPSIdentityAction *> *statControls;
@property(nonatomic, copy) NSArray<UILabel *> *values, *titles;
@property(nonatomic, copy) NSArray<UIView *> *dividers;
@property(nonatomic, strong) NSMapTable<UIView *, CALayer *> *masks;
@property(nonatomic, strong) NSHashTable<UIView *> *hiddenAccessibility;
@property(nonatomic, copy) NSArray *signature;
@end

@implementation DKProfileStudioIdentityView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _masks = [NSMapTable weakToStrongObjectsMapTable];
        _hiddenAccessibility = [NSHashTable weakObjectsHashTable];
        _portrait = DKPSIdentityButton(self);
        _photo = [UIImageView new]; _photo.clipsToBounds = YES; _photo.contentMode = UIViewContentModeScaleAspectFill;
        _photo.layer.borderColor = [UIColor colorWithWhite:1 alpha:.66].CGColor;
        _photo.layer.borderWidth = 2.5; [_portrait addSubview:_photo];
        _badge = DKPSIdentityButton(self); _badgeGlass = DKPSIdentityGlass(_badge);
        _plus = DKPSIdentityLabel(_badge, 16, UIFontWeightBold); _plus.text = @"+";
        _nameButton = DKPSIdentityButton(self); _nameLabel = DKPSIdentityLabel(_nameButton, 20, UIFontWeightBold);
        _editButton = DKPSIdentityButton(self); _editGlass = DKPSIdentityGlass(_editButton);
        _editLabel = DKPSIdentityLabel(_editButton, 12, UIFontWeightMedium); _editLabel.text = @"编辑";
        _accountButton = DKPSIdentityButton(self); _accountLabel = DKPSIdentityLabel(_accountButton, 12, UIFontWeightRegular);
        _bioButton = DKPSIdentityButton(self); _bioLabel = DKPSIdentityLabel(_bioButton, 13, UIFontWeightRegular);
        _stats = [UIView new]; [self addSubview:_stats]; _statsGlass = DKPSIdentityGlass(_stats);
        NSMutableArray *buttons = [NSMutableArray array], *titles = [NSMutableArray array];
        NSMutableArray *values = [NSMutableArray array], *lines = [NSMutableArray array];
        for (NSUInteger i = 0; i < 4; i++) {
            DKPSIdentityAction *button = DKPSIdentityButton(_stats);
            [buttons addObject:button];
            [values addObject:DKPSIdentityLabel(button, 17, UIFontWeightBold)];
            [titles addObject:DKPSIdentityLabel(button, 11, UIFontWeightMedium)];
            if (!i) continue;
            UIView *line = [UIView new]; line.userInteractionEnabled = NO;
            [_stats addSubview:line]; [lines addObject:line];
        }
        _statControls = buttons; _titles = titles; _values = values; _dividers = lines;
    }
    return self;
}
- (void)watchAvatar:(UIImageView *)imageView {
    if (imageView == _observedAvatar) return;
    [_observedAvatar removeObserver:self forKeyPath:@"image" context:DKPSIdentityAvatarObservation];
    _observedAvatar = imageView;
    [_observedAvatar addObserver:self forKeyPath:@"image" options:0 context:DKPSIdentityAvatarObservation];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != DKPSIdentityAvatarObservation) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context]; return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{ DKProfileStudioQueueHeader(weakSelf.header); });
}
- (void)unmask {
    for (UIView *view in _masks) {
        DKPSIdentityMaskOwner *owner = objc_getAssociatedObject(view, &DKPSIdentityMaskOwnerKey);
        if (owner.card && owner.card != self) continue;
        objc_setAssociatedObject(view, &DKPSIdentityMaskOwnerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (view.layer.mask == [_masks objectForKey:view]) view.layer.mask = nil;
        if ([_hiddenAccessibility containsObject:view]) view.accessibilityElementsHidden = NO;
    }
    [_hiddenAccessibility removeAllObjects];
    [_masks removeAllObjects];
}
+ (void)releaseReusedCell:(UIView *)cell {
    DKPSIdentityMaskOwner *owner = objc_getAssociatedObject(cell, &DKPSIdentityMaskOwnerKey);
    DKProfileStudioIdentityView *card = owner.card;
    if (!card) return;
    UIView *header = card.header;
    [card restore];
    if (header.window) DKProfileStudioQueueHeader(header);
}
- (void)restore {
    [self watchAvatar:nil]; [self unmask]; [self removeFromSuperview];
    _signature = nil; _photo.image = nil; _header = nil;
}
- (void)bind:(DKPSIdentityAction *)button source:(UIView *)source label:(NSString *)title {
    button.header = self.header; button.source = source;
    button.hidden = !source; button.accessibilityLabel = title;
}
- (void)render:(DKProfileStudioSnapshot *)s metrics:(DKPSIdentityMetrics)m pearl:(BOOL)pearl
    glassStats:(BOOL)glassStats clear:(BOOL)clear {
    CGFloat width = CGRectGetWidth(self.bounds), center = width * .5;
    UIColor *ink = DKDySkinInk(!pearl);
    UIColor *detail = [ink colorWithAlphaComponent:.82];
    _portrait.frame = CGRectMake(round(center - m.side / 2), m.avatarY, m.side, m.side);
    _photo.frame = _portrait.bounds; _photo.layer.cornerRadius = m.side / 2;
    _photo.image = s.avatar.image;
    _badge.frame = CGRectMake(CGRectGetMaxX(_portrait.frame) - 24, CGRectGetMaxY(_portrait.frame) - 24, 24, 24);
    _plus.frame = _badge.bounds; _plus.textColor = ink;
    if (s.badge) DKPSIdentityStyle(_badgeGlass, pearl, clear, _badge.bounds);
    _nameLabel.text = s.name.text; _nameLabel.textColor = ink;
    CGFloat extra = s.editTarget ? 56 : 0;
    CGFloat nameWidth = MIN(ceil(_nameLabel.intrinsicContentSize.width) + 4, width - 2 * m.inset - extra);
    _nameButton.frame = CGRectMake(round(center - (nameWidth + extra)/2), m.nameY, nameWidth, 28);
    _nameLabel.frame = _nameButton.bounds;
    _editButton.frame = CGRectMake(CGRectGetMaxX(_nameButton.frame) + 8, m.nameY, 48, 28);
    _editLabel.frame = _editButton.bounds; _editLabel.textColor = ink;
    if (s.editTarget) DKPSIdentityStyle(_editGlass, pearl, clear, CGRectInset(_editButton.bounds, 0, 2));
    _accountButton.frame = CGRectMake(m.inset, m.accountY, width - 2*m.inset, 18);
    _accountLabel.frame = _accountButton.bounds; _accountLabel.textColor = detail; _accountLabel.text = s.account.text;
    _bioButton.frame = CGRectMake(m.inset, m.bioY, width - 2*m.inset, m.bioHeight);
    _bioLabel.frame = _bioButton.bounds; _bioLabel.textColor = detail; _bioLabel.text = s.bio.text;
    _bioLabel.numberOfLines = m.bioHeight > 18 ? 2 : 1;
    _stats.frame = CGRectMake(m.inset, m.statsY, width - 2*m.inset, m.statsHeight);
    _statsGlass.hidden = !glassStats;
    if (glassStats) DKPSIdentityStyle(_statsGlass, pearl, clear, _stats.bounds);
    CGFloat column = CGRectGetWidth(_stats.bounds) / 4, baseline = floor((m.statsHeight - 38) / 2);
    for (NSUInteger i = 0; i < 4; i++) {
        _statControls[i].frame = CGRectMake(i * column, 0, column, m.statsHeight);
        _values[i].frame = CGRectMake(4, baseline, column - 8, 22);
        _titles[i].frame = CGRectMake(4, baseline + 22, column - 8, 16);
        _values[i].text = s.statValues[i].text; _values[i].textColor = ink;
        _titles[i].text = s.statTitles[i].text; _titles[i].textColor = detail;
        if (i) {
            _dividers[i-1].frame = CGRectMake(round(i * column), m.statsHeight*.28, .5, m.statsHeight*.44);
            _dividers[i-1].backgroundColor = [ink colorWithAlphaComponent:.17];
        }
    }
}
- (BOOL)applySnapshot:(DKProfileStudioSnapshot *)s header:(UIView *)header
                pearl:(BOOL)pearl glassStats:(BOOL)glassStats clearStyle:(BOOL)clear {
    if (!s || !header.window || !s.name.text.length || s.statGroups.count != 4) { [self restore]; return NO; }
    if (!s.avatar.image) {
        if (_signature || self.header != header) [self restore];
        self.header = header; [self watchAvatar:s.avatar]; return NO;
    }
    CGRect area = CGRectNull;
    for (UIView *view in s.sources) {
        if (!DKProfileStudioSamePage(header, view) || (view.layer.mask && view.layer.mask != [_masks objectForKey:view])) {
            [self restore]; return NO;
        }
        area = CGRectUnion(area, [view convertRect:view.bounds toView:header]);
    }
    area = CGRectIntersection(header.bounds, area);
    if (CGRectIsEmpty(area) || CGRectGetWidth(area) < CGRectGetWidth(header.bounds)*.65) { [self restore]; return NO; }
    area.origin.x = CGRectGetMinX(header.bounds); area.size.width = CGRectGetWidth(header.bounds);
    DKPSIdentityMetrics m = DKPSIdentityMeasure(area.size.width, area.size.height, s.account != nil, s.bio != nil);
    if (!m.valid) { [self restore]; return NO; }
    self.header = header;
    [self watchAvatar:s.avatar];
    [self bind:_portrait source:s.avatar label:@"头像"];
    [self bind:_badge source:s.badge label:@"发布日常"];
    [self bind:_editButton source:s.editTarget label:@"编辑主页"];
    [self bind:_nameButton source:s.name label:s.name.text];
    [self bind:_accountButton source:s.account label:s.account.text];
    [self bind:_bioButton source:s.bio label:s.bio.text];
    NSMutableArray *key = [NSMutableArray arrayWithObjects:@(area.size.width), @(area.size.height),
        @(pearl), @(clear), @(glassStats), @(s.badge != nil), @(s.editTarget != nil),
        s.name.text, s.account.text ?: @"", s.bio.text ?: @"", nil];
    for (NSUInteger i = 0; i < 4; i++) {
        NSString *title = s.statTitles[i].text ?: @"", *value = s.statValues[i].text ?: @"";
        [key addObject:title]; [key addObject:value];
        [self bind:_statControls[i] source:s.statGroups[i] label:[NSString stringWithFormat:@"%@ %@",title,value]];
    }
    if (!CGRectEqualToRect(self.frame, area)) self.frame = area;
    if (![_signature isEqual:key] || _photo.image != s.avatar.image) {
        [self render:s metrics:m pearl:pearl glassStats:glassStats clear:clear];
        _signature = key.copy;
    }
    if (self.superview != header) [header addSubview:self];
    else if (header.subviews.lastObject != self) [header bringSubviewToFront:self];
    for (UIView *old in _masks.keyEnumerator.allObjects) if (![s.sources containsObject:old]) {
        objc_setAssociatedObject(old, &DKPSIdentityMaskOwnerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (old.layer.mask == [_masks objectForKey:old]) old.layer.mask = nil;
        if ([_hiddenAccessibility containsObject:old]) {
            old.accessibilityElementsHidden = NO; [_hiddenAccessibility removeObject:old];
        }
        [_masks removeObjectForKey:old];
    }
    for (UIView *view in s.sources) if (!view.layer.mask) {
        CALayer *mask = [CALayer layer];
        mask.frame = view.bounds;
        DKPSIdentityMaskOwner *owner = [DKPSIdentityMaskOwner new]; owner.card = self;
        objc_setAssociatedObject(view, &DKPSIdentityMaskOwnerKey, owner, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [_masks setObject:mask forKey:view]; view.layer.mask = mask;
        if (!view.accessibilityElementsHidden) {
            [_hiddenAccessibility addObject:view]; view.accessibilityElementsHidden = YES;
        }
    }
    return YES;
}
- (void)dealloc {
    [_observedAvatar removeObserver:self forKeyPath:@"image" context:DKPSIdentityAvatarObservation];
    [self unmask];
}
@end

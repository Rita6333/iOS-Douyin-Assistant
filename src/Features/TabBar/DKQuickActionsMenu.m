#import "DKQuickActionsMenu.h"
#import "DKQuickMenuGeometry.h"
#import "DKQuickMediaActions.h"
#import "DKGlassFlexView.h"
#import "DKDySkinTheme.h"
#import "DKPrompt.h"
#import "DKRuntimeLog.h"
#import "DKRuntimeConfig.h"

@interface DKQuickMenuTile : UIView
@property(nonatomic, strong) UIView *surface;
@property(nonatomic, strong) DKGlassFlexView *glass;
@property(nonatomic, strong) UIButton *button;
@end

@implementation DKQuickMenuTile
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.clipsToBounds = YES;
        self.layer.cornerRadius = 22.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        _glass = [[DKGlassFlexView alloc] initWithEffect:nil];
        _glass.userInteractionEnabled = NO;
        if (@available(iOS 26.0, *)) {
            _glass.cornerConfiguration = [UICornerConfiguration configurationWithUniformRadius:[UICornerRadius fixedRadius:22.0]];
        }
        [self addSubview:_glass];
        // The tint sits over the material. A solid plate underneath would
        // prevent the live video from reaching the glass at all.
        _surface = [UIView new];
        _surface.userInteractionEnabled = NO;
        _surface.layer.cornerRadius = 22.0;
        _surface.layer.cornerCurve = kCACornerCurveContinuous;
        _surface.alpha = 0.0;
        [self addSubview:_surface];
        _button = [UIButton buttonWithType:UIButtonTypeSystem];
        _glass.flexSourceView = _button;
        [self addSubview:_button];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.surface.frame = self.bounds;
    self.glass.frame = self.bounds;
    self.button.frame = self.bounds;
}
@end

@interface DKQuickActionsController : UIViewController
@property(nonatomic, weak) UIView *source;
@property(nonatomic, weak) UIWindowScene *scene;
@property(nonatomic, weak) UIViewController *originalPresenter;
@property(nonatomic, strong) DKQuickMediaSnapshot *snapshot;
@property(nonatomic, copy) dispatch_block_t settingsAction;
@property(nonatomic, copy) dispatch_block_t captureAction;
@property(nonatomic, strong) UIView *dimmer;
@property(nonatomic, strong) UIScrollView *content;
@property(nonatomic, strong) UILabel *heading;
@property(nonatomic, strong) UILabel *status;
@property(nonatomic, strong) UIButton *closeButton;
@property(nonatomic, strong) NSArray<DKQuickMenuTile *> *tiles;
@property(nonatomic) BOOL closing;
@property(nonatomic) BOOL didAnimateIn;
@property(nonatomic) BOOL materialVisible, materialDark, materialSolid, materialThemed;
@property(nonatomic) BOOL completingDismiss;
@property(nonatomic, copy) dispatch_block_t pendingAction;
- (void)closeWithAction:(dispatch_block_t)action;
@end

static __weak DKQuickActionsController *gQuickActionsMenu;

@implementation DKQuickActionsController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    self.view.accessibilityViewIsModal = YES;
    self.dimmer = [UIView new];
    self.dimmer.backgroundColor = [UIColor colorWithWhite:0.0 alpha:DKRuntimeConfigNumber(@"quick_menu.dimmer", 0.52)];
    self.dimmer.alpha = 0.0;
    [self.view addSubview:self.dimmer];
    [self.dimmer addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeMenu)]];

    self.content = [UIScrollView new];
    self.content.showsVerticalScrollIndicator = NO;
    self.content.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:self.content];

    self.heading = [UILabel new];
    self.heading.text = DKRuntimeConfigText(@"quick_menu.title", @"作品工具");
    self.heading.textColor = UIColor.whiteColor;
    self.heading.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    self.heading.adjustsFontForContentSizeCategory = YES;
    self.heading.accessibilityTraits = UIAccessibilityTraitHeader;
    self.heading.layer.shadowColor = UIColor.blackColor.CGColor;
    self.heading.layer.shadowOpacity = 0.4;
    self.heading.layer.shadowRadius = 5.0;
    self.heading.layer.shadowOffset = CGSizeMake(0.0, 1.0);
    [self.content addSubview:self.heading];
    self.status = [UILabel new];
    self.status.text = self.snapshot ? DKRuntimeConfigText(@"quick_menu.subtitle", @"选择操作") :
        DKRuntimeConfigText(@"quick_menu.unavailable", @"当前页面没有可操作的作品");
    self.status.textColor = UIColor.whiteColor;
    self.status.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
    self.status.adjustsFontForContentSizeCategory = YES;
    self.status.numberOfLines = 0;
    self.status.layer.shadowColor = UIColor.blackColor.CGColor;
    self.status.layer.shadowOpacity = 0.4;
    self.status.layer.shadowRadius = 5.0;
    [self.content addSubview:self.status];
    self.closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.closeButton setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    self.closeButton.tintColor = UIColor.whiteColor;
    self.closeButton.accessibilityLabel = @"关闭快捷菜单";
    [self.closeButton addTarget:self action:@selector(closeMenu) forControlEvents:UIControlEventTouchUpInside];
    [self.content addSubview:self.closeButton];

    NSArray<NSString *> *symbols = @[@"arrow.down.to.line", @"waveform", @"doc.on.doc", @"photo", @"slider.horizontal.3", @"camera"];
    NSMutableArray *tiles = [NSMutableArray array];
    NSMutableArray *accessible = [NSMutableArray arrayWithObjects:self.heading, self.status, nil];
    for (NSUInteger index = 0; index < symbols.count; index++) {
        DKQuickMenuTile *tile = [DKQuickMenuTile new];
        UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
        config.title = index < 4 ? DKQuickMediaActionTitle(self.snapshot, (DKQuickMediaAction)index)
                                : (index == 4 ? @"功能设置" : @"拍摄");
        config.image = [UIImage systemImageNamed:symbols[index] withConfiguration:
            [UIImageSymbolConfiguration configurationWithPointSize:24.0 weight:UIImageSymbolWeightMedium]];
        config.imagePlacement = NSDirectionalRectEdgeTop;
        config.imagePadding = 9.0;
        config.baseForegroundColor = UIColor.labelColor;
        config.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
            NSMutableDictionary *attributes = [incoming mutableCopy];
            attributes[NSFontAttributeName] = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
            return attributes;
        };
        tile.button.configuration = config;
        tile.button.titleLabel.adjustsFontForContentSizeCategory = YES;
        tile.button.tag = index;
        tile.button.enabled = index >= 4 || DKQuickMediaActionAvailable(self.snapshot, (DKQuickMediaAction)index);
        if (!tile.button.enabled) tile.button.alpha = 0.58;
        if (index == 1) tile.button.accessibilityHint = @"下载后可存储到文件";
        [tile.button addTarget:self action:@selector(chooseAction:) forControlEvents:UIControlEventTouchUpInside];
        [self.content addSubview:tile];
        [tiles addObject:tile];
        [accessible addObject:tile.button];
    }
    [accessible addObject:self.closeButton];
    self.view.accessibilityElements = accessible;
    self.tiles = tiles;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sceneWillDeactivate:)
                                               name:UISceneWillDeactivateNotification object:self.scene];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(runtimeConfigChanged)
                                               name:DKRuntimeConfigChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(runtimeConfigChanged)
                                               name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.dimmer.frame = self.view.bounds;
    CGRect safe = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
    BOOL largeType = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    NSUInteger columns = largeType ? 1 : 2;
    CGFloat width = MIN(352.0, MAX(0.0, CGRectGetWidth(safe) - 24.0));
    CGFloat tileHeight = largeType ? MAX(100.0, self.heading.font.lineHeight + 72.0) : 88.0;
    CGFloat gap = 10.0;
    CGFloat statusHeight = [self.status sizeThatFits:CGSizeMake(MAX(1.0, width - 54.0), CGFLOAT_MAX)].height;
    CGFloat headerHeight = MAX(52.0, self.heading.font.lineHeight + statusHeight + 12.0);
    CGFloat height = headerHeight + ceil((double)self.tiles.count / columns) * (tileHeight + gap);
    CGRect anchor = CGRectNull;
    if (self.source.window == self.view.window && self.source.window) {
        anchor = [self.source convertRect:self.source.bounds toView:self.view];
    }
    CGRect frame = DKQuickMenuFrame(safe, anchor, CGSizeMake(width, height));
    CGFloat offsetY = MIN(MAX(0.0, self.content.contentOffset.y), MAX(0.0, height - frame.size.height));
    self.content.bounds = CGRectMake(0.0, offsetY, frame.size.width, frame.size.height);
    self.content.center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    self.content.contentSize = CGSizeMake(frame.size.width, height);
    self.heading.frame = CGRectMake(4.0, 0.0, MAX(0.0, frame.size.width - 54.0), self.heading.font.lineHeight + 2.0);
    self.status.frame = CGRectMake(4.0, CGRectGetMaxY(self.heading.frame) + 2.0, MAX(0.0, frame.size.width - 54.0), statusHeight);
    self.closeButton.frame = CGRectMake(MAX(0.0, frame.size.width - 44.0), 0.0, 44.0, 44.0);
    CGFloat tileWidth = MAX(0.0, (frame.size.width - gap * (columns - 1)) / columns);
    for (NSUInteger index = 0; index < self.tiles.count; index++) {
        self.tiles[index].frame = CGRectMake((index % columns) * (tileWidth + gap),
            headerHeight + (index / columns) * (tileHeight + gap), tileWidth, tileHeight);
    }
}

- (void)updateMaterials:(BOOL)visible {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL solid = UIAccessibilityIsReduceTransparencyEnabled(), themed = DKDySkinEnabled();
    BOOL changed = self.materialVisible != visible || self.materialDark != dark ||
        self.materialSolid != solid || self.materialThemed != themed;
    self.materialVisible = visible; self.materialDark = dark; self.materialSolid = solid; self.materialThemed = themed;
    CGFloat strength = DKRuntimeConfigNumber(dark ? @"quick_menu.surface_dark" : @"quick_menu.surface_light", dark ? .94 : .96);
    CGFloat dim = DKRuntimeConfigNumber(@"quick_menu.dimmer", .52);
    self.dimmer.backgroundColor = [UIColor colorWithWhite:0 alpha:solid ? dim : dim * .68];
    UIColor *surface = solid ? [UIColor colorWithWhite:dark ? .08 : 1 alpha:1] :
        [UIColor colorWithWhite:dark ? .06 : 1 alpha:strength * (dark ? .16 : .34)];
    UIColor *foreground = themed ? DKDySkinInk(dark) : (dark ? UIColor.whiteColor : UIColor.blackColor);
    for (DKQuickMenuTile *tile in self.tiles) {
        tile.surface.backgroundColor = surface;
        DKDySkinApplyRim(tile.surface, themed && !solid, dark);
        tile.surface.alpha = visible ? 1.0 : 0.0;
        if (!changed) continue;
        UIButtonConfiguration *configuration = tile.button.configuration;
        configuration.baseForegroundColor = foreground;
        tile.button.configuration = configuration;
        tile.button.tintColor = foreground;
        if (!visible || solid) {
            tile.glass.effect = nil;
        } else if (@available(iOS 26.0, *)) {
            UIGlassEffect *effect = [UIGlassEffect effectWithStyle:UIGlassEffectStyleClear];
            effect.interactive = YES;
            effect.tintColor = themed ? DKDySkinFill(dark, YES) : nil;
            tile.glass.effect = effect;
        } else {
            tile.glass.effect = [UIBlurEffect effectWithStyle:dark ? UIBlurEffectStyleSystemThinMaterialDark :
                UIBlurEffectStyleSystemThinMaterialLight];
        }
    }
}

- (void)runtimeConfigChanged {
    if (self.closing) return;
    self.heading.text = DKRuntimeConfigText(@"quick_menu.title", @"作品工具");
    self.status.text = self.snapshot ? DKRuntimeConfigText(@"quick_menu.subtitle", @"选择操作") :
        DKRuntimeConfigText(@"quick_menu.unavailable", @"当前页面没有可操作的作品");
    if (self.didAnimateIn) [self updateMaterials:YES];
    [self.view setNeedsLayout];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.didAnimateIn || self.closing) return;
    self.didAnimateIn = YES;
    BOOL reduced = UIAccessibilityIsReduceMotionEnabled();
    self.content.transform = reduced ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0.0, 14.0);
    [UIView animateWithDuration:reduced ? 0.0 : 0.22 delay:0.0
                       options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                    animations:^{
        self.content.transform = CGAffineTransformIdentity;
        self.dimmer.alpha = 1.0;
        [self updateMaterials:YES];
    } completion:^(__unused BOOL finished) {
        if (!self.closing) UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, self.heading);
    }];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (self.didAnimateIn && !self.closing) [self updateMaterials:YES];
    [self.view setNeedsLayout];
}

- (void)chooseAction:(UIButton *)sender {
    if (self.closing || !sender.enabled) return;
    NSInteger index = sender.tag;
    UIWindowScene *scene = self.scene;
    DKQuickMediaSnapshot *snapshot = self.snapshot;
    dispatch_block_t settings = self.settingsAction;
    dispatch_block_t capture = self.captureAction;
    [self closeWithAction:^{
        if (scene.activationState != UISceneActivationStateForegroundActive) return;
        if (index < 4) DKQuickMediaPerformAction(snapshot, (DKQuickMediaAction)index, scene);
        else if (index == 4) { if (settings) settings(); }
        else if (index == 5) { if (capture) capture(); }
    }];
}

- (void)closeMenu { [self closeWithAction:nil]; }
- (BOOL)accessibilityPerformEscape { [self closeMenu]; return YES; }
- (void)sceneWillDeactivate:(NSNotification *)notification { [self closeMenu]; }
- (void)closeWithAction:(dispatch_block_t)action {
    // 进入后台、底栏拆除或再次取消必须能撤回已排队但尚未执行的操作。
    if (self.closing) {
        if (!action) self.pendingAction = nil;
        return;
    }
    self.pendingAction = action;
    self.closing = YES;
    self.content.userInteractionEnabled = NO;
    BOOL reduced = UIAccessibilityIsReduceMotionEnabled() || self.scene.activationState != UISceneActivationStateForegroundActive;
    [UIView animateWithDuration:reduced ? 0.0 : 0.16 delay:0.0
                       options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseIn
                    animations:^{
        self.dimmer.alpha = 0.0;
        if (!reduced) self.content.transform = CGAffineTransformMakeTranslation(0.0, 10.0);
        [self updateMaterials:NO];
    } completion:^(__unused BOOL finished) {
        if (!self.presentingViewController || self.completingDismiss) {
            self.pendingAction = nil;
            return;
        }
        self.completingDismiss = YES;
        [self dismissViewControllerAnimated:NO completion:^{
            UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, self.source);
            dispatch_block_t pending = self.pendingAction;
            self.pendingAction = nil;
            if (pending && self.scene.activationState == UISceneActivationStateForegroundActive
                && self.source.window.windowScene == self.scene
                && self.originalPresenter.viewIfLoaded.window.windowScene == self.scene) pending();
        }];
    }];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (!self.completingDismiss) {
        self.pendingAction = nil;
        self.closing = YES;
    }
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
@end

void DKQuickActionsMenuPresent(UIView *source, UIViewController *presenter,
                               dispatch_block_t openSettings, dispatch_block_t openCapture) {
    if (!NSThread.isMainThread) return;
    if (gQuickActionsMenu.presentingViewController) return;
    UIWindowScene *scene = source.window.windowScene;
    if (!scene || scene.activationState != UISceneActivationStateForegroundActive || !presenter.viewIfLoaded.window) return;
    if (presenter.presentedViewController || presenter.isBeingDismissed || presenter.isBeingPresented) return;
    // 命中当前播放页的判断必须早于覆盖层挂载，之后不重新猜测当前作品。
    DKQuickMediaSnapshot *snapshot = DKQuickMediaCurrentAweme(scene);
    DKQuickActionsController *menu = [DKQuickActionsController new];
    menu.source = source;
    menu.scene = scene;
    menu.originalPresenter = presenter;
    menu.snapshot = snapshot;
    menu.settingsAction = openSettings;
    menu.captureAction = openCapture;
    menu.modalPresentationStyle = UIModalPresentationOverFullScreen;
    menu.modalPresentationCapturesStatusBarAppearance = NO;
    // 抖音窗口可能固定浅色；材质和文字跟随实际场景外观。
    menu.overrideUserInterfaceStyle = scene.traitCollection.userInterfaceStyle;
    gQuickActionsMenu = menu;
    DKRuntimeLogEvent(@"quick_menu", @"opened", @{@"has_work": @(snapshot != nil)});
    [presenter presentViewController:menu animated:NO completion:nil];
}

void DKQuickActionsMenuDismiss(void) {
    if (NSThread.isMainThread) [gQuickActionsMenu closeWithAction:nil];
    else dispatch_async(dispatch_get_main_queue(), ^{ DKQuickActionsMenuDismiss(); });
}

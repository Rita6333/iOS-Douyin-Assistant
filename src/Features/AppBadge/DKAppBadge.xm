#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
// DKAppBadge.xm — 屏幕顶部应用药丸浮层（融合自 AppBadge-v1.4.5，统一挂载进 DYKiller 设置系统）。

#import "DKAppBadge.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"

#import <CoreFoundation/CoreFoundation.h>
#import <PhotosUI/PhotosUI.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static const NSInteger kDKAppBadgeTag = 9999;
static const NSInteger kDKAppBadgeIconTag = 10000;
static const NSInteger kDKAppBadgeTitleTag = 10001;

static const CGFloat kDKABIconSize = 20.0;
static const CGFloat kDKABIconCorner = 8.0;
static const CGFloat kDKABFontSize = 10.0;
static const CGFloat kDKABDefaultAlpha = 0.7;
static const CGFloat kDKABFadeDuration = 0.3;

static const CGFloat kDKABDefaultSpacing = 8.0;
static const CGFloat kDKABDefaultPadTop = 4.0;
static const CGFloat kDKABDefaultPadBottom = 4.0;
static const CGFloat kDKABDefaultPadLeft = 12.0;
static const CGFloat kDKABDefaultPadRight = 12.0;

static const CGFloat kDKABMaxSpacing = 24.0;
static const CGFloat kDKABMaxVertPad = 16.0;
static const CGFloat kDKABMaxHorizPad = 24.0;

static const CGFloat kDKABTopNormal = 4.0;
static const CGFloat kDKABTopIsland = 20.0;
static const CGFloat kDKABIslandThreshold = 58.0;
static const CGFloat kDKABNotchThreshold = 54.0;
static const CGFloat kDKABWidthCapNotch = 160.0;
static const CGFloat kDKABWidthRatio = 0.8;

static NSString *const kDKABSpacingKey = @"BadgeSpacing";
static NSString *const kDKABPadTopKey = @"BadgePaddingTop";
static NSString *const kDKABPadBottomKey = @"BadgePaddingBottom";
static NSString *const kDKABPadLeftKey = @"BadgePaddingLeft";
static NSString *const kDKABPadRightKey = @"BadgePaddingRight";
static NSString *const kDKABPrefsChangedNotif = @"com.zaka.appbadge.preferences-changed";

static __weak UIView *gDKABBadgeView = nil;
static __weak UIStackView *gDKABStackView = nil;
static NSLayoutConstraint *gDKABHeightConstraint = nil;
static NSLayoutConstraint *gDKABTopConstraint = nil;
static NSLayoutConstraint *gDKABBottomConstraint = nil;
static NSLayoutConstraint *gDKABLeadingConstraint = nil;
static NSLayoutConstraint *gDKABTrailingConstraint = nil;
static BOOL gDKABInjected = NO;
static NSUInteger gDKABRetryCount = 0;
static const NSUInteger kDKABMaxRetry = 8;

static void DKABAttempt(void);

static BOOL DKABEnabled(void) {
    return DKPrefBool(DKKeyAppBadgeEnabled);
}

static UIWindow *DKABKeyWindow(void) {
    UIApplication *app = [UIApplication sharedApplication];
    if (!app) return nil;
    CGSize screen = [UIScreen mainScreen].bounds.size;
    CGFloat minW = MIN(screen.width, screen.height) * 0.35;

    for (UIScene *scene in app.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        if (ws.activationState != UISceneActivationStateForegroundActive) continue;
        UIWindow *fallback = nil;
        for (UIWindow *w in ws.windows) {
            if (w.isHidden || w.alpha < 0.01 || w.bounds.size.width < minW) continue;
            if (w.isKeyWindow) return w;
            if (!fallback && w.windowLevel == UIWindowLevelNormal) fallback = w;
        }
        if (fallback) return fallback;
    }
    return nil;
}

static BOOL DKABIsLandscape(UIWindow *window) {
    CGRect b = window.bounds;
    return (b.size.width > b.size.height && b.size.height > 1.0);
}

static NSString *DKABLocalizedInfoString(NSBundle *bundle, NSString *key) {
    NSString *s = nil;
    @try {
        s = [bundle localizedStringForKey:key value:nil table:@"InfoPlist"];
    } @catch (__unused NSException *e) {
        s = nil;
    }
    if (s.length == 0 || [s isEqualToString:key]) return nil;
    return s;
}

static NSString *DKABDisplayTitle(NSBundle *bundle) {
    NSString *title = DKABLocalizedInfoString(bundle, @"CFBundleDisplayName");
    if (!title) title = [bundle objectForInfoDictionaryKey:@"CFBundleDisplayName"];
    if (![title isKindOfClass:[NSString class]] || title.length == 0) {
        title = [bundle objectForInfoDictionaryKey:@"CFBundleName"];
    }
    if (![title isKindOfClass:[NSString class]] || title.length == 0) {
        title = DKABLocalizedInfoString(bundle, @"CFBundleName");
    }
    if (![title isKindOfClass:[NSString class]] || title.length == 0) {
        title = [bundle objectForInfoDictionaryKey:@"CFBundleExecutable"];
    }
    return ([title isKindOfClass:[NSString class]] && title.length > 0) ? title : @"App";
}

static NSString *DKABBadgeText(NSBundle *bundle, NSDictionary<NSString *, id> *preferences) {
    id value = preferences[@"CustomTitle"];
    if ([value isKindOfClass:[NSString class]]) {
        NSString *title = [(NSString *)value stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
        title = [title stringByReplacingOccurrencesOfString:@"\r" withString:@" "];
        title = [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (title.length > 0) return title;
    }
    return DKABDisplayTitle(bundle);
}

static UIImage *DKABIconFromSystemCache(NSString *bundleID) {
    if (bundleID.length == 0) return nil;
    Class imageClass = [UIImage class];
    CGFloat scale = [UIScreen mainScreen].scale;
    SEL withFormat = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    if ([imageClass respondsToSelector:withFormat]) {
        NSMethodSignature *sig = [imageClass methodSignatureForSelector:withFormat];
        if (sig) {
            NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
            inv.target = imageClass;
            inv.selector = withFormat;
            id bid = bundleID;
            NSUInteger format = 0;
            [inv setArgument:&bid atIndex:2];
            [inv setArgument:&format atIndex:3];
            [inv setArgument:&scale atIndex:4];
            [inv invoke];
            void *ret = NULL;
            [inv getReturnValue:&ret];
            if (ret) return (__bridge UIImage *)ret;
        }
    }
    return nil;
}

static UIImage *DKABIconFromInfoPlist(NSBundle *bundle) {
    NSArray *keys = @[
        @"CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconFiles",
        @"CFBundleIcons~ipad.CFBundlePrimaryIcon.CFBundleIconFiles",
        @"CFBundleIconFiles",
    ];
    for (NSString *key in keys) {
        id value = [bundle objectForInfoDictionaryKey:key];
        NSArray *files = [value isKindOfClass:[NSArray class]] ? value : ([value isKindOfClass:[NSString class]] ? @[value] : nil);
        for (NSString *name in [files reverseObjectEnumerator]) {
            if (![name isKindOfClass:[NSString class]] || name.length == 0) continue;
            UIImage *img = [UIImage imageNamed:name inBundle:bundle compatibleWithTraitCollection:nil] ?: [UIImage imageNamed:name];
            if (img) return img;
        }
    }
    return nil;
}

static UIImage *DKABAppIcon(NSBundle *bundle) {
    UIImage *icon = DKABIconFromSystemCache(bundle.bundleIdentifier) ?: DKABIconFromInfoPlist(bundle);
    if (icon) return icon;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(kDKABIconSize, kDKABIconSize)];
    return [r imageWithActions:^(__unused UIGraphicsImageRendererContext *ctx) {
        [[UIColor colorWithWhite:1.0 alpha:0.28] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, kDKABIconSize, kDKABIconSize) cornerRadius:kDKABIconCorner] fill];
    }];
}

static NSDictionary<NSString *, id> *DKABPreferences(void) {
    NSMutableDictionary<NSString *, id> *preferences = [NSMutableDictionary dictionary];
    NSArray<NSString *> *keys = @[
        @"BadgeColor", @"BadgeTextColor", @"BadgeAlpha",
        kDKABSpacingKey, kDKABPadTopKey, kDKABPadBottomKey,
        kDKABPadLeftKey, kDKABPadRightKey,
        @"CustomIconData", @"CustomIconPath", @"CustomTitle"
    ];
    NSUserDefaults *hostDefaults = [NSUserDefaults standardUserDefaults];
    for (NSString *key in keys) {
        id value = [hostDefaults objectForKey:key];
        if (value) preferences[key] = value;
    }
    return preferences;
}

static CGFloat DKABLayoutValue(NSDictionary<NSString *, id> *prefs, NSString *key, CGFloat defVal, CGFloat maxVal) {
    id value = prefs[key];
    if (![value isKindOfClass:[NSNumber class]]) return defVal;
    return MIN(maxVal, MAX(0.0, [(NSNumber *)value doubleValue]));
}

static UIColor *DKABParseHexColor(NSString *hex, CGFloat alpha) {
    if (![hex isKindOfClass:[NSString class]]) return nil;
    hex = [hex stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([hex hasPrefix:@"#"]) hex = [hex substringFromIndex:1];
    if (hex.length != 6) return nil;
    unsigned int rgb = 0;
    NSScanner *scanner = [NSScanner scannerWithString:hex];
    if (![scanner scanHexInt:&rgb] || !scanner.isAtEnd) return nil;
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:alpha];
}

static UIColor *DKABBackgroundColor(NSDictionary<NSString *, id> *prefs) {
    CGFloat alpha = kDKABDefaultAlpha;
    id alphaValue = prefs[@"BadgeAlpha"];
    if ([alphaValue isKindOfClass:[NSNumber class]]) {
        alpha = MIN(1.0, MAX(0.0, [(NSNumber *)alphaValue doubleValue]));
    }
    return DKABParseHexColor(prefs[@"BadgeColor"], alpha) ?: [[UIColor systemBlueColor] colorWithAlphaComponent:alpha];
}

static UIColor *DKABTextColor(NSDictionary<NSString *, id> *prefs) {
    return DKABParseHexColor(prefs[@"BadgeTextColor"], 1.0) ?: [UIColor whiteColor];
}

static UIImage *DKABBadgeIcon(NSBundle *bundle, NSDictionary<NSString *, id> *prefs) {
    id imageData = prefs[@"CustomIconData"];
    if ([imageData isKindOfClass:[NSData class]] && [(NSData *)imageData length] > 0) {
        UIImage *img = [UIImage imageWithData:(NSData *)imageData];
        if (img) return img;
    }
    id pathValue = prefs[@"CustomIconPath"];
    if ([pathValue isKindOfClass:[NSString class]] && [(NSString *)pathValue isAbsolutePath]) {
        UIImage *img = [UIImage imageWithContentsOfFile:(NSString *)pathValue];
        if (img) return img;
    }
    return DKABAppIcon(bundle);
}

static void DKABWriteSetting(NSString *key, id value) {
    if (key.length == 0) return;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (value) [defaults setObject:value forKey:key];
    else [defaults removeObjectForKey:key];
    [defaults synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:kDKABPrefsChangedNotif object:nil];
}

static void DKABResetSettings(void) {
    for (NSString *key in @[@"BadgeColor", @"BadgeTextColor", @"BadgeAlpha",
                            kDKABSpacingKey, kDKABPadTopKey, kDKABPadBottomKey,
                            kDKABPadLeftKey, kDKABPadRightKey,
                            @"CustomIconData", @"CustomIconPath", @"CustomTitle"]) {
        DKABWriteSetting(key, nil);
    }
}

#pragma mark - AppBadge 外观编辑控制器

@interface DKAppBadgeSettingsViewController : UIViewController <PHPickerViewControllerDelegate, UIColorPickerViewControllerDelegate>
@property (nonatomic, strong) UITextField *titleField;
@property (nonatomic, strong) UIImageView *iconPreview;
@property (nonatomic, strong) UIButton *colorButton;
@property (nonatomic, strong) UIButton *textColorButton;
@property (nonatomic, strong) UISlider *alphaSlider;
@property (nonatomic, strong) UILabel *alphaLabel;
@property (nonatomic, strong) NSMutableDictionary<NSString *, UISlider *> *dimensionSliders;
@property (nonatomic, strong) NSMutableDictionary<NSString *, UILabel *> *dimensionLabels;
@property (nonatomic, strong) NSDictionary<NSString *, NSString *> *dimensionTitles;
@property (nonatomic) BOOL choosingTextColor;
@end

@implementation DKAppBadgeSettingsViewController

- (UIButton *)buttonWithTitle:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    button.tintColor = [UIColor blackColor];
    button.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    button.layer.cornerRadius = 12.0;
    button.contentEdgeInsets = UIEdgeInsetsMake(9.0, 14.0, 9.0, 14.0);
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)configureColorButton:(UIButton *)button forKey:(NSString *)key {
    id value = DKABPreferences()[key];
    UIColor *c = [value isKindOfClass:NSString.class] ? DKABParseHexColor(value, 1.0) : nil;
    if (c) {
        [button setTitleColor:c forState:UIControlStateNormal];
        button.backgroundColor = [c colorWithAlphaComponent:0.2];
    } else {
        [button setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
        button.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    }
}

- (UILabel *)sectionLabel:(NSString *)title {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.text = title;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    label.textColor = [UIColor blackColor];
    return label;
}

- (void)addDimensionKey:(NSString *)key title:(NSString *)title max:(CGFloat)max def:(CGFloat)def stack:(UIStackView *)stack {
    CGFloat val = DKABLayoutValue(DKABPreferences(), key, def, max);
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.text = [NSString stringWithFormat:@"%@  %.0f pt", title, val];
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    label.textColor = [UIColor blackColor];

    UISlider *slider = [[UISlider alloc] initWithFrame:CGRectZero];
    slider.minimumValue = 0.0;
    slider.maximumValue = max;
    slider.value = val;
    slider.accessibilityIdentifier = key;
    [slider addTarget:self action:@selector(dimensionChanged:) forControlEvents:UIControlEventValueChanged];

    self.dimensionSliders[key] = slider;
    self.dimensionLabels[key] = label;
    [stack addArrangedSubview:label];
    [stack addArrangedSubview:slider];
}

- (void)dimensionChanged:(UISlider *)slider {
    NSString *key = slider.accessibilityIdentifier;
    if (!key.length) return;
    NSInteger val = (NSInteger)roundf(slider.value);
    slider.value = val;
    self.dimensionLabels[key].text = [NSString stringWithFormat:@"%@  %ld pt", self.dimensionTitles[key], (long)val];
    DKABWriteSetting(key, @(val));
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.title = @"信息胶囊外观";

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
                                                                                           target:self action:@selector(closeSettings)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"恢复默认"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self action:@selector(resetAppearance)];

    UIScrollView *scrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scrollView];
    [NSLayoutConstraint activateConstraints:@[
        [scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
    ]];

    UIStackView *stack = [[UIStackView alloc] initWithFrame:CGRectZero];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 13.0;
    stack.layoutMargins = UIEdgeInsetsMake(18.0, 20.0, 28.0, 20.0);
    stack.layoutMarginsRelativeArrangement = YES;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scrollView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor],
    ]];

    [stack addArrangedSubview:[self sectionLabel:@"显示名称"]];
    self.titleField = [[UITextField alloc] initWithFrame:CGRectZero];
    self.titleField.placeholder = @"留空则使用当前 App 的名称";
    id customTitle = DKABPreferences()[@"CustomTitle"];
    self.titleField.text = [customTitle isKindOfClass:[NSString class]] ? customTitle : @"";
    self.titleField.textColor = [UIColor blackColor];
    self.titleField.borderStyle = UITextBorderStyleRoundedRect;
    self.titleField.backgroundColor = [UIColor whiteColor];
    self.titleField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.titleField.returnKeyType = UIReturnKeyDone;
    [self.titleField addTarget:self action:@selector(saveTitle) forControlEvents:UIControlEventEditingDidEnd];
    [self.titleField addTarget:self action:@selector(saveTitle) forControlEvents:UIControlEventEditingDidEndOnExit];
    [NSLayoutConstraint activateConstraints:@[[self.titleField.heightAnchor constraintEqualToConstant:46.0]]];
    [stack addArrangedSubview:self.titleField];

    [stack addArrangedSubview:[self sectionLabel:@"图标"]];
    self.iconPreview = [[UIImageView alloc] initWithFrame:CGRectZero];
    self.iconPreview.contentMode = UIViewContentModeScaleAspectFill;
    self.iconPreview.layer.cornerRadius = 14.0;
    self.iconPreview.clipsToBounds = YES;
    self.iconPreview.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    self.iconPreview.image = DKABBadgeIcon([NSBundle mainBundle], DKABPreferences());
    [NSLayoutConstraint activateConstraints:@[
        [self.iconPreview.widthAnchor constraintEqualToConstant:64.0],
        [self.iconPreview.heightAnchor constraintEqualToConstant:64.0],
    ]];

    UIStackView *iconActions = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self buttonWithTitle:@"选择照片" action:@selector(chooseIcon)],
        [self buttonWithTitle:@"移除图标" action:@selector(clearIcon)],
    ]];
    iconActions.axis = UILayoutConstraintAxisVertical;
    iconActions.alignment = UIStackViewAlignmentLeading;
    iconActions.spacing = 9.0;
    UIStackView *iconRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.iconPreview, iconActions]];
    iconRow.axis = UILayoutConstraintAxisHorizontal;
    iconRow.alignment = UIStackViewAlignmentCenter;
    iconRow.spacing = 14.0;
    [stack addArrangedSubview:iconRow];

    [stack addArrangedSubview:[self sectionLabel:@"药丸背景与文字颜色"]];
    self.colorButton = [self buttonWithTitle:@"选择背景颜色" action:@selector(chooseColor)];
    [self configureColorButton:self.colorButton forKey:@"BadgeColor"];
    [stack addArrangedSubview:self.colorButton];

    self.textColorButton = [self buttonWithTitle:@"选择文字颜色" action:@selector(chooseTextColor)];
    [self configureColorButton:self.textColorButton forKey:@"BadgeTextColor"];
    [stack addArrangedSubview:self.textColorButton];

    self.dimensionSliders = [NSMutableDictionary dictionary];
    self.dimensionLabels = [NSMutableDictionary dictionary];
    self.dimensionTitles = @{
        kDKABSpacingKey: @"图标与文字间隙",
        kDKABPadTopKey: @"背景上边距",
        kDKABPadBottomKey: @"背景下边距",
        kDKABPadLeftKey: @"背景左边距",
        kDKABPadRightKey: @"背景右边距",
    };
    [stack addArrangedSubview:[self sectionLabel:@"间隙与内边距"]];
    [self addDimensionKey:kDKABSpacingKey title:self.dimensionTitles[kDKABSpacingKey] max:kDKABMaxSpacing def:kDKABDefaultSpacing stack:stack];
    [self addDimensionKey:kDKABPadTopKey title:self.dimensionTitles[kDKABPadTopKey] max:kDKABMaxVertPad def:kDKABDefaultPadTop stack:stack];
    [self addDimensionKey:kDKABPadBottomKey title:self.dimensionTitles[kDKABPadBottomKey] max:kDKABMaxVertPad def:kDKABDefaultPadBottom stack:stack];
    [self addDimensionKey:kDKABPadLeftKey title:self.dimensionTitles[kDKABPadLeftKey] max:kDKABMaxHorizPad def:kDKABDefaultPadLeft stack:stack];
    [self addDimensionKey:kDKABPadRightKey title:self.dimensionTitles[kDKABPadRightKey] max:kDKABMaxHorizPad def:kDKABDefaultPadRight stack:stack];

    id alphaValue = DKABPreferences()[@"BadgeAlpha"];
    self.alphaSlider = [[UISlider alloc] initWithFrame:CGRectZero];
    self.alphaSlider.minimumValue = 0.0;
    self.alphaSlider.maximumValue = 1.0;
    self.alphaSlider.value = [alphaValue respondsToSelector:@selector(floatValue)] ? [alphaValue floatValue] : kDKABDefaultAlpha;
    [self.alphaSlider addTarget:self action:@selector(alphaChanged:) forControlEvents:UIControlEventValueChanged];
    self.alphaLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.alphaLabel.textColor = [UIColor blackColor];
    self.alphaLabel.text = [NSString stringWithFormat:@"透明度  %.0f%%", self.alphaSlider.value * 100.0];
    [stack addArrangedSubview:self.alphaLabel];
    [stack addArrangedSubview:self.alphaSlider];
}

- (void)closeSettings { [self.view endEditing:YES]; [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)saveTitle {
    NSString *t = [self.titleField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    DKABWriteSetting(@"CustomTitle", t.length ? t : nil);
}
- (void)alphaChanged:(UISlider *)slider {
    DKABWriteSetting(@"BadgeAlpha", @(slider.value));
    self.alphaLabel.text = [NSString stringWithFormat:@"透明度  %.0f%%", slider.value * 100.0];
}
- (void)chooseIcon {
    PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] init];
    cfg.filter = [PHPickerFilter imagesFilter];
    cfg.selectionLimit = 1;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:cfg];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!results.count) return;
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (![provider canLoadObjectOfClass:[UIImage class]]) return;
    [provider loadObjectOfClass:[UIImage class] completionHandler:^(id<NSItemProviderReading> obj, NSError *err) {
        if (err || ![obj isKindOfClass:[UIImage class]]) return;
        UIImage *image = (UIImage *)obj;
        CGFloat side = MIN(image.size.width, image.size.height);
        if (side <= 0.0) return;
        CGSize sz = CGSizeMake(512.0, 512.0);
        CGFloat scale = sz.width / side;
        CGSize drawSize = CGSizeMake(image.size.width * scale, image.size.height * scale);
        CGRect rect = CGRectMake((sz.width - drawSize.width) / 2.0, (sz.height - drawSize.height) / 2.0, drawSize.width, drawSize.height);
        UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
        fmt.scale = 1.0;
        fmt.opaque = NO;
        UIImage *norm = [[[UIGraphicsImageRenderer alloc] initWithSize:sz format:fmt] imageWithActions:^(__unused id c) {
            [image drawInRect:rect];
        }];
        NSData *data = UIImagePNGRepresentation(norm);
        if (!data.length || data.length > 5 * 1024 * 1024) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            DKABWriteSetting(@"CustomIconPath", nil);
            DKABWriteSetting(@"CustomIconData", data);
            self.iconPreview.image = norm;
        });
    }];
}
- (void)clearIcon {
    DKABWriteSetting(@"CustomIconData", nil);
    DKABWriteSetting(@"CustomIconPath", nil);
    self.iconPreview.image = DKABAppIcon([NSBundle mainBundle]);
}
- (void)chooseColor {
    self.choosingTextColor = NO;
    UIColorPickerViewController *p = [[UIColorPickerViewController alloc] init];
    p.title = @"药丸背景颜色"; p.supportsAlpha = NO; p.selectedColor = DKABBackgroundColor(DKABPreferences()); p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}
- (void)chooseTextColor {
    self.choosingTextColor = YES;
    UIColorPickerViewController *p = [[UIColorPickerViewController alloc] init];
    p.title = @"文字颜色"; p.supportsAlpha = NO; p.selectedColor = DKABTextColor(DKABPreferences()); p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}
- (void)colorPickerViewController:(__unused UIColorPickerViewController *)picker didSelectColor:(UIColor *)color continuously:(__unused BOOL)continuously {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return;
    NSString *hex = [NSString stringWithFormat:@"#%02X%02X%02X", (unsigned)round(r * 255), (unsigned)round(g * 255), (unsigned)round(b * 255)];
    DKABWriteSetting(self.choosingTextColor ? @"BadgeTextColor" : @"BadgeColor", hex);
    [self configureColorButton:(self.choosingTextColor ? self.textColorButton : self.colorButton)
                        forKey:(self.choosingTextColor ? @"BadgeTextColor" : @"BadgeColor")];
}
- (void)resetAppearance {
    DKABResetSettings();
    self.titleField.text = @"";
    self.iconPreview.image = DKABAppIcon([NSBundle mainBundle]);
    self.alphaSlider.value = kDKABDefaultAlpha;
    self.alphaLabel.text = [NSString stringWithFormat:@"透明度  %.0f%%", kDKABDefaultAlpha * 100.0];
    [self configureColorButton:self.colorButton forKey:@"BadgeColor"];
    [self configureColorButton:self.textColorButton forKey:@"BadgeTextColor"];
}

@end

#pragma mark - 药丸挂载与刷新

static void DKABRemoveBadge(void) {
    if (gDKABBadgeView) {
        [gDKABBadgeView removeFromSuperview];
        gDKABBadgeView = nil;
    }
    gDKABStackView = nil;
    gDKABHeightConstraint = nil;
    gDKABTopConstraint = nil;
    gDKABBottomConstraint = nil;
    gDKABLeadingConstraint = nil;
    gDKABTrailingConstraint = nil;
    gDKABInjected = NO;
}

static void DKABApplyLayout(NSDictionary<NSString *, id> *prefs) {
    if (!gDKABBadgeView || !gDKABStackView || !gDKABHeightConstraint) return;
    CGFloat spacing = DKABLayoutValue(prefs, kDKABSpacingKey, kDKABDefaultSpacing, kDKABMaxSpacing);
    CGFloat padTop = DKABLayoutValue(prefs, kDKABPadTopKey, kDKABDefaultPadTop, kDKABMaxVertPad);
    CGFloat padBottom = DKABLayoutValue(prefs, kDKABPadBottomKey, kDKABDefaultPadBottom, kDKABMaxVertPad);
    CGFloat padLeft = DKABLayoutValue(prefs, kDKABPadLeftKey, kDKABDefaultPadLeft, kDKABMaxHorizPad);
    CGFloat padRight = DKABLayoutValue(prefs, kDKABPadRightKey, kDKABDefaultPadRight, kDKABMaxHorizPad);
    CGFloat h = kDKABIconSize + padTop + padBottom;

    gDKABStackView.spacing = spacing;
    gDKABTopConstraint.constant = padTop;
    gDKABBottomConstraint.constant = -padBottom;
    gDKABLeadingConstraint.constant = padLeft;
    gDKABTrailingConstraint.constant = -padRight;
    gDKABHeightConstraint.constant = h;
    gDKABBadgeView.layer.cornerRadius = h / 2.0;
    [gDKABBadgeView.superview setNeedsLayout];
    [gDKABBadgeView.superview layoutIfNeeded];
}

static BOOL DKABInstallIntoWindow(UIWindow *window) {
    if (!window || !DKABEnabled()) return NO;
    UIView *existing = [window viewWithTag:kDKAppBadgeTag];
    if (existing) {
        gDKABBadgeView = existing;
        gDKABInjected = YES;
        return YES;
    }
    if (window.bounds.size.width < 1.0 || window.bounds.size.height < 1.0 || DKABIsLandscape(window)) return NO;

    UIEdgeInsets insets = window.safeAreaInsets;
    NSDictionary<NSString *, id> *prefs = DKABPreferences();
    CGFloat spacing = DKABLayoutValue(prefs, kDKABSpacingKey, kDKABDefaultSpacing, kDKABMaxSpacing);
    CGFloat padTop = DKABLayoutValue(prefs, kDKABPadTopKey, kDKABDefaultPadTop, kDKABMaxVertPad);
    CGFloat padBottom = DKABLayoutValue(prefs, kDKABPadBottomKey, kDKABDefaultPadBottom, kDKABMaxVertPad);
    CGFloat padLeft = DKABLayoutValue(prefs, kDKABPadLeftKey, kDKABDefaultPadLeft, kDKABMaxHorizPad);
    CGFloat padRight = DKABLayoutValue(prefs, kDKABPadRightKey, kDKABDefaultPadRight, kDKABMaxHorizPad);
    CGFloat h = kDKABIconSize + padTop + padBottom;

    UIView *badge = [[UIView alloc] initWithFrame:CGRectZero];
    badge.tag = kDKAppBadgeTag;
    badge.backgroundColor = DKABBackgroundColor(prefs);
    badge.layer.cornerRadius = h / 2.0;
    badge.layer.masksToBounds = YES;
    badge.translatesAutoresizingMaskIntoConstraints = NO;
    badge.isAccessibilityElement = NO;
    badge.userInteractionEnabled = NO;

    NSBundle *bundle = [NSBundle mainBundle];
    UIImageView *iconView = [[UIImageView alloc] initWithImage:DKABBadgeIcon(bundle, prefs)];
    iconView.tag = kDKAppBadgeIconTag;
    iconView.contentMode = UIViewContentModeScaleAspectFill;
    iconView.layer.cornerRadius = kDKABIconCorner;
    iconView.clipsToBounds = YES;
    iconView.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.tag = kDKAppBadgeTitleTag;
    label.text = DKABBadgeText(bundle, prefs);
    label.font = [UIFont systemFontOfSize:kDKABFontSize weight:UIFontWeightMedium];
    label.textColor = DKABTextColor(prefs);
    label.numberOfLines = 1;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [label setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [label setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[iconView, label]];
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.spacing = spacing;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [badge addSubview:stack];
    [window addSubview:badge];

    CGFloat topConstant = (insets.top > kDKABIslandThreshold) ? kDKABTopIsland : kDKABTopNormal;
    gDKABTopConstraint = [stack.topAnchor constraintEqualToAnchor:badge.topAnchor constant:padTop];
    gDKABBottomConstraint = [stack.bottomAnchor constraintEqualToAnchor:badge.bottomAnchor constant:-padBottom];
    gDKABLeadingConstraint = [stack.leadingAnchor constraintEqualToAnchor:badge.leadingAnchor constant:padLeft];
    gDKABTrailingConstraint = [stack.trailingAnchor constraintEqualToAnchor:badge.trailingAnchor constant:-padRight];
    gDKABHeightConstraint = [badge.heightAnchor constraintEqualToConstant:h];

    NSMutableArray<NSLayoutConstraint *> *cs = [@[
        [iconView.widthAnchor constraintEqualToConstant:kDKABIconSize],
        [iconView.heightAnchor constraintEqualToConstant:kDKABIconSize],
        gDKABTopConstraint, gDKABBottomConstraint, gDKABLeadingConstraint, gDKABTrailingConstraint,
        [badge.centerXAnchor constraintEqualToAnchor:window.centerXAnchor],
        [badge.topAnchor constraintEqualToAnchor:window.topAnchor constant:topConstant],
        gDKABHeightConstraint,
    ] mutableCopy];
    if (insets.top >= kDKABNotchThreshold) {
        [cs addObject:[badge.widthAnchor constraintLessThanOrEqualToConstant:kDKABWidthCapNotch]];
    } else {
        [cs addObject:[badge.widthAnchor constraintLessThanOrEqualToAnchor:window.widthAnchor multiplier:kDKABWidthRatio]];
    }
    [NSLayoutConstraint activateConstraints:cs];

    badge.alpha = 0.0;
    [UIView animateWithDuration:kDKABFadeDuration animations:^{ badge.alpha = 1.0; }];
    gDKABBadgeView = badge;
    gDKABStackView = stack;
    gDKABInjected = YES;
    gDKABRetryCount = 0;
    return YES;
}

static void DKABRetry(void) {
    if (gDKABInjected || gDKABRetryCount >= kDKABMaxRetry || !DKABEnabled()) return;
    gDKABRetryCount++;
    static const double delays[] = {0.05, 0.1, 0.2, 0.3, 0.5, 0.8, 1.0, 1.5};
    NSUInteger idx = MIN(gDKABRetryCount - 1, sizeof(delays) / sizeof(delays[0]) - 1);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[idx] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DKABAttempt();
    });
}

static void DKABAttempt(void) {
    if (gDKABInjected || !DKABEnabled()) return;
    UIWindow *window = DKABKeyWindow();
    if (!window) { DKABRetry(); return; }
    if (DKABIsLandscape(window)) return;
    if (!DKABInstallIntoWindow(window)) DKABRetry();
}

void DKAppBadgeRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKAppBadgeRefresh(); });
        return;
    }
    if (!DKABEnabled()) {
        DKABRemoveBadge();
        return;
    }
    UIWindow *window = DKABKeyWindow();
    if (!window) return;
    if (DKABIsLandscape(window)) { DKABRemoveBadge(); return; }

    UIView *badge = gDKABBadgeView;
    if (badge && badge.superview == window) {
        NSDictionary<NSString *, id> *prefs = DKABPreferences();
        badge.backgroundColor = DKABBackgroundColor(prefs);
        UIImageView *iconView = (UIImageView *)[badge viewWithTag:kDKAppBadgeIconTag];
        if ([iconView isKindOfClass:[UIImageView class]]) iconView.image = DKABBadgeIcon([NSBundle mainBundle], prefs);
        UILabel *titleView = (UILabel *)[badge viewWithTag:kDKAppBadgeTitleTag];
        if ([titleView isKindOfClass:[UILabel class]]) {
            titleView.text = DKABBadgeText([NSBundle mainBundle], prefs);
            titleView.textColor = DKABTextColor(prefs);
        }
        DKABApplyLayout(prefs);
        [window bringSubviewToFront:badge];
        return;
    }
    DKABRemoveBadge();
    gDKABRetryCount = 0;
    DKABAttempt();
}

void DKAppBadgePresentSettings(UIViewController *presenter) {
    if (!presenter) return;
    DKAppBadgeSettingsViewController *vc = [[DKAppBadgeSettingsViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [presenter presentViewController:nav animated:YES completion:nil];
}

%hook UIWindow

- (void)didAddSubview:(UIView *)subview {
    %orig;
    if (DKABEnabled() && !gDKABInjected) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKABAttempt(); });
    }
}

%end

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    DKSettingsRegister(DKKeyAppBadgeEnabled, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKSettingsWithInfo(
            DKMakeSwitch(DKKeyAppBadgeEnabled, @"顶部信息胶囊", @"在屏幕顶部刘海/灵动岛下方显示应用图标与名称，可自定义图标、配色与内边距。"),
            @"支持横屏自动隐藏与竖屏恢复。");
        return DKSettingsOnChange(item, ^{ DKAppBadgeRefresh(); });
    });

    DKSettingsRegister(DKKeyAppBadgePage, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(DKKeyAppBadgePage, @"信息胶囊外观设置", @"图标、名称、颜色与边距",
                                                 ^(__unused AWESettingItemModel *m, UIViewController *presenter) {
            DKAppBadgePresentSettings(presenter);
        });
        return DKSettingsWithoutBackup(item);
    });

    %init;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    for (NSNotificationName name in @[
        UIApplicationDidFinishLaunchingNotification,
        UIApplicationDidBecomeActiveNotification,
        UIWindowDidBecomeKeyNotification,
        UIApplicationDidChangeStatusBarOrientationNotification,
        UIDeviceOrientationDidChangeNotification,
        kDKABPrefsChangedNotif
    ]) {
        [nc addObserverForName:name object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *note) {
            DKAppBadgeRefresh();
        }];
    }
}

// DKProgressPet.xm — 在视频进度条当前进度点上方绘制并驱动奔跑小宠物动画。

#import "DKProgressPet.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"

#import <PhotosUI/PhotosUI.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <objc/runtime.h>

typedef NS_ENUM(NSInteger, DKProgressPetStyle) {
    DKProgressPetStyleCat = 0,
    DKProgressPetStyleDog = 1,
    DKProgressPetStyleStar = 2,
    DKProgressPetStyleCustom = 3,
};

static char kDKProgressPetViewKey;
static char kDKSliderPetKey;
static const CGFloat kDKPetSize = 18.0;
static const long long kDKPetProgressStateWakeup = 2; // 与 DKProgressTime.xm 一致：暂停/拖动唤醒态
static NSHashTable<UIView *> *gDKProgressPetContainers;
static NSString *const kDKPetCustomImageFile = @"progress_pet_custom.png";

static AWEDProgressCoreContainer *DKPetProgressCore(AWEFeedProgressSlider *slider) {
    if (!slider || ![slider respondsToSelector:@selector(progressSliderDelegate)]) return nil;
    id delegate = slider.progressSliderDelegate;
    return [delegate isKindOfClass:NSClassFromString(@"AWEDProgressCoreContainer")] ? delegate : nil;
}

static NSString *DKProgressPetCustomPath(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *dir = [docs stringByAppendingPathComponent:@"DYKiller"];
    return [dir stringByAppendingPathComponent:kDKPetCustomImageFile];
}

static UIImage *DKDrawCatFrame(NSUInteger step) {
    CGSize size = CGSizeMake(24.0, 24.0);
    UIGraphicsImageRendererFormat *fmt = UIGraphicsImageRendererFormat.preferredFormat;
    fmt.opaque = NO;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt] imageWithActions:^(__unused UIGraphicsImageRendererContext *ctx) {
        CGFloat bob = (step % 2 == 0) ? 0.0 : -1.2;
        UIColor *outline = [UIColor colorWithRed:0.18 green:0.18 blue:0.24 alpha:0.92];
        UIColor *white = [UIColor colorWithWhite:1.0 alpha:0.98];
        UIColor *pink = [UIColor colorWithRed:1.0 green:0.68 blue:0.78 alpha:0.95];

        // 尾巴（上翘摆动）
        UIBezierPath *tail = [UIBezierPath bezierPath];
        [tail moveToPoint:CGPointMake(6.2, 16.5 + bob)];
        [tail addQuadCurveToPoint:CGPointMake(2.0, (step % 2 == 0) ? 10.2 : 12.6)
                     controlPoint:CGPointMake(2.6, 16.0 + bob)];
        tail.lineWidth = 3.0;
        tail.lineCapStyle = kCGLineCapRound;
        [outline setStroke];
        [tail stroke];
        tail.lineWidth = 1.6;
        [white setStroke];
        [tail stroke];

        // 四只奔跑小脚
        CGFloat legShift = (step % 2 == 0) ? 1.6 : -1.6;
        UIBezierPath *leg1 = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(6.8 + legShift, 18.0 + bob, 2.6, 3.6) cornerRadius:1.3];
        UIBezierPath *leg2 = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(13.6 - legShift, 18.0 + bob, 2.6, 3.6) cornerRadius:1.3];
        [white setFill]; [outline setStroke];
        leg1.lineWidth = 0.9; leg2.lineWidth = 0.9;
        [leg1 fill]; [leg1 stroke];
        [leg2 fill]; [leg2 stroke];

        // 身体（圆润白猫）
        UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(5.6, 12.2 + bob, 11.4, 7.2) cornerRadius:3.6];
        body.lineWidth = 1.0;
        [white setFill]; [outline setStroke];
        [body fill]; [body stroke];

        // 尖耳朵 + 粉红内耳
        UIBezierPath *ear1 = [UIBezierPath bezierPath];
        [ear1 moveToPoint:CGPointMake(11.0, 7.6 + bob)];
        [ear1 addLineToPoint:CGPointMake(11.8, 3.4 + bob)];
        [ear1 addLineToPoint:CGPointMake(14.8, 6.4 + bob)];
        [ear1 closePath];
        ear1.lineWidth = 1.0;
        [white setFill]; [outline setStroke]; [ear1 fill]; [ear1 stroke];

        UIBezierPath *ear2 = [UIBezierPath bezierPath];
        [ear2 moveToPoint:CGPointMake(15.8, 6.4 + bob)];
        [ear2 addLineToPoint:CGPointMake(18.8, 3.4 + bob)];
        [ear2 addLineToPoint:CGPointMake(19.6, 7.6 + bob)];
        [ear2 closePath];
        ear2.lineWidth = 1.0;
        [white setFill]; [outline setStroke]; [ear2 fill]; [ear2 stroke];

        // 头部
        UIBezierPath *head = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(10.4, 5.6 + bob, 9.8, 8.6)];
        head.lineWidth = 1.0;
        [white setFill]; [outline setStroke];
        [head fill]; [head stroke];

        // 粉红小腮红
        [pink setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(13.2, 10.8 + bob, 2.2, 1.3)] fill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(18.0, 10.8 + bob, 1.8, 1.3)] fill];

        // 眼睛
        [outline setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(14.8, 8.8 + bob, 1.4, 1.8)] fill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(17.8, 8.8 + bob, 1.4, 1.8)] fill];
    }];
}

static UIImage *DKDrawDogFrame(NSUInteger step) {
    CGSize size = CGSizeMake(24.0, 24.0);
    UIGraphicsImageRendererFormat *fmt = UIGraphicsImageRendererFormat.preferredFormat;
    fmt.opaque = NO;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt] imageWithActions:^(__unused UIGraphicsImageRendererContext *ctx) {
        CGFloat bob = (step % 2 == 0) ? 0.0 : -1.3;
        UIColor *outline = [UIColor colorWithRed:0.32 green:0.18 blue:0.08 alpha:0.92];
        UIColor *fur = [UIColor colorWithRed:0.99 green:0.81 blue:0.46 alpha:1.0];
        UIColor *ear = [UIColor colorWithRed:0.78 green:0.46 blue:0.20 alpha:1.0];
        CGFloat legShift = (step % 2 == 0) ? 1.5 : -1.5;

        UIBezierPath *leg1 = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(6.6 + legShift, 18.0 + bob, 2.6, 3.6) cornerRadius:1.3];
        UIBezierPath *leg2 = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(13.8 - legShift, 18.0 + bob, 2.6, 3.6) cornerRadius:1.3];
        [fur setFill]; [outline setStroke];
        leg1.lineWidth = 0.9; leg2.lineWidth = 0.9;
        [leg1 fill]; [leg1 stroke];
        [leg2 fill]; [leg2 stroke];

        UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(5.5, 12.2 + bob, 11.8, 7.0) cornerRadius:3.5];
        body.lineWidth = 1.0;
        [fur setFill]; [outline setStroke]; [body fill]; [body stroke];

        UIBezierPath *head = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(10.8, 5.6 + bob, 9.6, 8.6)];
        head.lineWidth = 1.0;
        [fur setFill]; [outline setStroke]; [head fill]; [head stroke];

        UIBezierPath *earPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(10.6, 6.2 + bob, 3.4, 5.6) cornerRadius:1.7];
        earPath.lineWidth = 0.9;
        [ear setFill]; [outline setStroke]; [earPath fill]; [earPath stroke];

        [outline setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(16.6, 8.6 + bob, 1.6, 1.7)] fill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(19.0, 9.8 + bob, 1.8, 1.5)] fill];
    }];
}

static UIImage *DKDrawStarFrame(NSUInteger step) {
    CGSize size = CGSizeMake(24.0, 24.0);
    UIGraphicsImageRendererFormat *fmt = UIGraphicsImageRendererFormat.preferredFormat;
    fmt.opaque = NO;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt] imageWithActions:^(__unused UIGraphicsImageRendererContext *ctx) {
        CGFloat bob = (step % 2 == 0) ? 0.0 : -1.2;
        CGPoint c = CGPointMake(12.0, 12.6 + bob);
        // 柔和星光光晕
        [[UIColor colorWithRed:1.0 green:0.90 blue:0.45 alpha:0.28] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(c.x - 9.5, c.y - 9.5, 19.0, 19.0)] fill];

        UIBezierPath *star = [UIBezierPath bezierPath];
        for (int i = 0; i < 10; i++) {
            CGFloat r = (i % 2 == 0) ? 7.6 : 4.2;
            CGFloat angle = -M_PI_2 + i * (M_PI / 5.0) + (step % 2 == 0 ? 0.0 : 0.08);
            CGPoint p = CGPointMake(c.x + r * cos(angle), c.y + r * sin(angle));
            if (i == 0) [star moveToPoint:p]; else [star addLineToPoint:p];
        }
        [star closePath];
        star.lineJoinStyle = kCGLineJoinRound;
        star.lineWidth = 1.0;
        [[UIColor colorWithRed:1.0 green:0.88 blue:0.38 alpha:1.0] setFill];
        [[UIColor colorWithRed:0.86 green:0.56 blue:0.10 alpha:0.9] setStroke];
        [star fill];
        [star stroke];

        // 萌系小眼睛
        [[UIColor colorWithRed:0.30 green:0.18 blue:0.05 alpha:1.0] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(c.x - 2.6, c.y - 1.0, 1.3, 1.6)] fill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(c.x + 1.3, c.y - 1.0, 1.3, 1.6)] fill];
    }];
}

static NSArray<UIImage *> *DKPetFramesForStyle(DKProgressPetStyle style) {
    if (style == DKProgressPetStyleCustom) {
        NSData *data = [NSData dataWithContentsOfFile:DKProgressPetCustomPath()];
        UIImage *img = data ? [UIImage imageWithData:data] : nil;
        if (img) return @[img];
    }
    static NSArray<UIImage *> *cat, *dog, *star;
    if (style == DKProgressPetStyleDog) {
        if (!dog) dog = @[DKDrawDogFrame(0), DKDrawDogFrame(1)];
        return dog;
    }
    if (style == DKProgressPetStyleStar) {
        if (!star) star = @[DKDrawStarFrame(0), DKDrawStarFrame(1)];
        return star;
    }
    if (!cat) cat = @[DKDrawCatFrame(0), DKDrawCatFrame(1)];
    return cat;
}

@interface DKProgressPetView : UIImageView
@property (nonatomic, weak) AWEFeedProgressSlider *slider;
@property (nonatomic) double fallbackRatio;
@property (nonatomic) BOOL wakeup;
@property (nonatomic) BOOL syncScheduled;
@property (nonatomic) BOOL animationActive;
- (void)scheduleSync;
- (void)syncPositionAndStyle;
@end

// 宿主滑块的 value 按实际类型装箱。无法取得归一化值时使用播放器时间。
static double DKPetSliderRatio(AWEFeedProgressSlider *slider, double fallback) {
    if (![slider respondsToSelector:@selector(value)]) return fallback;
    id value = [slider valueForKey:@"value"];
    if (![value isKindOfClass:NSNumber.class]) return fallback;
    double raw = [value doubleValue];
    return isfinite(raw) && raw >= 0 && raw <= 1 ? raw : fallback;
}

@implementation DKProgressPetView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.contentMode = UIViewContentModeScaleAspectFit;
        self.clipsToBounds = NO;
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOffset = CGSizeMake(0, 1);
        self.layer.shadowOpacity = 0.28;
        self.layer.shadowRadius = 2.0;
        [self reloadFrames];
    }
    return self;
}

- (void)reloadFrames {
    DKProgressPetStyle style = (DKProgressPetStyle)DKPrefInteger(DKKeyProgressPetStyle);
    NSArray<UIImage *> *frames = DKPetFramesForStyle(style);
    [self stopAnimating];
    [self.layer removeAnimationForKey:@"DKPetBob"];
    _animationActive = NO;
    self.image = frames.firstObject;
    self.animationImages = frames.count > 1 ? frames : nil;
    self.animationDuration = 0.44;
    [self syncAnimation];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self syncAnimation];
    [self scheduleSync];
}

- (void)setWakeup:(BOOL)wakeup {
    if (_wakeup == wakeup) return;
    _wakeup = wakeup;
    [self scheduleSync];
}

- (void)syncAnimation {
    BOOL visible = self.window != nil;
    for (UIView *v = self; visible && v; v = v.superview) {
        visible = !v.hidden && v.layer.opacity > 0.01;
    }
    if (_animationActive == visible) return;
    _animationActive = visible;
    if (!visible) {
        [self stopAnimating];
        [self.layer removeAnimationForKey:@"DKPetBob"];
    } else if (self.animationImages.count) {
        if (!self.isAnimating) [self startAnimating];
    } else if (![self.layer animationForKey:@"DKPetBob"]) {
        CABasicAnimation *bob = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
        bob.fromValue = @0;
        bob.toValue = @(-1.8);
        bob.duration = 0.22;
        bob.autoreverses = YES;
        bob.repeatCount = HUGE_VALF;
        [self.layer addAnimation:bob forKey:@"DKPetBob"];
    }
}

- (void)scheduleSync {
    if (_syncScheduled || !self.window) return;
    _syncScheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.syncScheduled) [self syncPositionAndStyle];
    });
}

- (void)syncPositionAndStyle {
    _syncScheduled = NO;
    AWEFeedProgressSlider *slider = self.slider;
    UIView *container = self.superview;
    if (!slider || !container || ![slider isDescendantOfView:container] || CGRectIsEmpty(slider.bounds)) {
        if (!self.hidden) {
            self.hidden = YES;
            [self syncAnimation];
        }
        return;
    }

    double ratio = DKPetSliderRatio(slider, _fallbackRatio);
    UIView *track = [slider respondsToSelector:@selector(sliderRightView)] ? slider.sliderRightView : nil;
    BOOL hasTrack = [track isDescendantOfView:slider] && !CGRectIsEmpty(track.bounds);
    UIView *source = hasTrack ? track : slider;
    CGRect bounds = source.bounds;
    CGFloat x = CGRectGetMinX(bounds) + CGRectGetWidth(bounds) * ratio;
    CGFloat y = hasTrack ? CGRectGetMidY(bounds) : CGRectGetMaxY(bounds) - 1.5;
    CGPoint tip = [source convertPoint:CGPointMake(x, y) toView:container];
    CGPoint center = CGPointMake(tip.x, tip.y - kDKPetSize * 0.44);
    if (!CGPointEqualToPoint(self.center, center)) self.center = center;
    AWEDProgressCoreContainer *core = DKPetProgressCore(slider);
    BOOL stableTransparent = !_wakeup && core && [core respondsToSelector:@selector(shouldTransparentProgressSliderOnStableState)]
        && [core shouldTransparentProgressSliderOnStableState];
    CGFloat alpha = stableTransparent ? 1.0 : slider.alpha;
    BOOL hidden = slider.hidden || DKPrefBool(DKKeyHideVideoProgress);
    for (UIView *v = slider.superview; v != container; v = v.superview) {
        hidden |= v.hidden;
        alpha *= v.alpha;
    }
    if (self.hidden != hidden) self.hidden = hidden;
    if (self.alpha != alpha) self.alpha = alpha;
    [self syncAnimation];
}

@end

static AWEFeedProgressSlider *DKPetSliderIn(UIView *view) {
    Class sliderClass = NSClassFromString(@"AWEFeedProgressSlider");
    Class containerClass = NSClassFromString(@"AWEDPlayerProgressContainerView");
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:sliderClass]) return (AWEFeedProgressSlider *)sub;
    }
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:containerClass]) continue;
        AWEFeedProgressSlider *found = DKPetSliderIn(sub);
        if (found) return found;
    }
    return nil;
}

static DKProgressPetView *DKPetForSlider(AWEFeedProgressSlider *slider) {
    return objc_getAssociatedObject(slider, &kDKSliderPetKey);
}

static void DKPetUnbind(DKProgressPetView *pet) {
    AWEFeedProgressSlider *slider = pet.slider;
    if (slider && DKPetForSlider(slider) == pet) {
        objc_setAssociatedObject(slider, &kDKSliderPetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    pet.slider = nil;
}

static double DKPetPlaybackRatio(AWEDProgressCoreContainer *core, double elapsed, double duration) {
    double milliseconds = [core respondsToSelector:@selector(videoDuration)] ? [core videoDuration] : 0.0;
    double seconds = isfinite(milliseconds) && milliseconds > 0 ? milliseconds / 1000.0 : duration;
    if (!isfinite(seconds) || seconds <= 0 || !isfinite(elapsed)) return 0;
    return MAX(0.0, MIN(1.0, elapsed / seconds));
}

void DKProgressPetLayoutContainer(UIView *container) {
    if (!container) return;
    if (!gDKProgressPetContainers) gDKProgressPetContainers = [NSHashTable weakObjectsHashTable];
    [gDKProgressPetContainers addObject:container];

    DKProgressPetView *pet = objc_getAssociatedObject(container, &kDKProgressPetViewKey);
    AWEFeedProgressSlider *slider = DKPrefBool(DKKeyProgressPet) ? DKPetSliderIn(container) : nil;
    if (!slider) {
        if (pet) {
            DKPetUnbind(pet);
            [pet removeFromSuperview];
            objc_setAssociatedObject(container, &kDKProgressPetViewKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!pet) {
        pet = [[DKProgressPetView alloc] initWithFrame:CGRectMake(0, 0, kDKPetSize, kDKPetSize)];
        objc_setAssociatedObject(container, &kDKProgressPetViewKey, pet, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [container addSubview:pet];
    }
    if (pet.slider != slider) {
        DKPetUnbind(pet);
        pet.slider = slider;
        objc_setAssociatedObject(slider, &kDKSliderPetKey, pet, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        AWEDProgressCoreContainer *core = DKPetProgressCore(slider);
        double elapsed = [core respondsToSelector:@selector(lastProgressDuration)] ? [core lastProgressDuration] : 0.0;
        pet.fallbackRatio = DKPetPlaybackRatio(core, elapsed, 0.0);
        AWEDProgressStateChangeContainer *state = [core respondsToSelector:@selector(stateChangeContainer)] ? [core stateChangeContainer] : nil;
        pet.wakeup = [state respondsToSelector:@selector(currentState)] && [state currentState] == kDKPetProgressStateWakeup;
    }
    [pet syncPositionAndStyle];
    if (container.subviews.lastObject != pet) [container bringSubviewToFront:pet];
}

void DKProgressPetRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKProgressPetRefresh(); });
        return;
    }
    for (UIView *container in gDKProgressPetContainers.allObjects) {
        DKProgressPetView *pet = objc_getAssociatedObject(container, &kDKProgressPetViewKey);
        if (pet) [pet reloadFrames];
        DKProgressPetLayoutContainer(container);
    }
}

%hook AWEDProgressCoreContainer

- (void)updateProgressSliderWithTime:(double)time totalDuration:(double)duration {
    %orig;
    DKProgressPetView *pet = DKPetForSlider(self.progressSlider);
    if (pet) {
        pet.fallbackRatio = DKPetPlaybackRatio(self, time, duration);
        [pet scheduleSync];
    }
}

- (void)setProgressState:(long long)state {
    %orig;
    DKProgressPetView *pet = DKPetForSlider(self.progressSlider);
    if (pet) pet.wakeup = (state == kDKPetProgressStateWakeup);
}

%end

%hook AWEFeedProgressSlider

- (void)layoutSubviews {
    %orig;
    [DKPetForSlider(self) scheduleSync];
}

- (void)setFrame:(CGRect)frame {
    %orig;
    [DKPetForSlider(self) scheduleSync];
}

- (void)setAlpha:(CGFloat)alpha {
    %orig;
    [DKPetForSlider(self) scheduleSync];
}

- (void)setHidden:(BOOL)hidden {
    %orig;
    [DKPetForSlider(self) scheduleSync];
}

%end

%group DKProgressPetValueHooks
%hook AWEFeedProgressSlider

- (void)setValue:(float)value {
    %orig;
    DKProgressPetView *pet = DKPetForSlider(self);
    if (isfinite(value) && value >= 0 && value <= 1) pet.fallbackRatio = value;
    [pet scheduleSync];
}

%end
%end

@interface DKProgressPetPickerDelegate : NSObject <PHPickerViewControllerDelegate>
@property (nonatomic, copy) dispatch_block_t completion;
+ (instancetype)shared;
@end

@implementation DKProgressPetPickerDelegate
+ (instancetype)shared {
    static DKProgressPetPickerDelegate *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ d = [DKProgressPetPickerDelegate new]; });
    return d;
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!results.count) return;
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (![provider canLoadObjectOfClass:UIImage.class]) return;
    [provider loadObjectOfClass:UIImage.class completionHandler:^(id<NSItemProviderReading> obj, NSError *err) {
        if (err || ![obj isKindOfClass:UIImage.class]) return;
        UIImage *img = (UIImage *)obj;
        NSData *png = UIImagePNGRepresentation(img);
        if (!png.length) return;
        NSString *path = DKProgressPetCustomPath();
        [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent
                               withIntermediateDirectories:YES attributes:nil error:nil];
        [png writeToFile:path atomically:YES];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.completion) self.completion();
            DKProgressPetRefresh();
        });
    }];
}
@end

%ctor {
    DKSettingsRegister(DKKeyProgressPet, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKSettingsWithInfo(
            DKMakeSwitch(DKKeyProgressPet, @"进度条奔跑小宠物", @"在视频底部进度条当前位置上方显示奔跑动画小宠物，随播放进度实时移动。"),
            @"与「显示视频时长」完全兼容；短视频常态下同样可见，清屏状态下会自动隐藏。");
        return DKSettingsOnChange(item, ^{ DKProgressPetRefresh(); });
    });
    DKSettingsRegister(DKKeyProgressPetStyle, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyProgressPetStyle, @"宠物形象", @[ @"灵动萌猫", @"像素小狗", @"星光精灵", @"自定义图片" ]);
        return DKSettingsOnChange(item, ^{ DKProgressPetRefresh(); });
    });
    DKSettingsRegister(DKKeyProgressPetIcon, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(DKKeyProgressPetIcon, @"选择自定义宠物图片", @"从相册选图（透明底 PNG 最佳）",
                                                 ^(__unused AWESettingItemModel *m, UIViewController *presenter) {
            PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] init];
            cfg.filter = [PHPickerFilter imagesFilter];
            cfg.selectionLimit = 1;
            PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:cfg];
            [DKProgressPetPickerDelegate shared].completion = ^{
                [NSUserDefaults.standardUserDefaults setInteger:DKProgressPetStyleCustom forKey:DKKeyProgressPetStyle];
                DKSettingsReloadCurrentPage();
            };
            picker.delegate = [DKProgressPetPickerDelegate shared];
            [presenter presentViewController:picker animated:YES completion:nil];
        });
        return DKSettingsWithoutBackup(item);
    });
    %init;
    Method setter = class_getInstanceMethod(NSClassFromString(@"AWEFeedProgressSlider"), @selector(setValue:));
    if (setter && method_getNumberOfArguments(setter) == 3) {
        char argType[16], retType[16];
        method_getArgumentType(setter, 2, argType, sizeof(argType));
        method_getReturnType(setter, retType, sizeof(retType));
        if (argType[0] == 'f' && retType[0] == 'v') {
            %init(DKProgressPetValueHooks);
        }
    }
}

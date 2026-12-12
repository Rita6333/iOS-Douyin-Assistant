#import "DKMessageStudio.h"
#import <QuartzCore/QuartzCore.h>
#import <ImageIO/ImageIO.h>

static const NSUInteger DKStudioWallpaperMaximumBytes = 12 * 1024 * 1024;

static UIColor *DKStudioBackgroundColor(CGFloat red, CGFloat green, CGFloat blue) {
    return [UIColor colorWithRed:red green:green blue:blue alpha:1];
}

@interface DKStudioBackgroundView : UIView
@property(nonatomic, strong) UIImageView *photo;
@property(nonatomic, strong) UIView *shade;
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) NSString *path;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL gradientEnabled;
- (void)configChanged;
- (void)updatePalette;
@end

@implementation DKStudioBackgroundView
+ (Class)layerClass { return CAGradientLayer.class; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.clipsToBounds = YES;
        _photo = [UIImageView new];
        _photo.contentMode = UIViewContentModeScaleAspectFill;
        _photo.clipsToBounds = YES;
        [self addSubview:_photo];
        _shade = [UIView new];
        _shade.userInteractionEnabled = NO;
        _shade.hidden = YES;
        [self addSubview:_shade];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(configChanged)
            name:DKMessageStudioChangedNotification object:nil];
        [self configChanged];
    }
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    self.photo.frame = self.bounds;
    self.shade.frame = self.bounds;
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self updatePalette];
}
- (void)updatePalette {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    NSArray *colors;
    if (!self.gradientEnabled) {
        UIColor *surface = [UIColor.systemBackgroundColor resolvedColorWithTraitCollection:self.traitCollection];
        colors = @[(id)surface.CGColor, (id)surface.CGColor];
    } else if (dark) {
        colors = @[(id)DKStudioBackgroundColor(.10,.11,.17).CGColor,
            (id)DKStudioBackgroundColor(.08,.12,.18).CGColor,
            (id)DKStudioBackgroundColor(.11,.09,.14).CGColor];
    } else {
        colors = @[(id)DKStudioBackgroundColor(.94,.97,1).CGColor,
            (id)DKStudioBackgroundColor(.98,.95,1).CGColor,
            (id)DKStudioBackgroundColor(1,.94,.96).CGColor];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CAGradientLayer *gradient = (CAGradientLayer *)self.layer;
    gradient.colors = colors;
    gradient.startPoint = CGPointMake(0, 0);
    gradient.endPoint = CGPointMake(1, 1);
    [CATransaction commit];
    // Keep the native message text legible even over an opposite-tone photo.
    self.shade.backgroundColor = [UIColor colorWithWhite:dark ? 0 : 1 alpha:dark ? .70 : .80];
    self.shade.hidden = self.photo.image == nil;
}
- (void)configChanged {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self configChanged]; });
        return;
    }
    NSDictionary *config = DKMessageStudioConfig();
    NSString *account = [config[@"account"] isKindOfClass:NSString.class] ? config[@"account"] : @"";
    NSString *path = [config[@"wallpaper"] isKindOfClass:NSString.class] ? config[@"wallpaper"] : @"";
    if (!account.length || !path.isAbsolutePath) path = @"";
    BOOL changed = ![self.account isEqualToString:account] || ![self.path isEqualToString:path];
    self.account = account;
    self.path = path;
    self.gradientEnabled = !config[@"gradient"] || [config[@"gradient"] boolValue];
    NSUInteger generation = ++self.generation;
    // Account changes and removal must never retain the previous account's image.
    if (changed || !path.length) self.photo.image = nil;
    [self updatePalette];
    if (!path.length) return;

    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
            unsigned long long bytes = [attributes fileSize];
            NSData *data = nil;
            if ([attributes[NSFileType] isEqual:NSFileTypeRegular] && bytes && bytes <= DKStudioWallpaperMaximumBytes)
                data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
            CGImageSourceRef source = data.length && data.length <= DKStudioWallpaperMaximumBytes
                ? CGImageSourceCreateWithData((__bridge CFDataRef)data,
                    (__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache:@NO}) : NULL;
            CGImageRef thumbnail = source ? CGImageSourceCreateThumbnailAtIndex(source, 0,
                (__bridge CFDictionaryRef)@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                    (id)kCGImageSourceCreateThumbnailWithTransform:@YES,
                    (id)kCGImageSourceThumbnailMaxPixelSize:@2048,
                    (id)kCGImageSourceShouldCacheImmediately:@YES}) : NULL;
            UIImage *image = thumbnail ? [UIImage imageWithCGImage:thumbnail] : nil;
            if (thumbnail) CGImageRelease(thumbnail);
            if (source) CFRelease(source);
            dispatch_async(dispatch_get_main_queue(), ^{
                DKStudioBackgroundView *live = weakSelf;
                if (!live || live.generation != generation || ![live.account isEqualToString:account] || ![live.path isEqualToString:path]) return;
                NSDictionary *current = DKMessageStudioConfig();
                if (![current[@"account"] isEqual:account] || ![current[@"wallpaper"] isEqual:path]) {
                    [live configChanged];
                    return;
                }
                // A missing or invalid image removes the photo and its veil.
                live.photo.image = image;
                [live updatePalette];
            });
        }
    });
}
@end

UIView *DKMessageStudioMakeBackgroundView(void) {
    return [DKStudioBackgroundView new];
}

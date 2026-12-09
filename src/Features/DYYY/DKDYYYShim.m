#import "DKDYYYShim.h"

#import <ImageIO/ImageIO.h>
#import <objc/message.h>

BOOL DKCommentBlurCompatShouldBeActive(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (![defaults boolForKey:DKKeyCommentBlurCompat]) {
        return NO;
    }
    if (@available(iOS 26.0, *)) {
        if ([defaults boolForKey:DKKeyCommentGlass]) {
            return NO;
        }
    }
    return YES;
}

@implementation DKShimUtils

+ (nullable UIWindow *)getActiveWindow {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class]) continue;
            UIWindowScene *windowScene = (UIWindowScene *)scene;
            if (windowScene.activationState != UISceneActivationStateForegroundActive) continue;
            for (UIWindow *window in windowScene.windows) {
                if (window.isKeyWindow && !window.hidden) return window;
            }
            for (UIWindow *window in windowScene.windows) {
                if (!window.hidden && window.windowLevel == UIWindowLevelNormal) return window;
            }
        }
    }
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        if (window.isKeyWindow && !window.hidden) return window;
    }
    return UIApplication.sharedApplication.windows.firstObject;
}

+ (void)showToast:(nullable NSString *)text {
    if (text.length == 0) return;
    void (^present)(void) = ^{
        Class duxToast = NSClassFromString(@"DUXToast");
        SEL showText = NSSelectorFromString(@"showText:");
        if (duxToast && [duxToast respondsToSelector:showText]) {
            @try {
                ((void (*)(id, SEL, NSString *))objc_msgSend)(duxToast, showText, text);
                return;
            } @catch (__unused NSException *e) {
            }
        }

        UIWindow *window = [self getActiveWindow];
        if (!window) return;

        UILabel *label = [[UILabel alloc] init];
        label.text = text;
        label.textColor = UIColor.whiteColor;
        label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        label.textAlignment = NSTextAlignmentCenter;
        label.numberOfLines = 2;
        label.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.78];
        label.layer.cornerRadius = 14.0;
        label.layer.masksToBounds = YES;

        CGSize maxSize = CGSizeMake(CGRectGetWidth(window.bounds) - 64.0, 80.0);
        CGSize textSize = [label sizeThatFits:maxSize];
        CGFloat width = MIN(maxSize.width, textSize.width + 28.0);
        CGFloat height = MAX(32.0, textSize.height + 14.0);
        label.frame = CGRectMake((CGRectGetWidth(window.bounds) - width) * 0.5,
                                 CGRectGetHeight(window.bounds) * 0.16,
                                 width, height);
        label.alpha = 0.0;
        [window addSubview:label];

        [UIView animateWithDuration:0.18 animations:^{
            label.alpha = 1.0;
        } completion:^(__unused BOOL finished) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [UIView animateWithDuration:0.22 animations:^{
                    label.alpha = 0.0;
                } completion:^(__unused BOOL done) {
                    [label removeFromSuperview];
                }];
            });
        }];
    };

    if (NSThread.isMainThread) {
        present();
    } else {
        dispatch_async(dispatch_get_main_queue(), present);
    }
}

+ (BOOL)isDarkMode {
    UIWindow *window = [self getActiveWindow];
    if (window) {
        return window.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    }
    return UITraitCollection.currentTraitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}

+ (void)applyBlurEffectToView:(UIView *)view transparency:(float)userTransparency blurViewTag:(NSInteger)tag {
    if (!view) return;
    UIVisualEffectView *existing = nil;
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:UIVisualEffectView.class] && sub.tag == tag) {
            existing = (UIVisualEffectView *)sub;
            break;
        }
    }
    UIBlurEffectStyle style = [self isDarkMode] ? UIBlurEffectStyleDark : UIBlurEffectStyleLight;
    UIBlurEffect *effect = [UIBlurEffect effectWithStyle:style];
    if (!existing) {
        existing = [[UIVisualEffectView alloc] initWithEffect:effect];
        existing.tag = tag;
        existing.frame = view.bounds;
        existing.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        existing.userInteractionEnabled = NO;
        [view insertSubview:existing atIndex:0];
    } else {
        existing.effect = effect;
        existing.frame = view.bounds;
    }
    existing.alpha = MIN(MAX((CGFloat)userTransparency, 0.1), 1.0);
}

+ (BOOL)framesFromAnimatedData:(NSData *)data
                         scale:(CGFloat)scale
                        images:(NSArray<UIImage *> * _Nullable * _Nullable)images
                 totalDuration:(CGFloat * _Nullable)totalDuration {
    if (data.length == 0) return NO;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) return NO;
    size_t count = CGImageSourceGetCount(source);
    if (count == 0) {
        CFRelease(source);
        return NO;
    }
    NSMutableArray<UIImage *> *frames = [NSMutableArray arrayWithCapacity:count];
    CGFloat durationSum = 0.0;
    CGFloat imgScale = scale > 0.0 ? scale : UIScreen.mainScreen.scale;
    for (size_t i = 0; i < count; i++) {
        CGImageRef cgImg = CGImageSourceCreateImageAtIndex(source, i, NULL);
        if (!cgImg) continue;
        [frames addObject:[UIImage imageWithCGImage:cgImg scale:imgScale orientation:UIImageOrientationUp]];
        CGImageRelease(cgImg);

        CFDictionaryRef props = CGImageSourceCopyPropertiesAtIndex(source, i, NULL);
        NSTimeInterval frameDelay = 0.1;
        if (props) {
            NSDictionary *dict = (__bridge NSDictionary *)props;
            NSDictionary *gifDict = dict[(NSString *)kCGImagePropertyGIFDictionary];
            NSNumber *delay = gifDict[(NSString *)kCGImagePropertyGIFUnclampedDelayTime]
                ?: gifDict[(NSString *)kCGImagePropertyGIFDelayTime];
            if ([delay isKindOfClass:NSNumber.class] && delay.doubleValue > 0.01) {
                frameDelay = delay.doubleValue;
            }
            CFRelease(props);
        }
        durationSum += frameDelay;
    }
    CFRelease(source);
    if (frames.count == 0) return NO;
    if (images) *images = [frames copy];
    if (totalDuration) *totalDuration = MAX(durationSum, 0.1);
    return YES;
}

@end

@implementation DKShimFullscreen

+ (BOOL)usesRecommendedLayoutForController:(nullable UIViewController *)controller {
    for (NSUInteger depth = 0; controller && depth < 8; depth++, controller = controller.parentViewController) {
        if ([controller respondsToSelector:@selector(referString)]) {
            NSString *refer = ((id (*)(id, SEL))objc_msgSend)(controller, @selector(referString));
            if ([refer isKindOfClass:NSString.class] && refer.length > 0) {
                return [refer isEqualToString:@"homepage_hot"];
            }
        }
    }
    return NO;
}

+ (void)commentController:(__unused UIViewController *)controller visible:(__unused BOOL)visible {
}

@end

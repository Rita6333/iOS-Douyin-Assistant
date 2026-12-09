#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

#import "DKKeys.h"
#import "DouyinHeaders.h"

NS_ASSUME_NONNULL_BEGIN

#ifndef DYYYGetBool
#define DYYYGetBool(key) [[NSUserDefaults standardUserDefaults] boolForKey:(key)]
#endif

#ifndef DYYYGeonamesErrorDomain
#define DYYYGeonamesErrorDomain @"com.dyyy.geonames.api.error"
#endif

#ifndef DYYYGeonamesStatusUserInfoKey
#define DYYYGeonamesStatusUserInfoKey @"com.dyyy.geonames.api.status"
#endif

@interface DKShimUtils : NSObject
+ (nullable UIWindow *)getActiveWindow;
+ (void)showToast:(nullable NSString *)text;
+ (BOOL)isDarkMode;
+ (void)applyBlurEffectToView:(UIView *)view transparency:(float)userTransparency blurViewTag:(NSInteger)tag;
+ (BOOL)framesFromAnimatedData:(NSData *)data
                         scale:(CGFloat)scale
                        images:(NSArray<UIImage *> * _Nullable * _Nullable)images
                 totalDuration:(CGFloat * _Nullable)totalDuration;
@end

@interface DKShimFullscreen : NSObject
+ (BOOL)usesRecommendedLayoutForController:(nullable UIViewController *)controller;
+ (void)commentController:(nullable UIViewController *)controller visible:(BOOL)visible;
@end

FOUNDATION_EXPORT BOOL DKCommentBlurCompatShouldBeActive(void);

#define DYYYUtils DKShimUtils
#define DYYYFullscreenCoordinator DKShimFullscreen

NS_ASSUME_NONNULL_END

// DKImageOpaque.m — 逐像素扫描 alpha 求非透明包围盒（结果缓存在图片或视图的关联对象上）。

#import "DKImageOpaque.h"
#import <objc/runtime.h>

static char kDKImageOpaqueKey;
static char kDKViewOpaqueKey;

@interface DKViewOpaqueCache : NSObject
@property (nonatomic) CGSize size;
@property (nonatomic) CGRect rect;
@end
@implementation DKViewOpaqueCache
@end

static CGRect DKImageScanOpaque(CGImageRef source) {
    size_t width = CGImageGetWidth(source);
    size_t height = CGImageGetHeight(source);
    if (width == 0 || height == 0) return CGRectNull;

    uint8_t *alpha = (uint8_t *)calloc(width * height, sizeof(uint8_t));
    if (!alpha) return CGRectNull;
    CGContextRef context = CGBitmapContextCreate(alpha, width, height, 8, width, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
    if (!context) {
        free(alpha);
        return CGRectNull;
    }
    CGContextDrawImage(context, CGRectMake(0.0, 0.0, width, height), source);
    CGContextRelease(context);

    size_t minX = width, minY = height, maxX = 0, maxY = 0;
    for (size_t y = 0; y < height; y++) {
        for (size_t x = 0; x < width; x++) {
            if (alpha[y * width + x] == 0) continue;
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
        }
    }
    free(alpha);
    if (minX > maxX || minY > maxY) return CGRectNull;
    return CGRectMake(minX, minY, maxX - minX + 1, maxY - minY + 1);
}

CGRect DKImageOpaquePixelRect(UIImage *image) {
    CGImageRef source = image.CGImage;
    if (!source) return CGRectNull;
    NSValue *cached = objc_getAssociatedObject(image, &kDKImageOpaqueKey);
    if (cached) return cached.CGRectValue;
    CGRect rect = DKImageScanOpaque(source);
    objc_setAssociatedObject(image, &kDKImageOpaqueKey, [NSValue valueWithCGRect:rect], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return rect;
}

static CGRect DKImageDrawingRect(CGRect bounds, CGSize size, UIViewContentMode mode) {
    CGFloat x = 0.5, y = 0.5;
    switch (mode) {
        case UIViewContentModeScaleAspectFit:
        case UIViewContentModeScaleAspectFill: {
            CGFloat sx = CGRectGetWidth(bounds) / size.width, sy = CGRectGetHeight(bounds) / size.height;
            CGFloat scale = mode == UIViewContentModeScaleAspectFit ? MIN(sx, sy) : MAX(sx, sy);
            size = CGSizeMake(size.width * scale, size.height * scale);
            break;
        }
        case UIViewContentModeTopLeft:     x = 0; y = 0; break;
        case UIViewContentModeTopRight:    x = 1; y = 0; break;
        case UIViewContentModeBottomLeft:  x = 0; y = 1; break;
        case UIViewContentModeBottomRight: x = 1; y = 1; break;
        case UIViewContentModeLeft:   x = 0; break;
        case UIViewContentModeRight:  x = 1; break;
        case UIViewContentModeTop:    y = 0; break;
        case UIViewContentModeBottom: y = 1; break;
        case UIViewContentModeCenter: break;
        default: return bounds;
    }
    return CGRectMake(CGRectGetMinX(bounds) + (CGRectGetWidth(bounds) - size.width) * x,
                      CGRectGetMinY(bounds) + (CGRectGetHeight(bounds) - size.height) * y,
                      size.width, size.height);
}

// 原始像素的归一化范围，转换到 UIImage 实际显示的方向。
static CGRect DKImageOrientedRect(CGRect r, UIImageOrientation orientation) {
    CGFloat x = r.origin.x, y = r.origin.y, w = r.size.width, h = r.size.height;
    switch (orientation) {
        case UIImageOrientationUpMirrored:    return CGRectMake(1 - x - w, y, w, h);
        case UIImageOrientationDown:          return CGRectMake(1 - x - w, 1 - y - h, w, h);
        case UIImageOrientationDownMirrored:  return CGRectMake(x, 1 - y - h, w, h);
        case UIImageOrientationLeft:          return CGRectMake(y, 1 - x - w, h, w);
        case UIImageOrientationLeftMirrored:  return CGRectMake(y, x, h, w);
        case UIImageOrientationRight:         return CGRectMake(1 - y - h, x, h, w);
        case UIImageOrientationRightMirrored: return CGRectMake(1 - y - h, 1 - x - w, h, w);
        default: return r;
    }
}

CGRect DKImageOpaqueVisibleRect(UIImageView *icon) {
    UIImage *image = (icon.highlighted ? icon.highlightedImage : nil) ?: icon.image;
    CGRect bounds = icon.bounds;
    if (!image || CGRectIsEmpty(bounds) || image.size.width <= 0 || image.size.height <= 0) return CGRectNull;
    CGRect draw = DKImageDrawingRect(bounds, image.size, icon.contentMode);
    CGRect pixels = DKImageOpaquePixelRect(image);
    if (CGRectIsNull(pixels)) return CGRectIntersection(draw, bounds);
    CGFloat width = CGImageGetWidth(image.CGImage), height = CGImageGetHeight(image.CGImage);
    CGRect unit = DKImageOrientedRect(CGRectMake(pixels.origin.x / width, pixels.origin.y / height,
                                                  pixels.size.width / width, pixels.size.height / height), image.imageOrientation);
    CGRect visible = CGRectMake(draw.origin.x + unit.origin.x * draw.size.width,
                                draw.origin.y + unit.origin.y * draw.size.height,
                                unit.size.width * draw.size.width, unit.size.height * draw.size.height);
    return CGRectIntersection(visible, bounds);
}

CGRect DKViewOpaqueVisibleRect(UIView *view) {
    if ([view isKindOfClass:UIImageView.class]) return DKImageOpaqueVisibleRect((UIImageView *)view);
    CGRect bounds = view.bounds;
    if (CGRectIsEmpty(bounds)) return CGRectNull;
    DKViewOpaqueCache *cache = objc_getAssociatedObject(view, &kDKViewOpaqueKey);
    if (cache && CGSizeEqualToSize(cache.size, bounds.size)) return cache.rect;

    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:bounds.size format:format];
    UIImage *snapshot = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextTranslateCTM(context.CGContext, -CGRectGetMinX(bounds), -CGRectGetMinY(bounds));
        [view.layer renderInContext:context.CGContext];
    }];
    CGRect pixels = DKImageScanOpaque(snapshot.CGImage);
    if (CGRectIsNull(pixels)) return bounds;
    CGFloat scale = snapshot.scale;
    cache = [DKViewOpaqueCache new];
    cache.size = bounds.size;
    cache.rect = CGRectMake(CGRectGetMinX(bounds) + CGRectGetMinX(pixels) / scale,
                            CGRectGetMinY(bounds) + CGRectGetMinY(pixels) / scale,
                            CGRectGetWidth(pixels) / scale, CGRectGetHeight(pixels) / scale);
    objc_setAssociatedObject(view, &kDKViewOpaqueKey, cache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return cache.rect;
}

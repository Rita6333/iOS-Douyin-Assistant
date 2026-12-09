// DKBrandIcon.h — 抖音助手内置品牌图标接口。

#ifndef DKBrandIcon_h
#define DKBrandIcon_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 返回按指定尺寸与圆角绘制的原始彩色品牌图标（来自内置 app.ico）。
UIImage *DKBrandIconImage(CGSize size, CGFloat cornerRadius);

#ifdef __cplusplus
}
#endif

#endif /* DKBrandIcon_h */

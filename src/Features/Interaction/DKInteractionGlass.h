// DKInteractionGlass.h — 视频右侧互动按钮液态玻璃圆底与音乐唱片光环。

#ifndef DKInteractionGlass_h
#define DKInteractionGlass_h

#import <UIKit/UIKit.h>

@class AWEElementStackView, AWEFeedVideoButton;

#ifdef __cplusplus
extern "C" {
#endif

void DKInteractionGlassApplyStack(AWEElementStackView *stack);
void DKInteractionGlassSyncButtonFrame(AWEFeedVideoButton *button);
void DKInteractionGlassRefresh(void);

#ifdef __cplusplus
}
#endif

#endif /* DKInteractionGlass_h */

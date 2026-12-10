// 底栏闪电的作品工具菜单；作品在呈现前捕获，操作在菜单关闭后执行。
#ifndef DKQuickActionsMenu_h
#define DKQuickActionsMenu_h
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
void DKQuickActionsMenuPresent(UIView *source, UIViewController *presenter,
                               dispatch_block_t openSettings, dispatch_block_t openCapture);
void DKQuickActionsMenuDismiss(void);
#ifdef __cplusplus
}
#endif
#endif

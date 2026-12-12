#pragma once
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
void DKChatDySkinCanvasSync(UIViewController *host, UITableView *table);
void DKChatDySkinCanvasRestore(UIViewController *host);
void DKChatDySkinCanvasRefresh(void);
UIUserInterfaceStyle DKChatDySkinStyle(UIUserInterfaceStyle fallback);
#ifdef __cplusplus
}
#endif

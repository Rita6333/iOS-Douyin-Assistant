// DKTopBarFPSBadge.h — 首页顶栏右侧实时刷新率（Hz）玻璃胶囊。

#ifndef DKTopBarFPSBadge_h
#define DKTopBarFPSBadge_h

#import <UIKit/UIKit.h>

@class AWEFeedTopBarContainer;

#ifdef __cplusplus
extern "C" {
#endif

void DKTopBarFPSBadgeSync(AWEFeedTopBarContainer *container);
void DKTopBarFPSBadgeRefresh(void);

#ifdef __cplusplus
}
#endif

#endif /* DKTopBarFPSBadge_h */

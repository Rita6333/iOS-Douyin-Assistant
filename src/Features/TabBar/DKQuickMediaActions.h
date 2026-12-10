// DKQuickMediaActions.h — 闪电菜单的当前作品快照与媒体操作。
#ifndef DKQuickMediaActions_h
#define DKQuickMediaActions_h

#import <UIKit/UIKit.h>
#import "DKQuickMediaSnapshot.h"

#ifdef __cplusplus
extern "C" {
#endif

// 主线程、菜单出现前调用；只读取此场景一次并返回冻结快照，不保留宿主作品模型。
DKQuickMediaSnapshot * _Nullable DKQuickMediaCurrentAweme(UIWindowScene * _Nullable scene);
// 下载沿用统一任务与错误提示；音频下载后由系统面板导出文件。
void DKQuickMediaPerformAction(DKQuickMediaSnapshot * _Nullable snapshot, DKQuickMediaAction action, UIWindowScene * _Nullable scene);

#ifdef __cplusplus
}
#endif
#endif

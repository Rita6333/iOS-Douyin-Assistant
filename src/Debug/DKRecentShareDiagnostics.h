// DKRecentShareDiagnostics.h — 分享入口的只读运行时结构诊断。
#ifndef DKRecentShareDiagnostics_h
#define DKRecentShareDiagnostics_h
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
// 每次进程会话至多采集一次相关类的方法签名，不调用任何分享或发送方法。
void DKRecentShareCaptureDiagnostics(void);
void DKRecentShareObserveSelection(id section, id contactList);
void DKRecentShareObserveSendButton(UIControl *button);
void DKRecentShareObserveObjectStructure(id object, NSString *role);
void DKRecentShareObserveCallback(id callback, NSString *role);
void DKRecentShareObserveRequest(id service, id request, id callback);
void DKRecentShareObserveContext(id context);
#ifdef __cplusplus
}
#endif
#endif

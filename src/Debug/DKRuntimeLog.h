// DKRuntimeLog.h — 有界本地诊断日志；事件仅含模块状态、几何和错误码。
#ifndef DKRuntimeLog_h
#define DKRuntimeLog_h
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
void DKRuntimeLogInstall(void);
BOOL DKRuntimeLogEnabled(void);
void DKRuntimeLogSetEnabled(BOOL enabled);
void DKRuntimeLogEvent(NSString *module, NSString *event, NSDictionary *fields);
void DKRuntimeLogEventThrottled(NSString *module, NSString *event, NSDictionary *fields, NSTimeInterval minimumInterval);
/// 后台读取/清空，completion 在主线程执行。
void DKRuntimeLogRead(void (^completion)(NSString *text));
void DKRuntimeLogClear(void (^completion)(NSError *error));
/// 供后台 ZIP 导出使用；返回前排空此前提交的日志。
NSString *DKRuntimeLogSnapshot(void);
/// 供后台结构诊断分批落盘；不读取日志文本。
void DKRuntimeLogFlush(void);
#ifdef __cplusplus
}
#endif
#endif

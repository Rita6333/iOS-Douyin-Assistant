// 进程内选择唯一插件映像；存储键不依赖 dylib 文件名，重命名副本仍共享同一个入口。
#ifndef DKRuntimeLoadGuard_h
#define DKRuntimeLoadGuard_h
#include <stdbool.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#endif

#ifdef __cplusplus
extern "C" {
#endif
// 必须是构造函数中的首条语句。禁止在重复映像中安装 Hook、观察者或设置入口。
__attribute__((visibility("hidden"))) bool DKRuntimeLoadGuardShouldInitialize(void);
#ifdef __OBJC__
// 有界类型/路径诊断；不读取联系人、媒体或设置内容。
struct mach_header;
__attribute__((visibility("hidden"))) NSString *DKRuntimeLoadGuardImageUUID(const struct mach_header *header);
__attribute__((visibility("hidden"))) NSDictionary *DKRuntimeLoadGuardDiagnostics(void);
__attribute__((visibility("hidden"))) NSArray<NSDictionary *> *DKRuntimeLoadGuardLoadedImages(void);
#endif
#ifdef __cplusplus
}
#endif
#endif

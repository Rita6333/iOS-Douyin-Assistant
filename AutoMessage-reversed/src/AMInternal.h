// AMInternal.h — 还原工程的内部接口

#ifndef AM_INTERNAL_H
#define AM_INTERNAL_H

#import "AMRuntime.h"

// 与二进制 0x11e9c 的 AMSwizzle 完全一致：
// 从 cls 沿继承链找方法，命中 subclass 就用 method_setImplementation，
// 命中父类就用 class_addMethod 在子类补一份（保住父类原实现）。
BOOL AMSwizzle(Class cls, SEL sel, IMP replacement, IMP *original);

// 按名字取类，取不到返回 Nil（还原代码统一走这条路，避免链接期硬依赖）
Class AMClass(const char *name);

// 动态发消息（跨版本 selector 不在编译期确定时用）
id AMSend(id obj, const char *selName, ...);

// 日志：同时写 NSLog 和 Documents/AutoMessage.log
void AMLog(NSString *fmt, ...);

// 当前登录抖音 uid
NSString *AMCurrentUserId(void);

// 发送通道（内部走 Douyin 的 TIMXSenderMessageTemplate）
BOOL AMDeliverText(NSString *uid, NSString *text);
BOOL AMDeliverImage(NSString *uid, NSString *path);

// 主窗口 / 顶层控制器
UIViewController *AMTopViewController(void);

#endif

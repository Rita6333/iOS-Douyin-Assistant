// AMManager.h — 每日自动发送调度器

#ifndef AM_MANAGER_H
#define AM_MANAGER_H

#import "AMConfig.h"

@interface AMManager : NSObject

+ (instancetype)shared;

// 启动 / 回前台时排一次检查（对应 am_scheduleAutoSendCheckWithRetry）
- (void)am_scheduleAutoSendCheckWithRetry;
// 立即跑一遍今天该发的
- (void)checkAndSendTodayMessages;

// 配置读写
- (NSArray *)allConfigs;                       // NSArray<AMConfig *>
- (void)addConfig:(AMConfig *)c;
- (void)removeConfigForUserId:(NSString *)uid;
- (void)saveConfigs;

// 今日状态
- (BOOL)isSentTodayForUserId:(NSString *)uid;
- (void)markSentTodayForUserId:(NSString *)uid;
- (void)clearTodayCache;

// 内容解析
- (NSString *)resolvedMessageForConfig:(AMConfig *)c;
- (NSString *)resolvedMessageForConfig:(AMConfig *)c forDate:(NSDate *)date;

@end

#endif

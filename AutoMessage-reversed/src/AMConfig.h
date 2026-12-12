// AMConfig.h — 单条自动消息配置 + 占位符引擎

#ifndef AM_CONFIG_H
#define AM_CONFIG_H

#import "AMRuntime.h"

typedef enum {
    AMPayloadModeText  = 0,
    AMPayloadModeImage = 1,
    AMPayloadModeTextAndImage = 2,
} AMPayloadMode;

@interface AMConfig : NSObject

@property (nonatomic, copy)   NSString *userId;       // 对方 uid
@property (nonatomic, copy)   NSString *displayName;  // 备注/昵称，{name} 用
@property (nonatomic, copy)   NSString *message;      // 正文模板
@property (nonatomic, copy)   NSString *imagePath;    // 图片绝对路径
@property (nonatomic, assign) BOOL      enabled;
@property (nonatomic, assign) NSInteger payloadMode;
@property (nonatomic, assign) NSInteger sequence;     // 序号计数（{n}）
@property (nonatomic, assign) NSInteger dateValue;    // 日期计数（{d}）
@property (nonatomic, copy)   NSString *anchorDate;   // yyyy-MM-dd，{d} 起算日

+ (instancetype)fromDictionary:(NSDictionary *)dict;
- (NSDictionary *)toDictionary;

- (BOOL)hasValidTextTemplate;
- (BOOL)hasConfiguredImage;

@end

// 占位符展开（还原自 0x21924 am_expandPlaceholdersInText:config:sequenceValue:dateValue:date:）
// 支持：{datetime} {date} {日期} {D} {yyyy} {yy} {MM} {M} {dd} {day}
//       {HH} {H} {mm} {min} {ss} {sec} {年} {月} {日} {时} {分} {秒}
//       {weekday} {星期} {name} {备注} {nickname} {username}
//       {序号} {次数} {n} {N} {c} {d}
//       {format:yyyy年MM月dd日} / {time:HH:mm}
NSString *AMExpandPlaceholders(NSString *tpl,
                               AMConfig *config,
                               NSInteger sequenceValue,
                               NSInteger dateValue,
                               NSDate *date);

// 只替换内联格式占位符 {format:...} / {time:...}（对应 0x2163c）
NSString *AMReplaceInlineFormats(NSString *tpl, NSDate *date);

// 相对锚点日的天数差（对应 0x21008）
NSInteger AMDaysSinceAnchor(NSString *anchorYMD, NSDate *date);

#endif

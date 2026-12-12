// 普通聊天功能共用的宿主判定、组件查找与原生刷新入口。

#ifndef DKChatInput_h
#define DKChatInput_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 对象是否属于某个抖音类（类不存在或对象为 nil 时为假）。
BOOL DKChatInputIsKind(id object, NSString *className);

/// 读取对象上某个对象类型 ivar（对象为 nil、ivar 不存在或非对象类型时返回 nil）。
id DKChatInputObjectIvar(id object, const char *name);

/// 组件所属的普通聊天输入控制器；公司会话、POI 会话、作品详情、图文详情内返回 nil。
UIViewController *DKChatInputController(id component);

/// 聊天页内任意视图（浮动容器、消息列表等输入页之外的兄弟层）所属的普通聊天输入控制器，规则同上。
UIViewController *DKChatInputControllerForPageView(UIView *view);

/// 同一组件管理器内的语义组件（按类名），找不到返回 nil。
id DKChatInputComponent(id component, NSString *className);

/// 登记输入行布局对象，设置变化时请求原生重排。
void DKChatInputRegisterLayout(id layout);

/// 设置变化后刷新原生输入区和顶栏，不接管聊天外观或几何。
void DKChatInputRefresh(void);

/// 表情提示条的即时刷新（设置变化时调用）。
void DKChatInputCleanRefresh(void);

/// 顶栏精简设置的原生刷新入口。
void DKChatTopCleanRefresh(void);

#ifdef __cplusplus
}
#endif

#endif /* DKChatInput_h */

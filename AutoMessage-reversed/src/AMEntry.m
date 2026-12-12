// AMEntry.m — 入口与钩子装配
//
// 二进制的三个 constructor 分别在 0x11c28 / 0x8df2c / 0x8f31c 附近，
// 对应三组 hook：设置页/私信链路、分享链路、评论长按链路。
// 还原工程先装核心那组，其余按 hooks.csv 里的表补。

#import "AMInternal.h"
#import "AMManager.h"
#import "AMSettings.h"

static IMP gOrigAppDelegateLaunch = NULL;
static IMP gOrigSetContent = NULL;

static BOOL AMEnabled(void)
{
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"autoMessageEnabled"];
}

// ── AppDelegate ────────────────────────────────────────────────────
static id AMAppDelegate_launch(id self, SEL _cmd, id app, id options)
{
    id ret = ((id (*)(id, SEL, id, id))gOrigAppDelegateLaunch)(self, _cmd, app, options);
    AMLog(@"AppDelegate 启动完成，autoMessageEnabled=%d", (int)AMEnabled());
    if (AMEnabled()) {
        [[AMManager shared] am_scheduleAutoSendCheckWithRetry];
    }
    return ret;
}

// ── 发送模板 ───────────────────────────────────────────────────────
// 原版 hook 了 TIMXSenderMessageTemplate 的 setContent:/setConversation:/setMessageType:，
// 作用是给"插件自己发出去的"消息打标记，避免下一轮去重判断把自己的消息当对方消息。
static void AMTemplate_setContent(id self, SEL _cmd, id content)
{
    ((void (*)(id, SEL, id))gOrigSetContent)(self, _cmd, content);

    if (content && [content isKindOfClass:(Class)objc_getClass("NSString")]) {
        // 打标记：只记录，不改内容（改内容会破坏用户手写的模板语义）
        AMLog(@"模板内容: %@", content);
    }
}

// ── 装配 ───────────────────────────────────────────────────────────
static void AMInstallAllHooks(void)
{
    Class appDel = AMClass("AppDelegate");
    if (!appDel) appDel = AMClass("AWESettingsAppDelegate");
    if (appDel) {
        AMSwizzle(appDel, sel_registerName("application:didFinishLaunchingWithOptions:"),
                  (IMP)AMAppDelegate_launch, &gOrigAppDelegateLaunch);
        AMLog(@"AppDelegate hook 已装");
    }

    Class tpl = AMClass("TIMXSenderMessageTemplate");
    if (tpl) {
        AMSwizzle(tpl, sel_registerName("setContent:"), (IMP)AMTemplate_setContent, &gOrigSetContent);
        AMLog(@"发送模板 hook 已装");
    }

    AMInstallSettingsHooks();
}

__attribute__((constructor))
static void AutoMessagePluginInit(void)
{
    AMLog(@"AutoMessage 插件加载 (还原版 1.2)");
    // 抖音启动早期类还没注册完，延后到主队列再装
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        AMInstallAllHooks();
    });
}

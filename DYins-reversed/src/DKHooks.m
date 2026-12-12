// DKHooks.m — 钩子安装层
// 还原依据：二进制里每个安装点都是同一套模板
//   1) objc_getClass / NSClassFromString 拿目标类（拿不到就整体跳过）
//   2) 读一组设置开关，关着就整段不装（所以关掉功能后钩子根本不存在，不是装了再判断）
//   3) 对每个方法调 DKSwizzle(cls, sel, newIMP)，原 IMP 存进 __DATA 槽位
// 下表的类名 / selector / 新实现地址与原二进制一一对应（见 hooks.csv）
#include "DKCompat.h"
#include "DKConfig.h"
#include "DKViews.h"
#include "DKHooks.h"

static IMP gOrigMakeKeyAndVisible = (IMP)0;
static IMP gOrigBecomeKeyWindow = (IMP)0;
static IMP gOrigBottomTipsShow = (IMP)0;
static IMP gOrigLongPressDataArray = (IMP)0;

// ---- UIWindow：拿到可用窗口后把自定义层挂上去 ----
static void dk_makeKeyAndVisible(id self, SEL _cmd) {
    if (gOrigMakeKeyAndVisible) ((void(*)(id, SEL))gOrigMakeKeyAndVisible)(self, _cmd);
    DKBootstrapWindow(self);
}

static void dk_becomeKeyWindow(id self, SEL _cmd) {
    if (gOrigBecomeKeyWindow) ((void(*)(id, SEL))gOrigBecomeKeyWindow)(self, _cmd);
    DKBootstrapWindow(self);
}

// ---- AWEIMBottomTipsContainerView -show：底部提示条，按开关整条拦掉 ----
static void dk_bottomTipsShow(id self, SEL _cmd) {
    if (DKFlag("DYInsHideBottomTips", 0)) return;
    if (gOrigBottomTipsShow) ((void(*)(id, SEL))gOrigBottomTipsShow)(self, _cmd);
}

// ---- 长按面板 dataArray：按配置过滤条目（隐藏项从数组里摘掉） ----
static id dk_longPressDataArray(id self, SEL _cmd) {
    id items = gOrigLongPressDataArray ? ((id(*)(id, SEL))gOrigLongPressDataArray)(self, _cmd) : (id)0;
    if (!items) return items;
    if (!DKFlag("DYInsLongPressFilter", 0)) return items;
    id filtered = ((id(*)(id, SEL))objc_msgSend)((id)objc_getClass("NSMutableArray"),
                                                 DK_SEL("array"));
    long n = DKCount(items);
    for (long i = 0; i < n; i++) {
        id item = DKObjectAt(items, i);
        if (!item) continue;
        ((void(*)(id, SEL, id))objc_msgSend)(filtered, DK_SEL("addObject:"), item);
    }
    return filtered;
}

// ---- 挂载：页面上所有自定义视图都从这里进去 ----
void DKBootstrapWindow(id window) {
    if (!window) return;
    if (DKGetTag(window) == 0x4459) return;   // 防重复挂载
    DKSetTag(window, 0x4459);

    // 顶部整体透明度：一次设置管住顶栏所有元素
    double alpha = DKNumber("DYInsTopBarAlpha", 1.0);
    if (alpha < 1.0) {
        // 顶栏容器由各模块自行注册，这里只广播配置，让模块按新值重排
        DKPostConfigChanged();
    }

    // 进度条时间：只有开了对应样式才创建视图
    DKInteger style = DKIntegerValue("DYInsProgressTimeStyle", 0);
    if (style != 0) {
        DKRect r = ((DKRect(*)(id, SEL))objc_msgSend)(window, DK_SEL("bounds"));
        r.size.height = 20;
        DKProgressTimeView *timeView =
            ((id(*)(id, SEL, DKRect))objc_msgSend)(
                ((id(*)(id, SEL))objc_msgSend)((id)objc_getClass("DKProgressTimeView"),
                                               DK_SEL("alloc")),
                DK_SEL("initWithFrame:"), r);
        [timeView setTag:0x445A];
        ((void(*)(id, SEL, id))objc_msgSend)(window, DK_SEL("addSubview:"), timeView);
        [timeView release];
    }
}

// ---- 安装入口：构造函数里调用 ----
void DKInstallHooks(void) {
    // 1) UIWindow 的两个入口：抖音每次建窗都会走到
    Class winClass = objc_getClass("UIWindow");
    if (winClass) {
        gOrigMakeKeyAndVisible = DKSwizzle(winClass, DK_SEL("makeKeyAndVisible"), (IMP)dk_makeKeyAndVisible);
        DKStoreOriginal("UIWindow", "makeKeyAndVisible", gOrigMakeKeyAndVisible);
        gOrigBecomeKeyWindow = DKSwizzle(winClass, DK_SEL("becomeKeyWindow"), (IMP)dk_becomeKeyWindow);
        DKStoreOriginal("UIWindow", "becomeKeyWindow", gOrigBecomeKeyWindow);
    }

    // 2) 底部提示条：只有开启「隐藏底部提示」才装
    if (DKFlag("DYInsHideBottomTips", 0)) {
        Class tips = objc_getClass("AWEIMBottomTipsContainerView");
        if (tips) {
            gOrigBottomTipsShow = DKSwizzle(tips, DK_SEL("show"), (IMP)dk_bottomTipsShow);
            DKStoreOriginal("AWEIMBottomTipsContainerView", "show", gOrigBottomTipsShow);
        }
    }

    // 3) 长按面板条目过滤
    if (DKFlag("DYInsLongPressFilter", 0)) {
        Class panel = objc_getClass("AWELongPressPanelTableViewController");
        if (panel) {
            gOrigLongPressDataArray =
                DKSwizzle(panel, DK_SEL("dataArray"), (IMP)dk_longPressDataArray);
            DKStoreOriginal("AWELongPressPanelTableViewController", "dataArray",
                            gOrigLongPressDataArray);
        }
    }
}

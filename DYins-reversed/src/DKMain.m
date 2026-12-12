// DKMain.m — 入口：构造函数里装钩子（对应二进制 __mod_init_func 里的安装函数）
#include "DKCompat.h"
#include "DKConfig.h"
#include "DKHooks.h"

__attribute__((constructor))
static void DKInit(void) {
    // 默认值：与二进制里的默认档位一致（关闭 = 不改变抖音原生外观）
    DKRegisterDefault("DYInsProgressTimeStyle", 0);
    DKRegisterDefault("DYInsProgressPlayedOnly", 0);
    DKRegisterDefault("DYInsProgressOffset", 0);
    DKRegisterDefault("DYInsTopBarAlpha", 1.0);
    DKRegisterDefault("DYInsHideBottomTips", 0);
    DKRegisterDefault("DYInsLongPressFilter", 0);

    DKInstallHooks();
}

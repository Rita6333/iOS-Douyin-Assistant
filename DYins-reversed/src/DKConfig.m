// DKConfig.m — 设置存储层（还原：所有开关统一走 NSUserDefaults，键名前缀 DYIns）
#include "DKCompat.h"
#include "DKConfig.h"

static id DKDefaults(void) {
    return ((id(*)(id, SEL))objc_msgSend)(
        (id)objc_getClass("NSUserDefaults"), DK_SEL("standardUserDefaults"));
}

static DSPrefKey gDefaults[64];
static int gDefaultCount = 0;

void DKRegisterDefault(const char *key, double value) {
    if (gDefaultCount >= 64) return;
    gDefaults[gDefaultCount].key = key;
    gDefaults[gDefaultCount].value = value;
    gDefaultCount++;
}

static DKBOOL DKHasDefault(const char *key, double *out) {
    for (int i = 0; i < gDefaultCount; i++) {
        if (gDefaults[i].key == key || strcmp(gDefaults[i].key, key) == 0) {
            if (out) *out = gDefaults[i].value;
            return 1;
        }
    }
    return 0;
}

id DKObject(const char *key) {
    id k = DKStr(key);
    return DK_CALL1(id, DKDefaults(), "objectForKey:", k);
}

DKBOOL DKFlag(const char *key, DKBOOL fallback) {
    id v = DKObject(key);
    if (!v) {
        double d = 0;
        if (DKHasDefault(key, &d)) return d != 0;
        return fallback;
    }
    if (DKResponds(v, "boolValue"))
        return ((DKBOOL(*)(id, SEL))objc_msgSend)(v, DK_SEL("boolValue"));
    return fallback;
}

double DKNumber(const char *key, double fallback) {
    id v = DKObject(key);
    if (!v) {
        double d = fallback;
        if (DKHasDefault(key, &d)) return d;
        return fallback;
    }
    if (DKResponds(v, "doubleValue"))
        return ((double(*)(id, SEL))objc_msgSend)(v, DK_SEL("doubleValue"));
    return fallback;
}

DKInteger DKIntegerValue(const char *key, DKInteger fallback) {
    id v = DKObject(key);
    if (!v) return fallback;
    if (DKResponds(v, "integerValue"))
        return ((DKInteger(*)(id, SEL))objc_msgSend)(v, DK_SEL("integerValue"));
    return fallback;
}

void DKSetFlag(const char *key, DKBOOL value) {
    id defaults = DKDefaults();
    id k = DKStr(key);
    ((void(*)(id, SEL, DKBOOL, id))objc_msgSend)(defaults, DK_SEL("setBool:forKey:"), value, k);
    DK_CALL0(void, defaults, "synchronize");
    DKPostConfigChanged();
}

void DKSetNumber(const char *key, double value) {
    id defaults = DKDefaults();
    id k = DKStr(key);
    ((void(*)(id, SEL, double, id))objc_msgSend)(defaults, DK_SEL("setDouble:forKey:"), value, k);
    DK_CALL0(void, defaults, "synchronize");
    DKPostConfigChanged();
}

void DKPostConfigChanged(void) {
    // 二进制里用 NSNotification 广播配置变更，UI 模块监听后即时重排
    id name = DKStr("DYinsConfigDidChangeNotification");
    DK_CALL2(void, ((id(*)(id, SEL))objc_msgSend)((id)objc_getClass("NSNotificationCenter"),
                                                  DK_SEL("defaultCenter")),
            "postNotificationName:object:", name, (id)0);
}

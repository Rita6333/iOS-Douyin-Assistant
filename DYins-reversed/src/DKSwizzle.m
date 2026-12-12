// DKSwizzle.m — 从二进制 0x8a60 起的钩子引擎逐条还原
// 语义：沿继承链找到真正实现该 selector 的类
//   · 实现在目标类自己身上  -> method_setImplementation，取回原实现
//   · 实现在父类身上        -> 先取父类实现，再给目标类 class_addMethod 补一份
//   · 都找不到              -> 什么也不做，返回 NULL
#include "DKCompat.h"
#include <stdlib.h>

IMP DKSwizzle(Class cls, SEL sel, IMP newImp) {
    Class current = cls;
    while (current != (Class)0) {
        IMP original = (IMP)0;
        unsigned int count = 0;
        Method *methods = class_copyMethodList(current, &count);
        Method hit = (Method)0;
        for (unsigned int i = 0; i < count; i++) {
            if (method_getName(methods[i]) == sel) {
                hit = methods[i];
                break;
            }
        }
        free(methods);
        if (hit == (Method)0) {
            current = class_getSuperclass(current);
            continue;
        }
        if (current == cls) {
            original = method_setImplementation(hit, newImp);
        } else {
            original = method_getImplementation(hit);
            class_addMethod(cls, sel, newImp, method_getTypeEncoding(hit));
        }
        return original;
    }
    return (IMP)0;
}

// 原实现缓存槽：二进制里每装一个钩子就 str 一份原 IMP 到 __DATA 的槽位，
// 这里用一张静态表等价实现（键 = 类名 + selector）。
typedef struct {
    const char *cls;
    const char *sel;
    IMP imp;
} DKOrigEntry;

static DKOrigEntry gOrig[512];
static int gOrigCount = 0;

void DKStoreOriginal(const char *cls, const char *sel, IMP imp) {
    if (gOrigCount >= 512) return;
    gOrig[gOrigCount].cls = cls;
    gOrig[gOrigCount].sel = sel;
    gOrig[gOrigCount].imp = imp;
    gOrigCount++;
}

IMP DKOriginal(const char *cls, const char *sel) {
    for (int i = 0; i < gOrigCount; i++) {
        if (gOrig[i].cls == cls && gOrig[i].sel == sel) return gOrig[i].imp;
    }
    return (IMP)0;
}

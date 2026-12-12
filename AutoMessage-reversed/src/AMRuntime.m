// AMRuntime.m — 运行时桥接：swizzle、动态调用、日志

#import "AMInternal.h"

extern NSString *NSHomeDirectory(void);
extern NSArray *NSSearchPathForDirectoriesInDomains(unsigned long dir, unsigned long domain, BOOL expand);

#define AM_UTF8 4

// ── swizzle ────────────────────────────────────────────────────────
// 逆向自 0x11e9c，与二进制里的钩子引擎逐行为等价：
//   沿继承链查方法表；命中子类本人 → method_setImplementation
//                    命中父类   → 先存父类实现，再 class_addMethod 到子类
BOOL AMSwizzle(Class cls, SEL sel, IMP replacement, IMP *original)
{
    if (!cls || !sel || !replacement) return NO;

    for (Class cur = cls; cur != Nil; cur = class_getSuperclass(cur)) {
        unsigned int count = 0;
        Method *list = class_copyMethodList(cur, &count);
        if (!list) continue;

        BOOL hit = NO;
        for (unsigned int i = 0; i < count; i++) {
            if (method_getName(list[i]) != sel) continue;

            if (cur != cls) {
                if (original) *original = method_getImplementation(list[i]);
                class_addMethod(cls, sel, replacement, method_getTypeEncoding(list[i]));
            } else {
                IMP old = method_setImplementation(list[i], replacement);
                if (original) *original = old;
            }
            hit = YES;
            break;
        }
        free(list);
        if (hit) return YES;
    }
    return NO;
}

// ── 动态类查找 / 发消息 ─────────────────────────────────────────────
Class AMClass(const char *name)
{
    return name ? (Class)objc_getClass(name) : Nil;
}

id AMSend(id obj, const char *selName, ...)
{
    if (!obj || !selName) return nil;
    SEL sel = sel_registerName(selName);
    if (![obj respondsToSelector:sel]) return nil;

    va_list ap;
    va_start(ap, selName);
    id a1 = va_arg(ap, id);
    id a2 = va_arg(ap, id);
    va_end(ap);

    id (*fn)(id, SEL, id, id) = (id (*)(id, SEL, id, id))objc_msgSend;
    return fn(obj, sel, a1, a2);
}

NSString *AMCurrentUserId(void)
{
    // 原版从抖音的账号服务取当前 uid（AutoMessageManager initializeUserID）；
    // 这里走同一入口，取不到就返回 nil，由调用方跳过。
    Class svc = AMClass("AWEUserAccountService");
    if (svc) {
        id shared = AMSend((id)svc, "sharedService", nil, nil);
        if (!shared) shared = AMSend((id)svc, "shared", nil, nil);
        if (shared) {
            id uid = AMSend(shared, "currentUserId", nil, nil);
            if ([uid isKindOfClass:(Class)objc_getClass("NSString")]) return uid;
        }
    }
    return nil;
}

UIViewController *AMTopViewController(void)
{
    UIApplication *app = [UIApplication sharedApplication];
    NSArray *wins = [app windows];
    UIWindow *key = nil;
    for (unsigned long i = 0; i < wins.count; i++) {
        UIWindow *w = [wins objectAtIndex:i];
        if (!key) key = w;
        if ([w isKindOfClass:(Class)objc_getClass("UIWindow")]) { key = w; break; }
    }
    UIViewController *vc = [key rootViewController];
    while ([vc presentedViewController]) vc = [vc presentedViewController];
    return vc;
}

// ── 日志 ────────────────────────────────────────────────────────────
static NSString *gLogPath = nil;

static NSString *AMLogPath(void)
{
    if (gLogPath) return gLogPath;

    NSArray *dirs = NSSearchPathForDirectoriesInDomains(9 /* NSDocumentDirectory */, 1 /* NSUserDomainMask */, YES);
    NSString *docs = [dirs firstObject];
    if (!docs) {
        NSString *home = NSHomeDirectory();
        docs = home ? [home stringByAppendingPathComponent:@"Documents"] : nil;
    }
    if (!docs) return nil;
    gLogPath = [docs stringByAppendingPathComponent:@"AutoMessage.log"];
    return gLogPath;
}

void AMLog(NSString *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);

    NSLog(@"[AutoMessage] %@", msg);

    NSString *path = AMLogPath();
    if (!path) return;

    NSString *line = [msg stringByAppendingString:@"\n"];
    NSString *old = [NSString stringWithContentsOfFile:path encoding:AM_UTF8 error:NULL];
    NSString *merged = old ? [old stringByAppendingString:line] : line;
    [merged writeToFile:path atomically:YES encoding:AM_UTF8 error:NULL];
}

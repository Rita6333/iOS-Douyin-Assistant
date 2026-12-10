#import "DKRuntimeLoadGuard.h"
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <unistd.h>
#include <string.h>
#include <stdlib.h>
#include <stdio.h>

static char gDKLoadGuardImageToken;
static const void *gDKLoadGuardOwnerBase;
static const char *const kDKLoadGuardOwnerClass = "DouyinAssistantPrimaryImageOwner_v1";

static Dl_info DKLoadGuardImageInfo(void) {
    Dl_info image = {0};
    dladdr(&gDKLoadGuardImageToken, &image);
    return image;
}

static const void *DKLoadGuardStoredBase(__unused id receiver, __unused SEL command) {
    return gDKLoadGuardOwnerBase;
}

// ObjC 类在映像构造函数前注册。至少两种本项目独有类指向同一映像时，沿用它，
// 因此已加载的旧版即使没有本守卫，也不会再被新版重复挂钩。
static const void *DKLoadGuardAnchorBase(const void *ownBase) {
    const char *anchors[] = {"DKGlassTabBarProxy", "DKPromptContent", "DKSettingsRow"};
    // 不依赖 objc_getClass 对重复类的非确定性选择。直接检查每个映像声明的类名，
    // 按 dyld 加载顺序沿用最先出现的本项目映像；此检查每个进程只在首次认领时执行。
    for (uint32_t image = 0; image < _dyld_image_count(); image++) {
        const char *path = _dyld_get_image_name(image);
        unsigned int count = 0;
        const char **names = path ? objc_copyClassNamesForImage(path, &count) : NULL;
        NSUInteger matches = 0;
        for (unsigned int index = 0; index < count; index++) {
            for (NSUInteger anchor = 0; anchor < 3; anchor++) {
                if (strcmp(names[index], anchors[anchor]) == 0) { matches++; break; }
            }
            if (matches >= 2) break;
        }
        free(names);
        if (matches >= 2) return _dyld_get_image_header(image);
    }
    return ownBase;
}

bool DKRuntimeLoadGuardShouldInitialize(void) {
    static dispatch_once_t once;
    static BOOL active;
    dispatch_once(&once, ^{
        @autoreleasepool {
            Dl_info own = DKLoadGuardImageInfo();
            if (!own.dli_fbase) return; // 无法确认映像时不安装半套 Hook。
            Class root = objc_getClass("NSObject");
            if (!root) return;
            @synchronized (root) {
                Class owner = objc_getClass(kDKLoadGuardOwnerClass);
                SEL selector = sel_registerName("douyinAssistantPrimaryImageBase");
                if (!owner) {
                    Class candidate = objc_allocateClassPair(root, kDKLoadGuardOwnerClass, 0);
                    if (candidate) {
                        gDKLoadGuardOwnerBase = DKLoadGuardAnchorBase(own.dli_fbase);
                        if (class_addMethod(object_getClass(candidate), selector, (IMP)DKLoadGuardStoredBase, "^v@:")) {
                            objc_registerClassPair(candidate);
                            owner = candidate;
                        } else {
                            objc_disposeClassPair(candidate);
                        }
                    }
                }
                Method method = owner ? class_getClassMethod(owner, selector) : NULL;
                if (method && strcmp(method_getTypeEncoding(method), "^v@:") == 0) {
                    const void *base = ((const void *(*)(id, SEL))objc_msgSend)(owner, selector);
                    gDKLoadGuardOwnerBase = base;
                    active = base == own.dli_fbase;
                }
            }
        }
    });
    if (!active) {
        static dispatch_once_t reportOnce;
        dispatch_once(&reportOnce, ^{
            Dl_info own = DKLoadGuardImageInfo(), primary = {0};
            if (gDKLoadGuardOwnerBase) dladdr(gDKLoadGuardOwnerBase, &primary);
            const char *ownName = own.dli_fname ? strrchr(own.dli_fname, '/') : NULL;
            const char *primaryName = primary.dli_fname ? strrchr(primary.dli_fname, '/') : NULL;
            fprintf(stderr, "Douyin-Assistant duplicate initialization skipped: pid=%d image=%s primary=%s\n", getpid(),
                ownName ? ownName + 1 : own.dli_fname ?: "unknown",
                primaryName ? primaryName + 1 : primary.dli_fname ?: "unknown");
        });
    }
    return active;
}

static NSString *DKLoadGuardString(const char *value) {
    return value ? [NSString stringWithUTF8String:value] ?: @"" : @"";
}

static NSDictionary *DKLoadGuardPathFields(NSString *path) {
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    fields[@"name"] = path.lastPathComponent ?: @"";
    NSUInteger parts = MIN((path.length + 239) / 240, (NSUInteger)8);
    fields[@"path_parts"] = @(parts);
    fields[@"path_truncated"] = @(path.length > 8 * 240);
    for (NSUInteger index = 0; index < parts; index++) {
        NSUInteger offset = index * 240;
        fields[[NSString stringWithFormat:@"path_%lu", (unsigned long)index]] =
            [path substringWithRange:NSMakeRange(offset, MIN((NSUInteger)240, path.length - offset))];
    }
    return fields;
}

NSArray<NSDictionary *> *DKRuntimeLoadGuardLoadedImages(void) {
    NSMutableSet<NSString *> *anchorPaths = [NSMutableSet set];
    const char *anchors[] = {"DKGlassTabBarProxy", "DKPromptContent", "DKSettingsRow"};
    for (NSUInteger index = 0; index < 3; index++) {
        Class cls = objc_getClass(anchors[index]);
        NSString *path = cls ? DKLoadGuardString(class_getImageName(cls)) : nil;
        if (path.length) [anchorPaths addObject:path];
    }
    NSMutableArray *images = [NSMutableArray array];
    Dl_info own = DKLoadGuardImageInfo();
    for (uint32_t index = 0; index < _dyld_image_count() && images.count < 8; index++) {
        NSString *path = DKLoadGuardString(_dyld_get_image_name(index));
        NSString *name = path.lastPathComponent.lowercaseString;
        BOOL named = [@[@"dykiller.dylib", @"douyin-assistant.dylib", @"douyinassistant.dylib"] containsObject:name];
        BOOL current = _dyld_get_image_header(index) == own.dli_fbase;
        if (!named && !current && ![anchorPaths containsObject:path]) continue;
        NSMutableDictionary *fields = [DKLoadGuardPathFields(path) mutableCopy];
        fields[@"index"] = @(images.count);
        fields[@"current_image"] = @(current);
        [images addObject:fields];
    }
    return images;
}

NSDictionary *DKRuntimeLoadGuardDiagnostics(void) {
    Dl_info image = DKLoadGuardImageInfo();
    NSMutableDictionary *fields = [DKLoadGuardPathFields(DKLoadGuardString(image.dli_fname)) mutableCopy];
    fields[@"pid"] = @(getpid());
    fields[@"primary_image"] = @(DKRuntimeLoadGuardShouldInitialize());
    fields[@"plugin_image_count"] = @(DKRuntimeLoadGuardLoadedImages().count);
    return fields;
}

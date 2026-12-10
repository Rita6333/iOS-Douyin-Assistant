#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
// Observe the arguments and return objects of native calls that the host has already initiated.
#import "DKRecentShareTraceHooks.h"
#import "DKRecentShareDiagnostics.h"
#import "DKRuntimeLog.h"
#import <objc/runtime.h>
#include <string.h>

static const char *DKShareTraceType(const char *type) {
    if (!type) return "";
    type += strspn(type, "rnNoORV");
    return type[0] == '@' && type[1] == '"' ? "@" : type;
}

static void DKShareTraceObserve(dispatch_block_t observation) {
    @try {
        if (DKRuntimeLogEnabled()) observation();
    } @catch (__unused NSException *exception) {
        // Host class metadata can change between versions. Always leave the original call in control.
    }
}

%group DKRecentShareSendTrace
%hook DKTraceShareService
- (id)sendMessageWithRequest:(id)request completion:(id)completion {
    DKShareTraceObserve(^{ DKRecentShareObserveRequest(self, request, completion); });
    id task = %orig;
    DKShareTraceObserve(^{ DKRecentShareObserveObjectStructure(task, @"send_task"); });
    return task;
}
%end
%end

%group DKRecentShareContextGetterTrace
%hook DKTraceShareRequest
- (id)shareContext {
    id context = %orig;
    DKShareTraceObserve(^{ DKRecentShareObserveContext(context); });
    return context;
}
%end
%end

%group DKRecentShareListGetterTrace
%hook DKTraceShareRequest
- (id)shareList {
    id list = %orig;
    DKShareTraceObserve(^{ DKRecentShareObserveObjectStructure(list, @"request_targets"); });
    return list;
}
%end
%end

%group DKRecentShareLoadTrace
%hook DKTraceRecentDataSource
- (id)loadShareListWithContext:(id)context maxCount:(long long)maxCount {
    id list = %orig;
    DKShareTraceObserve(^{
        DKRecentShareObserveContext(context);
        DKRecentShareObserveObjectStructure(list, @"recent_list");
    });
    return list;
}
%end
%end

%group DKRecentShareSortTrace
%hook DKTraceRecentDataSource
- (id)p_sortedInfoModelListFromRecentShared:(id)models {
    id list = %orig;
    DKShareTraceObserve(^{ DKRecentShareObserveObjectStructure(list, @"sorted_recent_models"); });
    return list;
}
%end
%end

%group DKRecentShareContactsTrace
%hook DKTraceContactListService
- (id)getRecentSharedModelsWithIMShareModel:(id)shareModel {
    id list = %orig;
    DKShareTraceObserve(^{
        DKRecentShareObserveObjectStructure(shareModel, @"recent_IMShareModel");
        DKRecentShareObserveObjectStructure(list, @"recent_contact_models");
    });
    return list;
}
%end
%end

%group DKRecentShareUpdateTrace
%hook DKTraceShareModuleService
- (void)updateRecentSharedWithShareModelList:(id)models {
    %orig;
    DKShareTraceObserve(^{ DKRecentShareObserveObjectStructure(models, @"recent_update_models"); });
}
%end
%end

typedef void (^DKShareTraceInstaller)(Class cls);

struct DKShareTraceEntry {
    __unsafe_unretained NSString *className;
    SEL selector;
    const char *resultType;
    const char *parameterTypes[2];
    DKShareTraceInstaller install;
};

static BOOL DKShareTraceSignatureMatches(Method method, const struct DKShareTraceEntry *entry) {
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    NSMethodSignature *sig = encoding ? [NSMethodSignature signatureWithObjCTypes:encoding] : nil;
    NSUInteger parameters = (entry->parameterTypes[0] != NULL) + (entry->parameterTypes[1] != NULL);
    if (!sig || sig.numberOfArguments != 2 + parameters
        || strcmp(DKShareTraceType(sig.methodReturnType), entry->resultType) != 0
        || strcmp(DKShareTraceType([sig getArgumentTypeAtIndex:0]), "@") != 0
        || strcmp(DKShareTraceType([sig getArgumentTypeAtIndex:1]), ":") != 0) return NO;
    for (NSUInteger index = 0; index < parameters; index++) {
        if (strcmp(DKShareTraceType([sig getArgumentTypeAtIndex:index + 2]), entry->parameterTypes[index]) != 0) return NO;
    }
    return YES;
}

void DKRecentShareInstallTraceHooks(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKRecentShareInstallTraceHooks(); });
        return;
    }
    // +initialize 等过程可重入。状态只在主线程修改，缺少的类待面板入口再尝试。
    static BOOL installing, complete;
    if (installing || complete) return;
    installing = YES;
    @try {
        const struct DKShareTraceEntry entries[] = {
            {@"AWEIMShareImpl.ShareServiceImpl", @selector(sendMessageWithRequest:completion:), "@", {"@", "@?"}, ^(Class cls) {
                %init(DKRecentShareSendTrace, DKTraceShareService = cls);
            }},
            {@"AWEIMShareMessageSendRequest", @selector(shareContext), "@", {}, ^(Class cls) {
                %init(DKRecentShareContextGetterTrace, DKTraceShareRequest = cls);
            }},
            {@"AWEIMShareMessageSendRequest", @selector(shareList), "@", {}, ^(Class cls) {
                %init(DKRecentShareListGetterTrace, DKTraceShareRequest = cls);
            }},
            {@"AWEIMShareRecentSharedDataSource", @selector(loadShareListWithContext:maxCount:), "@", {"@", "q"}, ^(Class cls) {
                %init(DKRecentShareLoadTrace, DKTraceRecentDataSource = cls);
            }},
            {@"AWEIMShareRecentSharedDataSource", @selector(p_sortedInfoModelListFromRecentShared:), "@", {"@"}, ^(Class cls) {
                %init(DKRecentShareSortTrace, DKTraceRecentDataSource = cls);
            }},
            {@"AWEIMShareBasicImpl.ShareContactListServiceImpl", @selector(getRecentSharedModelsWithIMShareModel:), "@", {"@"}, ^(Class cls) {
                %init(DKRecentShareContactsTrace, DKTraceContactListService = cls);
            }},
            {@"AWEIMShareModuleService", @selector(updateRecentSharedWithShareModelList:), "v", {"@"}, ^(Class cls) {
                %init(DKRecentShareUpdateTrace, DKTraceShareModuleService = cls);
            }}
        };
        enum { count = sizeof(entries) / sizeof(entries[0]) };
        static BOOL installed[count], reported[count];
        NSUInteger remaining = 0;
        for (NSUInteger i = 0; i < count; i++) {
            if (installed[i]) continue;
            const struct DKShareTraceEntry *entry = &entries[i];
            @try {
                Class cls = NSClassFromString(entry->className);
                Method method = cls ? class_getInstanceMethod(cls, entry->selector) : NULL;
                if (DKShareTraceSignatureMatches(method, entry)) {
                    entry->install(cls);
                    installed[i] = YES;
                    continue;
                }
            } @catch (__unused NSException *exception) {}
            remaining++;
            if (!reported[i]) {
                DKShareTraceObserve(^{
                    DKRuntimeLogEvent(@"recent_share", @"trace_hook_unavailable", @{
                        @"class": entry->className, @"selector": NSStringFromSelector(entry->selector)});
                    reported[i] = YES;
                });
            }
        }
        complete = remaining == 0;
    } @finally {
        installing = NO;
    }
}

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    @autoreleasepool {
        DKRecentShareInstallTraceHooks();
    }
}

// DKRecentShareDiagnostics.m — 只读分享元数据，后台分页写入，不读取目标内容或调用发送方法。
#import "DKRecentShareDiagnostics.h"
#import "DKShareRuntimeMetadata.h"
#import "DKRecentShareTraceHooks.h"
#import "DKRuntimeLog.h"
#import <objc/runtime.h>

static char kDKRecentShareButtonAttemptKey;
static NSMutableSet<NSString *> *gObservedButtonActions;
static NSMutableSet<NSString *> *gObservedMetadata;
static NSMutableSet<NSString *> *gRecordedObjectRoles;
static NSMutableSet<NSString *> *gEmittedMetadataPages;
static NSUInteger gMetadataEvents;
typedef NS_ENUM(NSUInteger, DKRecentShareBudget) {
    DKRecentShareBudgetStatic,
    DKRecentShareBudgetFirstRole,
    DKRecentShareBudgetObjectSummary,
    DKRecentShareBudgetCritical,
    DKRecentShareBudgetModels,
    DKRecentShareBudgetUI,
    DKRecentShareBudgetCallback,
    DKRecentShareBudgetCount
};
static NSUInteger gBudgetEvents[DKRecentShareBudgetCount];
static BOOL gBudgetCapped[DKRecentShareBudgetCount];

static NSUInteger DKRecentShareBudgetLimit(DKRecentShareBudget budget) {
    if (budget == DKRecentShareBudgetFirstRole) return 16;
    if (budget == DKRecentShareBudgetObjectSummary) return 32;
    return budget == DKRecentShareBudgetCallback ? 16 : budget == DKRecentShareBudgetUI ? 24 : 96;
}

static NSString *DKRecentShareBudgetName(DKRecentShareBudget budget) {
    switch (budget) {
        case DKRecentShareBudgetStatic: return @"static";
        case DKRecentShareBudgetFirstRole: return @"first_role_summaries";
        case DKRecentShareBudgetObjectSummary: return @"object_summaries";
        case DKRecentShareBudgetCritical: return @"request_context";
        case DKRecentShareBudgetModels: return @"recipient_models";
        case DKRecentShareBudgetUI: return @"ui_other";
        default: return @"callback";
    }
}

static DKRecentShareBudget DKRecentShareObjectBudget(NSString *role) {
    if ([role isEqualToString:@"send_request"] || [role isEqualToString:@"share_context"] ||
        [role isEqualToString:@"request_targets"] || [role isEqualToString:@"share_service"]) return DKRecentShareBudgetCritical;
    if ([role isEqualToString:@"send_button"] || [role isEqualToString:@"send_target"] ||
        [role isEqualToString:@"selection_section"] || [role isEqualToString:@"send_task"]) return DKRecentShareBudgetUI;
    return DKRecentShareBudgetModels;
}

static dispatch_queue_t DKRecentShareMetadataQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.dykiller.share-metadata", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
        gObservedMetadata = [NSMutableSet set];
        gRecordedObjectRoles = [NSMutableSet set];
        gEmittedMetadataPages = [NSMutableSet set];
    });
    return queue;
}

static void DKRecentShareWriteEvent(NSString *event, NSDictionary *fields, DKRecentShareBudget budget) {
    DKRuntimeLogEvent(@"recent_share", event, fields);
    gBudgetEvents[budget]++;
    gMetadataEvents++;
    // 在独立 utility 队列排空日志，每批八条，不阻塞 UIKit 主线程。
    if (gMetadataEvents % 8 == 0) DKRuntimeLogFlush();
}

static BOOL DKRecentShareEmit(NSString *event, NSDictionary *fields, DKRecentShareBudget budget) {
    if (!DKRuntimeLogEnabled() || gBudgetCapped[budget]) return NO;
    NSUInteger limit = DKRecentShareBudgetLimit(budget);
    // 每个固定角色只有一条首条记录，16 个名额全部留给摘要。
    if (budget == DKRecentShareBudgetFirstRole) {
        DKRecentShareWriteEvent(event, fields, budget);
        gBudgetCapped[budget] = gBudgetEvents[budget] >= limit;
        return YES;
    }
    // 每组预留一条截断说明，静态快照额外预留结束记录；callback 的额度独立于类声明。
    NSUInteger reserved = budget == DKRecentShareBudgetStatic ? 2 : 1;
    if (gBudgetEvents[budget] >= limit - reserved) {
        gBudgetCapped[budget] = YES;
        DKRecentShareWriteEvent(@"metadata_limit", @{@"budget": DKRecentShareBudgetName(budget),
            @"recorded_events": @(gBudgetEvents[budget]), @"limit": @(limit)}, budget);
        DKRuntimeLogFlush();
        return NO;
    }
    DKRecentShareWriteEvent(event, fields, budget);
    return YES;
}

static void DKRecentShareEmitClass(Class cls, NSString *role, DKRecentShareBudget budget) {
    if (!cls || !DKRuntimeLogEnabled() || gBudgetCapped[budget]) return;
    const char *imageName = class_getImageName(cls);
    NSString *image = imageName ? [NSString stringWithUTF8String:imageName] : @"";
    // UI/集合的系统实现不提供业务模型信息，也不占用请求及收件人的预留额度。
    if (budget != DKRecentShareBudgetStatic && ([image hasPrefix:@"/System/Library/"] || [image hasPrefix:@"/usr/lib/"])) return;
    for (NSDictionary *page in DKShareRuntimeClassMetadata(cls, budget == DKRecentShareBudgetUI ? 0 : 3)) {
        NSString *key = [NSString stringWithFormat:@"%@|%@|%@", page[@"class"], page[@"kind"], page[@"page"]];
        if ([gEmittedMetadataPages containsObject:key]) continue;
        NSMutableDictionary *fields = [page mutableCopy];
        fields[@"role"] = role ?: @"";
        if (!DKRecentShareEmit(@"metadata_page", fields, budget)) break;
        [gEmittedMetadataPages addObject:key];
    }
}

void DKRecentShareCaptureDiagnostics(void) {
    if (!DKRuntimeLogEnabled()) return;
    DKRecentShareInstallTraceHooks();
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_async(DKRecentShareMetadataQueue(), ^{
            if (!DKRuntimeLogEnabled()) return;
            NSArray<NSString *> *names = @[
                @"AWEIMShareMessageSendRequest", @"AWEIMShareMessageSendResponse", @"AWEShareContext",
                @"AWEIMShareImpl.ShareServiceImpl", @"AWEIMShareBasicImpl.ShareContactListServiceImpl",
                @"AWEIMShareRecentSharedDataSource", @"AWEIMShareModuleService", @"HTSService",
                @"AWEShareCommonImpl", @"AWEIMShareServiceUtils"
            ];
            DKRecentShareEmit(@"focused_snapshot", @{@"requested_classes": @(names.count), @"static_event_budget": @96,
                @"first_role_event_budget": @(DKRecentShareBudgetLimit(DKRecentShareBudgetFirstRole)),
                @"object_summary_event_budget": @(DKRecentShareBudgetLimit(DKRecentShareBudgetObjectSummary)),
                @"request_context_event_budget": @96, @"recipient_event_budget": @96,
                @"ui_event_budget": @24, @"callback_event_budget": @16}, DKRecentShareBudgetStatic);
            NSMutableArray<NSArray<NSDictionary *> *> *classPages = [NSMutableArray array];
            NSUInteger maximumPages = 0;
            for (NSString *name in names) {
                Class cls = NSClassFromString(name);
                if (!cls) { DKRecentShareEmit(@"class_missing", @{@"class": name}, DKRecentShareBudgetStatic); continue; }
                NSArray *pages = DKShareRuntimeClassMetadata(cls, 3);
                [classPages addObject:pages];
                maximumPages = MAX(maximumPages, pages.count);
            }
            // 交错输出，避免单个大类占满静态额度后工厂/服务类完全没有声明。
            for (NSUInteger index = 0; index < maximumPages && !gBudgetCapped[DKRecentShareBudgetStatic]; index++) {
                for (NSArray<NSDictionary *> *pages in classPages) {
                    if (index >= pages.count) continue;
                    NSDictionary *page = pages[index];
                    NSString *key = [NSString stringWithFormat:@"%@|%@|%@", page[@"class"], page[@"kind"], page[@"page"]];
                    if ([gEmittedMetadataPages containsObject:key]) continue;
                    NSMutableDictionary *fields = [page mutableCopy];
                    fields[@"role"] = @"focused";
                    if (!DKRecentShareEmit(@"metadata_page", fields, DKRecentShareBudgetStatic)) break;
                    [gEmittedMetadataPages addObject:key];
                }
            }
            DKRecentShareWriteEvent(@"focused_snapshot_finished", @{@"recorded_events": @(gBudgetEvents[DKRecentShareBudgetStatic]),
                @"capped": @(gBudgetCapped[DKRecentShareBudgetStatic])}, DKRecentShareBudgetStatic);
            DKRuntimeLogFlush();
        });
    });
}

void DKRecentShareObserveObjectStructure(id object, NSString *role) {
    if (!DKRuntimeLogEnabled()) return;
    // 数组只取数量和前三个元素的实际类。其他对象只读取 isa 和声明的元数据。
    NSArray<Class> *elementClasses;
    NSDictionary *summary = DKShareRuntimeObjectMetadataWithElementClasses(object, &elementClasses);
    Class cls = object ? object_getClass(object) : Nil;
    BOOL isArray = summary[@"count"] != nil;
    NSString *label = [role copy] ?: @"object";
    DKRecentShareBudget budget = DKRecentShareObjectBudget(label);
    dispatch_async(DKRecentShareMetadataQueue(), ^{
        if (!DKRuntimeLogEnabled()) return;
        // 空对象/空数组仍可记录，首条额度保留给该角色第一次实际对象或非空目标列表。
        BOOL hasSample = cls && (!isArray || [summary[@"count"] unsignedIntegerValue] > 0);
        BOOL firstRole = hasSample && !gBudgetCapped[DKRecentShareBudgetFirstRole] && ![gRecordedObjectRoles containsObject:label];
        DKRecentShareBudget summaryBudget = firstRole ? DKRecentShareBudgetFirstRole : DKRecentShareBudgetObjectSummary;
        if (gBudgetCapped[summaryBudget] && gBudgetCapped[budget]) return;
        NSString *key = [NSString stringWithFormat:@"object|%@|%@|%@|%@|%@|%@", label, summary[@"class"],
            summary[@"count"] ?: @"", summary[@"element_0_class"] ?: @"", summary[@"element_1_class"] ?: @"", summary[@"element_2_class"] ?: @""];
        if ([gObservedMetadata containsObject:key]) return;
        if (!gBudgetCapped[summaryBudget]) {
            NSMutableDictionary *fields = [summary mutableCopy];
            fields[@"role"] = label;
            if (DKRecentShareEmit(@"object_structure", fields, summaryBudget)) {
                [gObservedMetadata addObject:key];
                if (firstRole) [gRecordedObjectRoles addObject:label];
            }
        }
        // Foundation 集合的实现不是业务模型，不导出其系统方法。
        if (!isArray) DKRecentShareEmitClass(cls, label, budget);
        for (Class elementClass in elementClasses) {
            DKRecentShareEmitClass(elementClass, [label stringByAppendingString:@"_element"], budget);
        }
    });
}

void DKRecentShareObserveCallback(id callback, NSString *role) {
    if (!DKRuntimeLogEnabled()) return;
    NSDictionary *metadata = DKShareRuntimeBlockMetadata(callback);
    NSString *label = [role copy] ?: @"callback";
    dispatch_async(DKRecentShareMetadataQueue(), ^{
        if (!DKRuntimeLogEnabled() || gBudgetCapped[DKRecentShareBudgetCallback]) return;
        NSString *key = [NSString stringWithFormat:@"block|%@|%@|%@", label, metadata[@"signature"], metadata[@"reason"]];
        if ([gObservedMetadata containsObject:key]) return;
        [gObservedMetadata addObject:key];
        NSMutableDictionary *fields = [metadata mutableCopy];
        NSString *signature = fields[@"signature"];
        [fields removeObjectForKey:@"signature"];
        fields[@"role"] = label;
        DKRecentShareEmit(@"callback_structure", fields, DKRecentShareBudgetCallback);
        for (NSUInteger offset = 0; offset < signature.length; offset += 240) {
            NSString *part = [signature substringWithRange:NSMakeRange(offset, MIN((NSUInteger)240, signature.length - offset))];
            DKRecentShareEmit(@"callback_signature", @{@"role": label, @"part": @(offset / 240), @"types": part}, DKRecentShareBudgetCallback);
        }
    });
}

void DKRecentShareObserveContext(id context) {
    DKRecentShareObserveObjectStructure(context, @"share_context");
}

void DKRecentShareObserveRequest(id service, id request, id callback) {
    DKRecentShareObserveCallback(callback, @"send_completion");
    DKRecentShareObserveObjectStructure(request, @"send_request");
    DKRecentShareObserveObjectStructure(service, @"share_service");
}

void DKRecentShareObserveSelection(id section, id contactList) {
    if (!DKRuntimeLogEnabled()) return;
    DKRecentShareObserveObjectStructure(section, @"selection_section");
    DKRecentShareObserveObjectStructure(contactList, @"selection_list");
}

void DKRecentShareObserveSendButton(UIControl *button) {
    if (!NSThread.isMainThread) {
        __weak UIControl *weakButton = button;
        dispatch_async(dispatch_get_main_queue(), ^{ DKRecentShareObserveSendButton(weakButton); });
        return;
    }
    if (!DKRuntimeLogEnabled() || ![button isKindOfClass:UIControl.class]) return;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    NSNumber *lastAttempt = objc_getAssociatedObject(button, &kDKRecentShareButtonAttemptKey);
    if (lastAttempt && now - lastAttempt.doubleValue < 5.0) return;
    objc_setAssociatedObject(button, &kDKRecentShareButtonAttemptKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIControl *weakButton = button;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIControl *control = weakButton;
        if (!control || !DKRuntimeLogEnabled()) return;
        if (!gObservedButtonActions) gObservedButtonActions = [NSMutableSet set];
        DKRecentShareObserveObjectStructure(control, @"send_button");
        NSUInteger newRecords = 0;
        NSUInteger handlers = 0;
        UIControlEvents events = control.allControlEvents;
        for (id target in control.allTargets) {
            id actualTarget = target == NSNull.null ? nil : target;
            if (actualTarget) DKRecentShareObserveObjectStructure(actualTarget, @"send_target");
            // UIKit target/action 查询要求单一事件位，AllEvents 组合掩码可能返回空数组。
            for (NSUInteger bit = 0; bit < sizeof(UIControlEvents) * 8; bit++) {
                UIControlEvents event = (UIControlEvents)((NSUInteger)1 << bit);
                if (!(events & event)) continue;
                for (NSString *action in [control actionsForTarget:actualTarget forControlEvent:event]) {
                    handlers++;
                    NSString *targetName = actualTarget ? NSStringFromClass([actualTarget class]) : @"responder_chain";
                    NSString *key = [NSString stringWithFormat:@"%@|%@|%@|%llu", NSStringFromClass(control.class), targetName, action, (unsigned long long)event];
                    if ([gObservedButtonActions containsObject:key] || newRecords >= 16) continue;
                    if (gObservedButtonActions.count >= 256) [gObservedButtonActions removeAllObjects];
                    [gObservedButtonActions addObject:key];
                    Method method = actualTarget ? class_getInstanceMethod([actualTarget class], NSSelectorFromString(action)) : NULL;
                    const char *types = method ? method_getTypeEncoding(method) : NULL;
                    DKRuntimeLogEvent(@"recent_share", @"send_button_action", @{
                        @"button_class": NSStringFromClass(control.class), @"target_class": targetName,
                        @"selector": action, @"types": types ? [NSString stringWithUTF8String:types] : @"",
                        @"control_event": @((unsigned long long)event)
                    });
                    newRecords++;
                }
            }
        }
        if (!handlers) {
            NSString *key = [NSStringFromClass(control.class) stringByAppendingString:@"|missing_actions_v2"];
            if (![gObservedButtonActions containsObject:key]) {
                [gObservedButtonActions addObject:key];
                DKRuntimeLogEvent(@"recent_share", @"send_button_actions_missing", @{@"button_class": NSStringFromClass(control.class), @"control_events": @((unsigned long long)events)});
            }
        }
    });
}

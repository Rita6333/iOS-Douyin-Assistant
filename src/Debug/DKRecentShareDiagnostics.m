// DKRecentShareDiagnostics.m — 仅记录类名、方法编码与按钮 target/action，不读取目标内容。
#import "DKRecentShareDiagnostics.h"
#import "DKRuntimeLog.h"
#import <objc/runtime.h>
#import <stdlib.h>

static char kDKRecentShareButtonCapturedKey;
static char kDKRecentShareButtonAttemptKey;
static NSMutableSet<NSString *> *gObservedSelectionClasses;
static NSMutableSet<NSString *> *gObservedButtonActions;
static NSMutableSet<NSString *> *gRecordedRuntimeClasses;

static NSObject *DKRecentShareMetadataLock(void) {
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    return lock;
}

static NSUInteger DKRecentShareMethodPriority(NSString *selector) {
    NSString *name = selector.lowercaseString;
    static NSArray<NSString *> *words;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ words = @[@"recent", @"last", @"send", @"sharecontact", @"conversation", @"share", @"contact"]; });
    for (NSUInteger index = 0; index < words.count; index++) {
        if ([name containsString:words[index]]) return index;
    }
    return NSNotFound;
}

static void DKRecentShareAppendMethods(Class cls, NSString *prefix, NSUInteger limit, NSMutableDictionary *fields) {
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    NSMutableArray<NSDictionary *> *selected = [NSMutableArray array];
    for (unsigned int index = 0; index < count; index++) {
        NSString *selector = NSStringFromSelector(method_getName(methods[index]));
        NSUInteger priority = DKRecentShareMethodPriority(selector);
        if (priority == NSNotFound) continue;
        const char *encoding = method_getTypeEncoding(methods[index]);
        [selected addObject:@{@"selector": selector, @"types": encoding ? [NSString stringWithUTF8String:encoding] : @"", @"priority": @(priority)}];
    }
    free(methods);
    [selected sortUsingComparator:^NSComparisonResult(NSDictionary *left, NSDictionary *right) {
        NSComparisonResult result = [left[@"priority"] compare:right[@"priority"]];
        return result == NSOrderedSame ? [left[@"selector"] compare:right[@"selector"]] : result;
    }];
    for (NSUInteger index = 0; index < MIN(limit, selected.count); index++) {
        fields[[NSString stringWithFormat:@"%@%lu_selector", prefix, (unsigned long)index]] = selected[index][@"selector"];
        fields[[NSString stringWithFormat:@"%@%lu_types", prefix, (unsigned long)index]] = selected[index][@"types"];
    }
}

static void DKRecentShareLogClass(Class cls, NSString *event) {
    if (!cls) return;
    NSString *name = NSStringFromClass(cls);
    @synchronized (DKRecentShareMetadataLock()) {
        if (!gRecordedRuntimeClasses) gRecordedRuntimeClasses = [NSMutableSet set];
        if ([gRecordedRuntimeClasses containsObject:name]) return;
        [gRecordedRuntimeClasses addObject:name];
    }
    Class parent = class_getSuperclass(cls);
    NSMutableDictionary *fields = [@{@"class": name,
        @"superclass": parent ? NSStringFromClass(parent) : @""} mutableCopy];
    DKRecentShareAppendMethods(cls, @"instance_", 6, fields);
    DKRecentShareAppendMethods(object_getClass(cls), @"class_", 3, fields);
    DKRuntimeLogEvent(@"recent_share", event, fields);
}

static NSUInteger DKRecentShareClassPriority(NSString *name) {
    BOOL module = [name containsString:@"AWEIMShareImpl"] || [name hasPrefix:@"AWEShare"]
        || [name hasPrefix:@"AWEIMShare"] || [name hasPrefix:@"IESIMShare"];
    if (!module) return NSNotFound;
    NSString *lower = name.lowercaseString;
    if ([lower containsString:@"recent"] || [lower containsString:@"history"] || [lower containsString:@"last"]) return 0;
    if ([lower containsString:@"send"] || [lower containsString:@"service"]) return 1;
    if ([lower containsString:@"contact"] || [lower containsString:@"conversation"]) return 2;
    return 3;
}

void DKRecentShareCaptureDiagnostics(void) {
    if (!DKRuntimeLogEnabled()) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            unsigned int count = 0;
            Class *classes = objc_copyClassList(&count);
            NSMutableArray<NSDictionary *> *candidates = [NSMutableArray array];
            for (unsigned int index = 0; index < count; index++) {
                NSString *name = NSStringFromClass(classes[index]);
                NSUInteger priority = DKRecentShareClassPriority(name);
                if (priority == NSNotFound) continue;
                [candidates addObject:@{@"name": name, @"priority": @(priority)}];
            }
            free(classes);
            [candidates sortUsingComparator:^NSComparisonResult(NSDictionary *left, NSDictionary *right) {
                NSComparisonResult result = [left[@"priority"] compare:right[@"priority"]];
                return result == NSOrderedSame ? [left[@"name"] compare:right[@"name"]] : result;
            }];
            NSUInteger selected = MIN((NSUInteger)40, candidates.count);
            DKRuntimeLogEvent(@"recent_share", @"runtime_snapshot", @{@"matched_classes": @(candidates.count), @"recorded_classes": @(selected)});
            for (NSUInteger index = 0; index < selected; index++) {
                DKRecentShareLogClass(NSClassFromString(candidates[index][@"name"]), @"runtime_class");
            }
        });
    });
}

void DKRecentShareObserveSelection(id section, id contactList) {
    if (!DKRuntimeLogEnabled()) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKRecentShareObserveSelection(section, contactList); });
        return;
    }
    DKRecentShareCaptureDiagnostics();
    if (!gObservedSelectionClasses) gObservedSelectionClasses = [NSMutableSet set];
    NSString *sectionName = section ? NSStringFromClass([section class]) : @"";
    NSString *listName = contactList ? NSStringFromClass([contactList class]) : @"";
    NSString *key = [sectionName stringByAppendingFormat:@"|%@", listName];
    if ([gObservedSelectionClasses containsObject:key]) return;
    [gObservedSelectionClasses addObject:key];
    DKRuntimeLogEvent(@"recent_share", @"selection_structure", @{@"section_class": sectionName, @"list_class": listName});
    if (section) DKRecentShareLogClass([section class], @"selection_class");
    if (contactList) DKRecentShareLogClass([contactList class], @"contact_list_class");
}

void DKRecentShareObserveSendButton(UIControl *button) {
    if (!DKRuntimeLogEnabled() || ![button isKindOfClass:UIControl.class]
        || objc_getAssociatedObject(button, &kDKRecentShareButtonCapturedKey)) return;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    NSNumber *lastAttempt = objc_getAssociatedObject(button, &kDKRecentShareButtonAttemptKey);
    if (lastAttempt && now - lastAttempt.doubleValue < 5.0) return;
    objc_setAssociatedObject(button, &kDKRecentShareButtonAttemptKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(button, &kDKRecentShareButtonCapturedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIControl *weakButton = button;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIControl *control = weakButton;
        if (!control || !DKRuntimeLogEnabled()) return;
        if (!gObservedButtonActions) gObservedButtonActions = [NSMutableSet set];
        DKRecentShareLogClass(control.class, @"send_button_class");
        NSUInteger recorded = 0;
        for (id target in control.allTargets) {
            if (recorded >= 8) break;
            id actualTarget = target == NSNull.null ? nil : target;
            NSArray<NSString *> *actions = [control actionsForTarget:actualTarget forControlEvent:UIControlEventAllEvents];
            for (NSString *action in actions) {
                if (recorded++ >= 8) break;
                NSString *targetName = actualTarget ? NSStringFromClass([actualTarget class]) : @"responder_chain";
                NSString *key = [NSString stringWithFormat:@"%@|%@|%@|%lu", NSStringFromClass(control.class), targetName, action, (unsigned long)control.allControlEvents];
                if ([gObservedButtonActions containsObject:key]) continue;
                [gObservedButtonActions addObject:key];
                Method method = actualTarget ? class_getInstanceMethod([actualTarget class], NSSelectorFromString(action)) : NULL;
                const char *types = method ? method_getTypeEncoding(method) : NULL;
                DKRuntimeLogEvent(@"recent_share", @"send_button_action", @{
                    @"button_class": NSStringFromClass(control.class),
                    @"target_class": targetName,
                    @"selector": action,
                    @"types": types ? [NSString stringWithUTF8String:types] : @"",
                    @"control_events": @(control.allControlEvents)
                });
            }
            if (actualTarget) DKRecentShareLogClass([actualTarget class], @"send_target_class");
        }
        if (!recorded) {
            // 首次布局可能早于 addTarget，最多每五秒重试结构读取。
            objc_setAssociatedObject(control, &kDKRecentShareButtonCapturedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            NSString *key = [NSStringFromClass(control.class) stringByAppendingString:@"|missing_actions"];
            if (![gObservedButtonActions containsObject:key]) {
                [gObservedButtonActions addObject:key];
                DKRuntimeLogEvent(@"recent_share", @"send_button_actions_missing", @{@"button_class": NSStringFromClass(control.class)});
            }
        }
    });
}

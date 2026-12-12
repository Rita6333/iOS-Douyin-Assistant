#import "DKHookCoverage.h"
#import <dlfcn.h>
#include <inttypes.h>
#if __has_feature(ptrauth_calls)
#include <ptrauth.h>
#endif

static NSMutableDictionary<NSValue *, NSDictionary *> *DKHookCoverageRecords(void) {
    static NSMutableDictionary *records;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ records = [NSMutableDictionary dictionary]; });
    return records;
}

static NSString *DKHookCoverageReason(NSString *reason) {
    static NSCharacterSet *invalidCharacters;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        invalidCharacters = [[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz_0123456789"] invertedSet];
    });
    if (!reason.length) return @"-";
    if (reason.length > 80 || [reason rangeOfCharacterFromSet:invalidCharacters].location != NSNotFound) return @"invalid_diagnostic_token";
    return [reason copy];
}

static NSString *DKHookCoverageImplementation(IMP implementation) {
    if (!implementation) return @"-";
#if __has_feature(ptrauth_calls)
    implementation = ptrauth_strip(implementation, ptrauth_key_function_pointer);
#endif
    Dl_info image = {0};
    if (!dladdr((const void *)implementation, &image) || !image.dli_fbase || !image.dli_fname) return @"unresolved_image";
    NSString *path = [NSString stringWithUTF8String:image.dli_fname];
    uintptr_t offset = (uintptr_t)implementation - (uintptr_t)image.dli_fbase;
    return [NSString stringWithFormat:@"%@+0x%" PRIxPTR, path.lastPathComponent ?: @"unknown_image", offset];
}

void DKHookCoverageSetStatus(NSString *module, NSString *className, NSString *selector,
    DKHookCoverageCounter *counter, BOOL installed, const char *encoding,
    IMP previousImplementation, NSString *reason) {
    NSValue *key = [NSValue valueWithPointer:counter];
    NSMutableDictionary *records = DKHookCoverageRecords();
    NSDictionary *status = @{
        @"module": module, @"class": className, @"selector": selector, @"installed": @(installed),
        @"encoding": encoding ? [NSString stringWithUTF8String:encoding] ?: @"-" : @"-",
        @"previousImp": DKHookCoverageImplementation(previousImplementation), @"reason": DKHookCoverageReason(reason),
    };
    @synchronized (records) {
        NSDictionary *previous = records[key];
        if ([previous[@"status"] isEqualToDictionary:status]) return;
        records[key] = @{@"status": status, @"lastError": status[@"reason"]};
    }
    if (!installed) NSLog(@"[DYKiller] %@ skipped %@ %@ (%@)", module, className, selector, status[@"reason"]);
}

void DKHookCoverageSetLastError(DKHookCoverageCounter *counter, NSString *reason) {
    NSValue *key = [NSValue valueWithPointer:counter];
    NSMutableDictionary *records = DKHookCoverageRecords();
    @synchronized (records) {
        NSDictionary *status = records[key][@"status"];
        if (status) records[key] = @{@"status": status, @"lastError": DKHookCoverageReason(reason)};
    }
}

void DKHookCoverageLogSummary(NSString *module) {
    NSMutableDictionary *records = DKHookCoverageRecords();
    NSUInteger total = 0;
    NSUInteger installed = 0;
    @synchronized (records) {
        for (NSDictionary *record in records.allValues) {
            NSDictionary *status = record[@"status"];
            if (![status[@"module"] isEqualToString:module]) continue;
            total++;
            if ([status[@"installed"] boolValue]) installed++;
        }
    }
    NSLog(@"[DYKiller] %@: %lu/%lu mounted, %lu skipped", module, (unsigned long)installed,
        (unsigned long)total, (unsigned long)(total - installed));
}

NSString *DKHookCoverageReport(void) {
    NSMutableDictionary *records = DKHookCoverageRecords();
    NSDictionary<NSValue *, NSDictionary *> *snapshot;
    @synchronized (records) { snapshot = [records copy]; }
    NSMutableArray<NSString *> *rows = [NSMutableArray arrayWithCapacity:snapshot.count];
    [snapshot enumerateKeysAndObjectsUsingBlock:^(NSValue *key, NSDictionary *record, BOOL *stop) {
        DKHookCoverageCounter *counter = key.pointerValue;
        uint64_t hits = __atomic_load_n(&counter->hits, __ATOMIC_RELAXED);
        unsigned int configured = __atomic_load_n(&counter->configured, __ATOMIC_RELAXED);
        NSDictionary *status = record[@"status"];
        [rows addObject:[NSString stringWithFormat:@"%@ %@ %@ %@ encoding=%@ previousIMP=%@ configured=%@ hits=%" PRIu64 @" reason=%@ lastError=%@",
            status[@"module"], status[@"class"], status[@"selector"], [status[@"installed"] boolValue] ? @"mounted" : @"skipped",
            status[@"encoding"], status[@"previousImp"], configured ? (configured == 2u ? @"yes" : @"no") : @"-",
            hits, status[@"reason"], record[@"lastError"]]];
    }];
    [rows sortUsingSelector:@selector(compare:)];
    return rows.count ? [rows componentsJoinedByString:@"\n"] : @"尚无 Hook 登记";
}

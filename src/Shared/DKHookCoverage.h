#ifndef DKHookCoverage_h
#define DKHookCoverage_h

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <stdint.h>

typedef struct {
    uint64_t hits;
    unsigned int configured;
} DKHookCoverageCounter;

#ifdef __cplusplus
extern "C" {
#endif
// Counters have static lifetime. Reasons are fixed tokens, with no user data.
void DKHookCoverageSetStatus(NSString *module, NSString *className, NSString *selector,
    DKHookCoverageCounter *counter, BOOL installed, const char *encoding,
    IMP previousImplementation, NSString *reason);
void DKHookCoverageSetLastError(DKHookCoverageCounter *counter, NSString *reason);
void DKHookCoverageLogSummary(NSString *module);
NSString *DKHookCoverageReport(void);
#ifdef __cplusplus
}
#endif

static inline void DKHookCoverageHit(DKHookCoverageCounter *counter) {
    __atomic_fetch_add(&counter->hits, 1, __ATOMIC_RELAXED);
}

static inline void DKHookCoverageSetConfigured(DKHookCoverageCounter *counter, BOOL configured) {
    __atomic_store_n(&counter->configured, configured ? 2u : 1u, __ATOMIC_RELAXED);
}

#endif

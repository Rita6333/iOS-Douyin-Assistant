#ifndef DKDYinsRuntime_h
#define DKDYinsRuntime_h

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

// The startup and hook status are maintained on the main thread.
NSString *DKDYinsStatus(void);

#ifdef __cplusplus
}
#endif
#endif

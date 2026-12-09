#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

BOOL DKFilterExtendedAnyActive(void);
BOOL DKFilterExtendedShouldFilter(id model, BOOL isRecommended);
BOOL DKHDRModeShouldDisableEffects(void);
BOOL DKHDRModeShouldFilterPureHDR(void);

#ifdef __cplusplus
}
#endif

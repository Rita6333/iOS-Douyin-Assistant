#import "DKRuntimeLoadGuard.h"
#import "DKLicense.h"

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    @autoreleasepool {
        if ([NSBundle.mainBundle.bundlePath.pathExtension isEqualToString:@"appex"] || [NSBundle.mainBundle objectForInfoDictionaryKey:@"NSExtension"]) return;
        DKLicenseStart();
    }
}

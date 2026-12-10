#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
// DKProgressContainerHooks.xm — 进度条容器 AWEDPlayerProgressContainerView 的统一布局入口。

#import "DouyinHeaders.h"
#import "DKProgressOffset.h"
#import "DKProgressPet.h"
#import "DKProgressTime.h"
#import "DKPlaybackOverlay.h"
#import "DKVideoFullscreen.h"

%hook AWEDPlayerProgressContainerView

- (void)layoutSubviews {
    %orig;
    DKPlaybackOverlayLayoutProgress(self);
    DKProgressUnderlineLayoutPureContainer(self);
    DKProgressTimeLayoutContainer(self);
    DKProgressOffsetLayoutContainer(self);
    DKProgressPetLayoutContainer(self);
}

%end

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    %init;
}

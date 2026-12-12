#ifndef DKVIEWS_H
#define DKVIEWS_H

#include "DKCompat.h"

id DKFormatTime(DKInteger seconds);
void DKStyleTimeLabel(id label);

// 还原自 DKProgressTimeView（二进制 0x4794 ~ 0x5a14）
@interface DKProgressTimeView : UIView {
    id _slider;
    id _leadingLabel;
    id _trailingLabel;
    DKInteger _elapsed;
    DKInteger _total;
    DKBOOL _wakeup;
    DKBOOL _inlineFits;
}
- (id)initWithFrame:(DKRect)frame;
- (void)setElapsed:(DKInteger)elapsed total:(DKInteger)total;
- (void)setWakeup:(DKBOOL)wakeup;
- (void)syncVisibility;
- (double)pixelAligned:(double)value;
- (void)refresh;
- (void)layoutLabels;
- (id)slider;
- (void)setSlider:(id)slider;
- (DKInteger)elapsed;
- (DKInteger)total;
- (DKBOOL)wakeup;
- (DKBOOL)inlineFits;
- (id)leadingLabel;
- (id)trailingLabel;
@end

#endif

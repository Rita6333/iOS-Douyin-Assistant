// DKProgressTimeView.m — 还原自类 DKProgressTimeView（二进制 0x4794 ~ 0x5a14，16 个方法）
// 结构：UIView 上挂两个 UILabel（leading / trailing），不接收触摸，读屏隐藏
// 行为：入参 elapsed / total（秒），按 mm:ss 或 h:mm:ss 显示；拖动进度条时让位给抖音大号读数
#include "DKCompat.h"
#include "DKConfig.h"
#include "DKViews.h"

@implementation DKProgressTimeView

- (id)initWithFrame:(DKRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return (id)0;
    ((void(*)(id, SEL, DKBOOL))objc_msgSend)(self, DK_SEL("setUserInteractionEnabled:"), 0);
    ((void(*)(id, SEL, DKBOOL))objc_msgSend)(self, DK_SEL("setAccessibilityElementsHidden:"), 1);

    Class labelClass = objc_getClass("UILabel");
    id leading = ((id(*)(id, SEL))objc_msgSend)((id)labelClass, DK_SEL("new"));
    id trailing = ((id(*)(id, SEL))objc_msgSend)((id)labelClass, DK_SEL("new"));
    _leadingLabel = leading;
    _trailingLabel = trailing;

    DKStyleTimeLabel(leading);
    DKStyleTimeLabel(trailing);
    ((void(*)(id, SEL, id))objc_msgSend)(self, DK_SEL("addSubview:"), leading);
    ((void(*)(id, SEL, id))objc_msgSend)(self, DK_SEL("addSubview:"), trailing);
    return self;
}

- (void)setElapsed:(DKInteger)elapsed total:(DKInteger)total {
    _elapsed = elapsed;
    _total = total;
    [self refresh];
}

- (void)setWakeup:(DKBOOL)wakeup {
    _wakeup = wakeup;
    [self refresh];
}

// 像素对齐：把浮点坐标压到屏幕 scale 的整数倍，避免 1px 抖动
- (double)pixelAligned:(double)value {
    double scale = 3.0;
    id screen = ((id(*)(id, SEL))objc_msgSend)((id)objc_getClass("UIScreen"), DK_SEL("mainScreen"));
    if (screen) scale = ((double(*)(id, SEL))objc_msgSend)(screen, DK_SEL("scale"));
    if (scale <= 0) scale = 3.0;
    return ((double)(long)(value * scale)) / scale;
}

- (void)refresh {
    if (_total <= 0) {
        [self syncVisibility];
        return;
    }
    DKBOOL playedOnly = DKFlag("DYInsProgressPlayedOnly", 0);
    id leadingText = DKFormatTime(_elapsed);
    id trailingText = playedOnly ? (id)0 : DKFormatTime(_total);
    ((void(*)(id, SEL, id))objc_msgSend)(_leadingLabel, DK_SEL("setText:"), leadingText);
    ((void(*)(id, SEL, id))objc_msgSend)(_trailingLabel, DK_SEL("setText:"), trailingText);
    [self layoutLabels];
    [self syncVisibility];
}

// 只在「有总时长」「配置开启」「不在拖动让位状态」时显示
- (void)syncVisibility {
    DKBOOL want = DKFlag("DYInsProgressTimeStyle", 0) != 0;
    DKBOOL hiddenCfg = DKFlag("DYInsProgressHide", 0);
    DKBOOL show = want && !hiddenCfg && _total > 0 && !_wakeup;
    DKSetHidden(self, show ? 0 : 1);
}

- (void)layoutLabels {
    DKInteger style = DKIntegerValue("DYInsProgressTimeStyle", 0);
    double offset = DKNumber("DYInsProgressOffset", 0);

    id leadingSize = ((id(*)(id, SEL))objc_msgSend)(_leadingLabel, DK_SEL("intrinsicContentSize"));
    (void)leadingSize;
    ((void(*)(id, SEL))objc_msgSend)(_leadingLabel, DK_SEL("sizeToFit"));
    ((void(*)(id, SEL))objc_msgSend)(_trailingLabel, DK_SEL("sizeToFit"));

    // 原实现按「两端 / 右端」两种排布：两端时已播贴左、总时长贴右；
    // 右端时合并成「已播 / 总时长」一段贴着进度条右端。宽度上限 160。
    DKRect lead = ((DKRect(*)(id, SEL))objc_msgSend)(_leadingLabel, DK_SEL("frame"));
    DKRect trail = ((DKRect(*)(id, SEL))objc_msgSend)(_trailingLabel, DK_SEL("frame"));
    lead.origin.y = [self pixelAligned:offset];
    trail.origin.y = lead.origin.y;
    if (style == 0) {
        lead.origin.x = 0;
        trail.origin.x = 160 - trail.size.width;
    } else {
        lead.origin.x = 160 - lead.size.width;
        trail.origin.x = 160;
    }
    ((void(*)(id, SEL, DKRect))objc_msgSend)(_leadingLabel, DK_SEL("setFrame:"), lead);
    ((void(*)(id, SEL, DKRect))objc_msgSend)(_trailingLabel, DK_SEL("setFrame:"), trail);
}

- (id)slider { return _slider; }
- (void)setSlider:(id)slider { _slider = slider; }
- (DKInteger)elapsed { return _elapsed; }
- (DKInteger)total { return _total; }
- (DKBOOL)wakeup { return _wakeup; }
- (DKBOOL)inlineFits { return _inlineFits; }
- (id)leadingLabel { return _leadingLabel; }
- (id)trailingLabel { return _trailingLabel; }

- (void)dealloc {
    [_leadingLabel release];
    [_trailingLabel release];
    [super dealloc];
}

@end

// 秒 -> mm:ss / h:mm:ss
id DKFormatTime(DKInteger seconds) {
    if (seconds < 0) seconds = 0;
    DKInteger h = seconds / 3600;
    DKInteger m = (seconds % 3600) / 60;
    DKInteger s = seconds % 60;
    char buf[32];
    if (h > 0) {
        // 超过一小时才带小时位
        buf[0] = '0' + (char)(h / 10);
        buf[1] = '0' + (char)(h % 10);
        buf[2] = ':';
        buf[3] = '0' + (char)(m / 10);
        buf[4] = '0' + (char)(m % 10);
        buf[5] = ':';
        buf[6] = '0' + (char)(s / 10);
        buf[7] = '0' + (char)(s % 10);
        buf[8] = 0;
    } else {
        buf[0] = '0' + (char)(m / 10);
        buf[1] = '0' + (char)(m % 10);
        buf[2] = ':';
        buf[3] = '0' + (char)(s / 10);
        buf[4] = '0' + (char)(s % 10);
        buf[5] = 0;
    }
    return DKStr(buf);
}

// 等宽数字字体，避免秒数跳动导致宽度抖动


void DKStyleTimeLabel(id label) {
    id font = ((id(*)(id, SEL, double, double))objc_msgSend)(
        (id)objc_getClass("UIFont"), DK_SEL("monospacedDigitSystemFontOfSize:weight:"), 12.0, 0.0);
    ((void(*)(id, SEL, id))objc_msgSend)(label, DK_SEL("setFont:"), font);
    id color = ((id(*)(id, SEL, double, double))objc_msgSend)(
        (id)objc_getClass("UIColor"), DK_SEL("colorWithWhite:alpha:"), 1.0, 0.92);
    ((void(*)(id, SEL, id))objc_msgSend)(label, DK_SEL("setTextColor:"), color);
}

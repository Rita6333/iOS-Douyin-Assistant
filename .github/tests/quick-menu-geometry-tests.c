#include "DKQuickMenuGeometry.h"
#include <assert.h>
#include <stdio.h>

static void CheckInside(CGRect safe, CGRect frame) {
    assert(!CGRectIsNull(frame));
    assert(frame.size.width >= 0.0 && frame.size.height >= 0.0);
    assert(CGRectContainsRect(safe, frame));
}

int main(void) {
    CGRect phone = CGRectMake(0.0, 59.0, 393.0, 759.0);
    CGRect bolt = CGRectMake(254.0, 744.0, 44.0, 44.0);
    CGRect menu = DKQuickMenuFrame(phone, bolt, CGSizeMake(352.0, 346.0));
    CheckInside(phone, menu);
    assert(CGRectGetMaxY(menu) <= CGRectGetMinY(bolt) - 11.9);
    assert(fabs(menu.size.height - 346.0) < 0.01);
    assert(fabs(CGRectGetMidX(menu) - CGRectGetMidX(phone)) < 0.01);
    CGRect right = DKQuickMenuFrame(phone, CGRectMake(337,744,44,44), CGSizeMake(352,346));
    assert(fabs(CGRectGetMidX(right) - CGRectGetMidX(phone)) < 0.01);

    CGRect landscape = CGRectMake(59.0, 0.0, 734.0, 360.0);
    menu = DKQuickMenuFrame(landscape, CGRectMake(65.0, 284.0, 44.0, 44.0), CGSizeMake(352.0, 346.0));
    CheckInside(landscape, menu);
    assert(CGRectGetMaxY(menu) <= 272.01);
    assert(fabs(CGRectGetMidX(menu) - CGRectGetMidX(landscape)) < 0.01);
    assert(menu.size.height < 346.0); // 内容滚动，窗口不越过安全区。

    CGRect small = CGRectMake(0.0, 20.0, 280.0, 280.0);
    menu = DKQuickMenuFrame(small, CGRectNull, CGSizeMake(352.0, 900.0));
    CheckInside(small, menu);
    assert(fabs(CGRectGetMidX(menu) - CGRectGetMidX(small)) < 0.01);
    assert(menu.size.width < 280.0 && menu.size.height < 280.0);

    // 已失效的锚点不能把菜单移出可视区域。
    menu = DKQuickMenuFrame(phone, CGRectMake(-200.0, -400.0, 40.0, 40.0), CGSizeMake(352.0, 346.0));
    CheckInside(phone, menu);
    assert(fabs(CGRectGetMidX(menu) - CGRectGetMidX(phone)) < 0.01);
    puts("Quick menu geometry tests passed: anchor, safe areas, landscape, large content, detached anchor.");
    return 0;
}

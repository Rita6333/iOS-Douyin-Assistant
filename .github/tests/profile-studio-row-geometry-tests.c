#include "DKProfileStudioRowGeometry.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static void Close(double actual, double expected) {
    assert(isfinite(actual));
    assert(fabs(actual - expected) < .000001);
}

static double Center(const DKPSRowRect *rects, const double *shifts, size_t first, size_t last) {
    double left = rects[first].x + shifts[first];
    double right = left + rects[first].width;
    for (size_t i = first + 1; i <= last; i++) {
        left = fmin(left, rects[i].x + shifts[i]);
        right = fmax(right, rects[i].x + shifts[i] + rects[i].width);
    }
    return (left + right) * .5;
}

static void TestNicknameEditAndSeparateDetails(void) {
    const DKPSRowRect rects[] = {
        {16, 10, 70, 24},       /* nickname */
        {96, 8, 44, 28},        /* adjacent edit control */
        {16, 46, 220, 18},      /* Douyin ID */
        {16, 74, 180, 20},      /* biography line one */
        {16, 101, 270, 20},     /* biography line two */
    };
    DKPSRowRect snapshot[5]; memcpy(snapshot, rects, sizeof(rects));
    double shifts[5];
    assert(DKPSCenterRows(rects, 5, 0, 390, shifts));
    Close(shifts[0], shifts[1]);
    Close(shifts[0], 117);
    Close(Center(rects, shifts, 0, 1), 195);
    for (size_t i = 2; i < 5; i++) Close(Center(rects, shifts, i, i), 195);
    /* One group translation would leave these rows visibly off center. */
    assert(fabs(shifts[2] - shifts[0]) > 10);
    assert(fabs(shifts[3] - shifts[4]) > 10);
    assert(memcmp(snapshot, rects, sizeof(rects)) == 0);
}

static void TestOffsetContentAndNegativeTranslation(void) {
    DKPSRowRect rects[] = {{240, 10, 100, 24}, {12, 50, 360, 18}};
    double shifts[2];
    assert(DKPSCenterRows(rects, 2, 12, 366, shifts));
    Close(shifts[0], -95);
    Close(Center(rects, shifts, 0, 0), 195);
    Close(Center(rects, shifts, 1, 1), 195);
}

static void TestOrderIndependentConnectedRow(void) {
    /* Edit and verification badges remain part of the nickname row even when
       the native subtree enumerates them in a different order. */
    DKPSRowRect ordered[] = {{20, 10, 72, 24}, {102, 9, 46, 26}, {154, 12, 16, 16}, {20, 48, 140, 18}};
    DKPSRowRect shuffled[] = {ordered[3], ordered[2], ordered[0], ordered[1]};
    double a[4], b[4];
    assert(DKPSCenterRows(ordered, 4, 0, 390, a));
    assert(DKPSCenterRows(shuffled, 4, 0, 390, b));
    Close(a[0], a[1]); Close(a[1], a[2]);
    Close(a[0], b[2]); Close(a[1], b[3]); Close(a[2], b[1]); Close(a[3], b[0]);
    Close(Center(ordered, a, 0, 2), 195);
}

static void TestTouchingRowsStayIndependent(void) {
    DKPSRowRect rows[] = {{10, 0, 90, 24}, {10, 24, 240, 18}, {10, 42, 160, 50}};
    double shifts[3];
    assert(DKPSCenterRows(rows, 3, 0, 320, shifts));
    for (size_t i = 0; i < 3; i++) Close(Center(rows, shifts, i, i), 160);
    assert(shifts[0] != shifts[1] && shifts[1] != shifts[2]);
}

static void TestMaximumCount(void) {
    DKPSRowRect rects[49]; double shifts[49];
    for (size_t i = 0; i < 49; i++) rects[i] = (DKPSRowRect){20, (double)i * 30.0, 80.0 + (double)i, 20};
    assert(DKPSCenterRows(rects, 48, 0, 390, shifts));
    for (size_t i = 0; i < 48; i++) Close(Center(rects, shifts, i, i), 195);
    assert(!DKPSCenterRows(rects, 49, 0, 390, shifts));
}

static void TestInvalidAndOversizedGeometry(void) {
    DKPSRowRect valid = {20, 0, 80, 20}; double shifts[2];
    assert(!DKPSCenterRows(NULL, 1, 0, 390, shifts));
    assert(!DKPSCenterRows(&valid, 1, 0, 390, NULL));
    assert(!DKPSCenterRows(&valid, 0, 0, 390, shifts));
    assert(!DKPSCenterRows(&valid, 1, NAN, 390, shifts));
    assert(!DKPSCenterRows(&valid, 1, 0, INFINITY, shifts));
    assert(!DKPSCenterRows(&valid, 1, 0, 119, shifts));
    DKPSRowRect invalid[] = {{NAN, 0, 80, 20}, {20, INFINITY, 80, 20}, {20, 0, 0, 20}, {20, 0, 80, -1}};
    for (size_t i = 0; i < sizeof(invalid) / sizeof(invalid[0]); i++)
        assert(!DKPSCenterRows(&invalid[i], 1, 0, 390, shifts));
    DKPSRowRect tooWide[] = {{10, 0, 300, 24}, {350, 0, 80, 24}};
    assert(!DKPSCenterRows(tooWide, 2, 0, 390, shifts));
}

int main(void) {
    TestNicknameEditAndSeparateDetails();
    TestOffsetContentAndNegativeTranslation();
    TestOrderIndependentConnectedRow();
    TestTouchingRowsStayIndependent();
    TestMaximumCount();
    TestInvalidAndOversizedGeometry();
    puts("Profile row geometry passed: nickname/edit groups, independent IDs and biography, order, bounds and invalid geometry");
    return 0;
}

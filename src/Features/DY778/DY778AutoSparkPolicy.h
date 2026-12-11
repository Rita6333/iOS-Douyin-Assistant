#ifndef DY778_AUTO_SPARK_POLICY_H
#define DY778_AUTO_SPARK_POLICY_H
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#include <limits.h>

static inline bool DY778AutoSparkUserID(const char *text, int64_t *result) {
    if (!text || *text < '1' || *text > '9') return false;
    int64_t value = 0;
    for (const char *p = text; *p; p++) {
        if (*p < '0' || *p > '9' || value > (INT64_MAX - (*p - '0')) / 10) return false;
        value = value * 10 + (*p - '0');
    }
    if (result) *result = value;
    return true;
}

static inline bool DY778AutoSparkMinute(long long value) { return value >= 0 && value < 24 * 60; }

// A submitted, failed or uncertain attempt occupies the day. Clock rollback must not resend it.
static inline bool DY778AutoSparkDue(bool enabled, bool executionAllowed, bool sameAccount, bool hasText,
                                    int minute, int scheduledMinute, int day, int attemptedDay) {
    return enabled && executionAllowed && sameAccount && hasText && DY778AutoSparkMinute(minute) &&
        DY778AutoSparkMinute(scheduledMinute) && minute >= scheduledMinute &&
        day >= 19700101 && day > attemptedDay;
}
#endif

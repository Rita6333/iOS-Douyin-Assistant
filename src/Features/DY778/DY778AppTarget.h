#ifndef DY778_APP_TARGET_H
#define DY778_APP_TARGET_H
#include <string.h>
#include <strings.h>

static inline int DY778AppTargetMatches(const char *bundleID, const char *executable) {
    if (bundleID && (strcasestr(bundleID, "aweme") != NULL || strcasestr(bundleID, "douyin") != NULL)) return 1;
    if (executable && (strcasestr(executable, "aweme") != NULL || strcasestr(executable, "douyin") != NULL)) return 1;
    return 0;
}
#endif

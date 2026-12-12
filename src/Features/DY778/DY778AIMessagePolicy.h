#ifndef DY778AIMessagePolicy_h
#define DY778AIMessagePolicy_h
#include <stdbool.h>
#include <math.h>

static inline bool DY778AIMessageIsFresh(double ageSeconds) {
    return isfinite(ageSeconds) && ageSeconds >= -5.0 && ageSeconds <= 20.0;
}

static inline bool DY778AIMessageShouldRespond(bool enabled, bool foreground, bool oneToOne,
                                                bool incomingPeer, bool hasIdentifier, bool knownTextType,
                                                bool recent, bool hasKey, bool hasModel) {
    return enabled && foreground && oneToOne && incomingPeer && hasIdentifier &&
           knownTextType && recent && hasKey && hasModel;
}

static inline bool DY778AIMessageRateAllows(unsigned dailyCount, double elapsedSeconds) {
    return dailyCount < 20 && elapsedSeconds >= 30.0;
}

#endif

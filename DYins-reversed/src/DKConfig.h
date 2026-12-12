#ifndef DKCONFIG_H
#define DKCONFIG_H

#include "DKCompat.h"

typedef struct { const char *key; double value; } DSPrefKey;

void DKRegisterDefault(const char *key, double value);
id DKObject(const char *key);
DKBOOL DKFlag(const char *key, DKBOOL fallback);
double DKNumber(const char *key, double fallback);
DKInteger DKIntegerValue(const char *key, DKInteger fallback);
void DKSetFlag(const char *key, DKBOOL value);
void DKSetNumber(const char *key, double value);
void DKPostConfigChanged(void);

#define DK_ON(key) DKFlag(key, 0)

#endif

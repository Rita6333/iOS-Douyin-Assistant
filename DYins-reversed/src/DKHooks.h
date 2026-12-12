#ifndef DKHOOKS_H
#define DKHOOKS_H
#include "DKCompat.h"

IMP DKSwizzle(Class cls, SEL sel, IMP newImp);
void DKStoreOriginal(const char *cls, const char *sel, IMP imp);
IMP DKOriginal(const char *cls, const char *sel);

void DKInstallHooks(void);
void DKBootstrapWindow(id window);

#endif

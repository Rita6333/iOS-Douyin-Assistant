#!/usr/bin/env python3
"""macOS integration: load two copies, then load guarded code beside legacy anchors."""
import pathlib
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
GUARDED = r'''
#import <Foundation/Foundation.h>
#import "DKRuntimeLoadGuard.h"
@interface DKGlassTabBarProxy : NSObject @end
@implementation DKGlassTabBarProxy @end
@interface DKPromptContent : NSObject @end
@implementation DKPromptContent @end
@interface DKSettingsRow : NSObject @end
@implementation DKSettingsRow @end
static int count;
__attribute__((constructor)) static void FixtureStart(void) {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    count++;
}
__attribute__((visibility("default"))) int FixtureCount(void) { return count; }
__attribute__((visibility("default"))) int FixtureActive(void) { return DKRuntimeLoadGuardShouldInitialize(); }
__attribute__((visibility("default"))) int FixtureImageCount(void) { return (int)DKRuntimeLoadGuardLoadedImages().count; }
'''
LEGACY = r'''
#import <Foundation/Foundation.h>
@interface DKGlassTabBarProxy : NSObject @end
@implementation DKGlassTabBarProxy @end
@interface DKPromptContent : NSObject @end
@implementation DKPromptContent @end
@interface DKSettingsRow : NSObject @end
@implementation DKSettingsRow @end
static int count;
__attribute__((constructor)) static void LegacyStart(void) { count++; }
__attribute__((visibility("default"))) int FixtureCount(void) { return count; }
'''
RUNNER = r'''
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef int (*ReadInt)(void);
static int Read(void *image, const char *name) {
    ReadInt reader = (ReadInt)dlsym(image, name);
    if (!reader) { fprintf(stderr, "missing fixture API: %s\n", name); exit(2); }
    return reader();
}
int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc != 4) return 2;
        void *first = dlopen(argv[2], RTLD_NOW | RTLD_LOCAL);
        if (!first) { fprintf(stderr, "%s\n", dlerror()); return 2; }
        void *second = dlopen(argv[3], RTLD_NOW | RTLD_LOCAL);
        if (!second) { fprintf(stderr, "%s\n", dlerror()); return 2; }
        if (strcmp(argv[1], "late_legacy") == 0) {
            // Old unguarded constructors cannot be stopped after they are already loaded.
            if (Read(first, "FixtureCount") != 1 || Read(second, "FixtureCount") != 1) return 7;
            if (Read(first, "FixtureActive") != 1 || Read(first, "FixtureImageCount") < 2) return 8;
            puts("Late legacy image is detected; its unguarded initializer is not prevented");
            return 0;
        }
        if (Read(first, "FixtureCount") != 1 || Read(second, "FixtureCount") != 0) return 3;
        if (Read(second, "FixtureActive") != 0) return 4;
        if (strcmp(argv[1], "duplicates") == 0) {
            // Multiple constructor calls in the same image remain allowed and stable.
            if (Read(first, "FixtureActive") != 1 || Read(first, "FixtureActive") != 1) return 5;
        } else {
            if (Read(second, "FixtureImageCount") < 2) return 6;
        }
    }
    puts("Runtime load guard image test passed");
    return 0;
}
'''


def run(*args):
    subprocess.run(args, check=True)


with tempfile.TemporaryDirectory(prefix='douyin-assistant-load-guard-') as directory:
    temp = pathlib.Path(directory)
    (temp / 'guarded.m').write_text(GUARDED)
    (temp / 'legacy.m').write_text(LEGACY)
    (temp / 'runner.m').write_text(RUNNER)
    compiler = ['clang', '-fobjc-arc', '-fblocks', '-fmodules', '-framework', 'Foundation']
    include = ['-I' + str(ROOT / 'src/Shared')]
    guard = ROOT / 'src/Shared/DKRuntimeLoadGuard.m'
    for name in ['guarded-a.dylib', 'guarded-b.dylib', 'Douyin-Assistant.dylib']:
        run(*compiler, *include, '-dynamiclib', str(temp / 'guarded.m'), str(guard), '-o', str(temp / name))
    run(*compiler, '-dynamiclib', str(temp / 'legacy.m'), '-o', str(temp / 'DYKiller.dylib'))
    run(*compiler, str(temp / 'runner.m'), '-o', str(temp / 'runner'))
    # Separate processes prevent the process-wide owner from carrying between cases.
    run(str(temp / 'runner'), 'duplicates', str(temp / 'guarded-a.dylib'), str(temp / 'guarded-b.dylib'))
    run(str(temp / 'runner'), 'legacy', str(temp / 'DYKiller.dylib'), str(temp / 'Douyin-Assistant.dylib'))
    run(str(temp / 'runner'), 'late_legacy', str(temp / 'Douyin-Assistant.dylib'), str(temp / 'DYKiller.dylib'))

print('Runtime load guard tests passed: duplicate images, stable owner, legacy-anchor precedence, late legacy diagnostics')

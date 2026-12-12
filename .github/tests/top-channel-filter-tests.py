#!/usr/bin/env python3
"""Run the actual channel catalog and filter helpers against native model fixtures.

Requires macOS Foundation; --emit-only PATH supports cross-compiled syntax checks.
"""
import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "src/Features/TopChannel/DKTopChannelFilter.xm"


def function(source, name):
    start = source.rfind("\n", 0, source.index(name + "(")) + 1
    begin = source.index("{", source.index(name + "(", start))
    depth, end = 1, begin + 1
    while depth:
        depth += (source[end] == "{") - (source[end] == "}")
        end += 1
    return source[start:end]


PREAMBLE = r'''
#import <Foundation/Foundation.h>
#import "DKTopChannels.h"
#include <assert.h>
#include <unistd.h>
static NSString *DKKeyTopChannelCatalog;
static NSString *const DKKeyTopChannelHidePrefix = @"channel.fixture.hide.";
static NSSet *hiddenPreferences;
static BOOL DKPrefBool(NSString *key) { return [hiddenPreferences containsObject:key]; }
@interface AWEHPTabNodeModel : NSObject
@property(nonatomic, strong) id channelID;
@property(nonatomic, copy) NSString *title;
@property(nonatomic) BOOL isMainTab;
@property(nonatomic) BOOL deletable;
@end
@implementation AWEHPTabNodeModel
@end
static AWEHPTabNodeModel *Model(id channelID, NSString *title, BOOL main) {
    AWEHPTabNodeModel *model = [AWEHPTabNodeModel new];
    model.channelID = channelID; model.title = title; model.isMainTab = main;
    // Reproduce a server-fixed optional tab: it cannot be deleted in the
    // native editor but should still be hideable through this plugin.
    model.deletable = NO;
    return model;
}
'''

RUNNER = r'''
int main(void) {
    @autoreleasepool {
        DKKeyTopChannelCatalog = [NSString stringWithFormat:@"channel.fixture.catalog.%d", getpid()];
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        @try {
            id main = Model(@"main", @"推荐", YES);
            id local = Model(@"local", @"同城", NO);
            id hot = Model(@"hot", @"热点", NO);
            hiddenPreferences = [NSSet setWithObjects:DKTopChannelHideKey(@"main"), DKTopChannelHideKey(@"local"), nil];
            DKTopChannelRecord(@[main, local, hot], @[@"local", @"main", @"hot"]);
            NSArray *catalog = DKTopChannelCatalog();
            assert(catalog.count == 3);
            assert(![catalog[0][DKTopChannelFieldLocked] boolValue]);
            assert([catalog[1][DKTopChannelFieldLocked] boolValue]);
            assert(DKTopChannelHiddenCount() == 1);

            NSArray *models = nil, *ids = nil; id selected = nil;
            assert(DKTopChannelFilterModels(@[main, local, hot], @[@"local", @"hot", @"main"], @"local", &models, &ids, &selected));
            assert(([models isEqual:@[main, hot]]));
            assert(([ids isEqual:@[@"hot", @"main"]]));
            assert([selected isEqual:@"main"]);

            // Numeric IDs must use the same saved preference key, while the
            // filtered list and fallback selection retain native ID objects.
            id numericMain = Model(@"1", @"推荐", YES);
            id numericTab = Model(@7, @"频道", NO);
            hiddenPreferences = [NSSet setWithObject:DKTopChannelHideKey(@"7")];
            DKTopChannelRecord(@[numericMain, numericTab], @[@1, @"7"]);
            catalog = DKTopChannelCatalog();
            assert([catalog[1][DKTopChannelFieldID] isEqual:@"7"]);
            assert(DKTopChannelFilterModels(@[numericMain, numericTab], @[@1, @7], @7, &models, &ids, &selected));
            assert(([models isEqual:@[numericMain]]));
            assert(([ids isEqual:@[@1]]));
            assert([selected isKindOfClass:NSNumber.class] && [selected isEqual:@1]);

            // A partial response without the main tab keeps one tab instead
            // of undoing every configured removal when all are selected.
            hiddenPreferences = [NSSet setWithObjects:DKTopChannelHideKey(@"local"), DKTopChannelHideKey(@"hot"), nil];
            assert(DKTopChannelFilterModels(@[local, hot], @[@"local", @"hot"], @"hot", &models, &ids, &selected));
            assert(([models isEqual:@[local]]));
            assert(([ids isEqual:@[@"local"]]));
            assert([selected isEqual:@"local"]);

            // The ordinary path stays untouched, and malformed/empty ID lists
            // fall back to the native implementation without empty output.
            hiddenPreferences = [NSSet set];
            assert(!DKTopChannelFilterModels(@[main, local], @[@"main", @"local"], nil, &models, &ids, &selected));
            hiddenPreferences = [NSSet setWithObject:DKTopChannelHideKey(@"local")];
            assert(!DKTopChannelFilterModels(@[local], @[], nil, &models, &ids, &selected));
            assert(DKTopChannelFilterModels(@[main, local], @[@"main", NSNull.null, @"local"], nil, &models, &ids, &selected));
            assert(([ids isEqual:@[@"main", NSNull.null]]));
            assert(selected == nil);
        } @finally {
            [defaults removeObjectForKey:DKKeyTopChannelCatalog];
        }
        puts("Top channel filtering regressions passed");
    }
    return 0;
}
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--emit-only", type=Path)
    args = parser.parse_args()
    source = SOURCE.read_text(encoding="utf-8")
    names = ["DKTopChannelHideKey", "DKTopChannelCatalog", "DKTopChannelHiddenCount",
             "DKTopChannelSave", "DKTopChannelIdentifier", "DKModelChannelID", "DKModelIsMain",
             "DKModelLocked", "DKTopChannelRecord", "DKTopChannelFilterModels"]
    fixture = PREAMBLE + "\n".join(function(source, name) for name in names) + RUNNER
    if args.emit_only:
        args.emit_only.write_text(fixture, encoding="utf-8")
        return
    if sys.platform != "darwin":
        parser.error("Foundation execution requires macOS; use --emit-only PATH for a syntax check")
    with tempfile.TemporaryDirectory(prefix="top-channel-filter-") as directory:
        path = Path(directory)
        (path / "fixture.m").write_text(fixture, encoding="utf-8")
        subprocess.run(["clang", "-fobjc-arc", "-fblocks", "-Wall", "-Wextra", "-Werror",
                        "-framework", "Foundation", "-I" + str(ROOT / "src/Features/TopChannel"),
                        str(path / "fixture.m"), "-o", str(path / "fixture")], check=True)
        subprocess.run([str(path / "fixture")], check=True)


if __name__ == "__main__":
    main()

#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
// DKContentFilterExtended.xm — 扩展推荐过滤（朋友视频/图集/纯文字/热点/AI交互/关键词/用户/道具/时长）与 HDR 模式判断。

#import "DKContentFilterExtended.h"
#import "DKContentFilter.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKRuntimeConfig.h"
#import "DouyinHeaders.h"

static BOOL DKHDRStringLooksHDR(id value) {
    if (!value) return NO;
    NSString *lower = [[NSString stringWithFormat:@"%@", value] lowercaseString];
    return [lower containsString:@"hdr"] || [lower containsString:@"dolby"] || [lower containsString:@"hlg"] ||
           [lower containsString:@"pq"] || [lower containsString:@"10bit"] || [lower containsString:@"vivid"];
}

static BOOL DKBitrateLooksHDR(id bitrateModel) {
    if (!bitrateModel) return NO;
    if ([bitrateModel isKindOfClass:NSDictionary.class]) {
        NSDictionary *dict = (NSDictionary *)bitrateModel;
        id hdrType = dict[@"hdr_type"] ?: dict[@"hdrType"];
        id hdrBit = dict[@"hdr_bit"] ?: dict[@"hdrBit"];
        if (([hdrType respondsToSelector:@selector(integerValue)] && [hdrType integerValue] > 0) ||
            ([hdrBit respondsToSelector:@selector(integerValue)] && [hdrBit integerValue] >= 10)) {
            return YES;
        }
        return DKHDRStringLooksHDR(hdrType) || DKHDRStringLooksHDR(dict[@"gear_name"]) || DKHDRStringLooksHDR(dict[@"gearName"]);
    }
    @try {
        id hdrType = [bitrateModel valueForKey:@"hdrType"];
        id hdrBit = [bitrateModel valueForKey:@"hdrBit"];
        if (([hdrType respondsToSelector:@selector(integerValue)] && [hdrType integerValue] > 0) ||
            ([hdrBit respondsToSelector:@selector(integerValue)] && [hdrBit integerValue] >= 10) ||
            DKHDRStringLooksHDR(hdrType) || DKHDRStringLooksHDR(hdrBit)) {
            return YES;
        }
    } @catch (__unused NSException *e) {
    }
    return NO;
}

BOOL DKHDRModeShouldDisableEffects(void) {
    return DKPrefInteger(DKKeyHDRMode) == 1;
}

BOOL DKHDRModeShouldFilterPureHDR(void) {
    return DKPrefInteger(DKKeyHDRMode) == 2;
}

static NSArray<NSString *> *DKFilterSplitTokens(NSString *raw) {
    if (![raw isKindOfClass:NSString.class] || raw.length == 0) return @[];
    NSString *normalized = [raw stringByReplacingOccurrencesOfString:@"，" withString:@","];
    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    for (NSString *part in [normalized componentsSeparatedByString:@","]) {
        NSString *trimmed = [part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (trimmed.length > 0) [tokens addObject:trimmed];
    }
    return tokens;
}

BOOL DKFilterExtendedAnyActive(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if ([defaults boolForKey:DKKeyFilterFriendsVideo] ||
        [defaults boolForKey:DKKeyFilterPhotoWorks] ||
        [defaults boolForKey:DKKeyFilterPlainText] ||
        [defaults boolForKey:DKKeyFilterHotSpot] ||
        [defaults boolForKey:DKKeyFilterAIInteraction] ||
        DKHDRModeShouldDisableEffects() ||
        DKHDRModeShouldFilterPureHDR()) {
        return YES;
    }
    if (DKFilterSplitTokens([defaults stringForKey:DKKeyFilterKeywords]).count > 0 ||
        DKRuntimeConfigKeywords().count > 0 ||
        DKFilterSplitTokens([defaults stringForKey:DKKeyFilterUsers]).count > 0 ||
        DKFilterSplitTokens([defaults stringForKey:DKKeyFilterProp]).count > 0) {
        return YES;
    }
    if ([defaults integerForKey:DKKeyFilterMinDuration] > 0 ||
        [defaults integerForKey:DKKeyFilterMaxDuration] > 0) {
        return YES;
    }
    return NO;
}

static BOOL DKAwemeIsPureHDR(id model) {
    id video = DKFilterObject(model, @selector(video));
    if (!video) return NO;
    @try {
        id srcHDR = [video valueForKey:@"isSourceHDR"];
        id fltHDR = [video valueForKey:@"hasFilterHDR"];
        if (([srcHDR respondsToSelector:@selector(integerValue)] && [srcHDR integerValue] > 0) ||
            ([fltHDR respondsToSelector:@selector(boolValue)] && [fltHDR boolValue])) {
            return YES;
        }
        NSArray *bitrates = [video valueForKey:@"bitrateModels"];
        if ([bitrates isKindOfClass:NSArray.class] && bitrates.count > 0) {
            NSUInteger hdrCount = 0;
            for (id b in bitrates) {
                if (DKBitrateLooksHDR(b)) hdrCount++;
            }
            return hdrCount == bitrates.count;
        }
    } @catch (__unused NSException *e) {
    }
    return NO;
}

BOOL DKFilterExtendedShouldFilter(id model, BOOL isRecommended) {
    if (!DKFilterIsClass(model, @"AWEAwemeModel")) return NO;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;

    if (DKHDRModeShouldFilterPureHDR() && DKAwemeIsPureHDR(model)) {
        return YES;
    }
    if (DKHDRModeShouldDisableEffects()) {
        NSArray *bitrates = nil;
        id video = DKFilterObject(model, @selector(video));
        @try { bitrates = [video valueForKey:@"bitrateModels"]; } @catch (__unused NSException *e) {}
        if ([bitrates isKindOfClass:NSArray.class] && bitrates.count > 0 && DKAwemeIsPureHDR(model)) {
            return YES;
        }
    }

    if (!isRecommended) return NO;

    if ([defaults boolForKey:DKKeyFilterFriendsVideo] && DKFilterBool(model, @selector(isFamiliarItem))) {
        return YES;
    }
    long long awemeType = 0;
    @try {
        id t = [model valueForKey:@"awemeType"];
        if ([t respondsToSelector:@selector(longLongValue)]) awemeType = [t longLongValue];
    } @catch (__unused NSException *e) {}

    if ([defaults boolForKey:DKKeyFilterPhotoWorks] && awemeType == 68) {
        return YES;
    }
    if ([defaults boolForKey:DKKeyFilterPlainText] && DKFilterBool(model, @selector(isNewTextMode))) {
        return YES;
    }
    if ([defaults boolForKey:DKKeyFilterHotSpot] && DKFilterObject(model, @selector(hotSpotLynxCardModel)) != nil) {
        return YES;
    }
    if ([defaults boolForKey:DKKeyFilterAIInteraction] && awemeType == 162) {
        return YES;
    }

    NSArray<NSString *> *keywords = [DKFilterSplitTokens([defaults stringForKey:DKKeyFilterKeywords])
        arrayByAddingObjectsFromArray:DKRuntimeConfigKeywords()];
    if (keywords.count > 0) {
        NSString *desc = DKFilterObject(model, @selector(descriptionString));
        if ([desc isKindOfClass:NSString.class] && desc.length > 0) {
            for (NSString *kw in keywords) {
                if ([desc localizedCaseInsensitiveContainsString:kw]) return YES;
            }
        }
    }

    NSArray<NSString *> *users = DKFilterSplitTokens([defaults stringForKey:DKKeyFilterUsers]);
    if (users.count > 0) {
        id author = DKFilterObject(model, @selector(author));
        if (author) {
            NSString *shortID = nil;
            NSString *nickname = nil;
            @try { shortID = [author valueForKey:@"shortID"]; } @catch (__unused NSException *e) {}
            @try { nickname = [author valueForKey:@"nickname"]; } @catch (__unused NSException *e) {}
            for (NSString *entry in users) {
                NSArray *parts = [entry componentsSeparatedByString:@"-"];
                NSString *targetID = parts.count >= 2 ? parts.lastObject : entry;
                if ([shortID isKindOfClass:NSString.class] && shortID.length > 0 && [shortID isEqualToString:targetID]) {
                    return YES;
                }
                if ([nickname isKindOfClass:NSString.class] && nickname.length > 0 && [nickname isEqualToString:entry]) {
                    return YES;
                }
            }
        }
    }

    NSArray<NSString *> *props = DKFilterSplitTokens([defaults stringForKey:DKKeyFilterProp]);
    if (props.count > 0) {
        id propGuide = nil;
        @try { propGuide = [model valueForKey:@"propGuideV2"]; } @catch (__unused NSException *e) {}
        NSString *propName = nil;
        @try { propName = [propGuide valueForKey:@"propName"]; } @catch (__unused NSException *e) {}
        if ([propName isKindOfClass:NSString.class] && propName.length > 0) {
            for (NSString *p in props) {
                if ([propName localizedCaseInsensitiveContainsString:p]) return YES;
            }
        }
    }

    NSInteger minSec = [defaults integerForKey:DKKeyFilterMinDuration];
    NSInteger maxSec = [defaults integerForKey:DKKeyFilterMaxDuration];
    if ((minSec > 0 || maxSec > 0) && awemeType != 68) {
        double durationSec = 0.0;
        @try {
            id ms = [model valueForKeyPath:@"video.duration"];
            if ([ms respondsToSelector:@selector(doubleValue)]) durationSec = [ms doubleValue] / 1000.0;
        } @catch (__unused NSException *e) {}
        if (durationSec > 0.0) {
            if (minSec > 0 && durationSec < (double)minSec) return YES;
            if (maxSec > 0 && durationSec > (double)maxSec) return YES;
        }
    }

    return NO;
}

static AWESettingItemModel *DKExtFilterSwitch(NSString *key, NSString *title, NSString *detail) {
    return DKSettingsOnChange(DKMakeSwitch(key, title, detail), ^{ DKFilterPreferencesChanged(); });
}

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    [NSNotificationCenter.defaultCenter addObserverForName:DKRuntimeConfigChangedNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DKFilterPreferencesChanged(); }];
    DKSettingsRegister(DKKeyFilterFriendsVideo, ^AWESettingItemModel * {
        return DKExtFilterSwitch(DKKeyFilterFriendsVideo, @"过滤推荐中朋友作品", @"从首页推荐批次中隐藏朋友发布的日常/视频");
    });
    DKSettingsRegister(DKKeyFilterPhotoWorks, ^AWESettingItemModel * {
        return DKExtFilterSwitch(DKKeyFilterPhotoWorks, @"过滤推荐中图集作品", @"隐藏首页推荐流的多图相册作品");
    });
    DKSettingsRegister(DKKeyFilterPlainText, ^AWESettingItemModel * {
        return DKExtFilterSwitch(DKKeyFilterPlainText, @"过滤推荐中纯文本卡片", @"隐藏首页推荐中的新版文字背景作品");
    });
    DKSettingsRegister(DKKeyFilterHotSpot, ^AWESettingItemModel * {
        return DKExtFilterSwitch(DKKeyFilterHotSpot, @"过滤热点卡片作品", @"隐藏携带热点榜单卡片标识的推荐内容");
    });
    DKSettingsRegister(DKKeyFilterAIInteraction, ^AWESettingItemModel * {
        return DKExtFilterSwitch(DKKeyFilterAIInteraction, @"过滤 AI 交互内容", @"隐藏推荐流中 AI 生成互动型卡片");
    });
    DKSettingsRegister(DKKeyFilterKeywords, ^AWESettingItemModel * {
        AWESettingItemModel *item = DKMakeTextInput(DKKeyFilterKeywords, @"关键词过滤列表", @"关键词1,关键词2", 120);
        return DKSettingsWithInfo(DKSettingsOnChange(item, ^{ DKFilterPreferencesChanged(); }),
            @"多个关键词用逗号分隔，命中任意文案关键词的推荐作品将被跳过");
    });
    DKSettingsRegister(DKKeyFilterUsers, ^AWESettingItemModel * {
        AWESettingItemModel *item = DKMakeTextInput(DKKeyFilterUsers, @"用户过滤列表", @"抖音号或昵称-抖音号", 120);
        return DKSettingsWithInfo(DKSettingsOnChange(item, ^{ DKFilterPreferencesChanged(); }),
            @"多个用户用逗号分隔，支持填写抖音号或 昵称-抖音号");
    });
    DKSettingsRegister(DKKeyFilterProp, ^AWESettingItemModel * {
        AWESettingItemModel *item = DKMakeTextInput(DKKeyFilterProp, @"拍同款/道具过滤", @"道具名1,道具名2", 120);
        return DKSettingsWithInfo(DKSettingsOnChange(item, ^{ DKFilterPreferencesChanged(); }),
            @"多个拍同款道具名称用逗号分隔，命中的推荐视频将被过滤");
    });
    DKSettingsRegister(DKKeyFilterMinDuration, ^AWESettingItemModel * {
        return DKSettingsOnChange(
            DKMakeUnitSlider(DKKeyFilterMinDuration, @"最短视频时长", @"0 表示不限制；过滤低于该秒数的推荐视频", 0, 300, 0, @"秒",
                             ^(__unused NSInteger v) { DKFilterPreferencesChanged(); }),
            ^{ DKFilterPreferencesChanged(); });
    });
    DKSettingsRegister(DKKeyFilterMaxDuration, ^AWESettingItemModel * {
        return DKSettingsOnChange(
            DKMakeUnitSlider(DKKeyFilterMaxDuration, @"最长视频时长", @"0 表示不限制；过滤高于该秒数的推荐视频", 0, 1800, 0, @"秒",
                             ^(__unused NSInteger v) { DKFilterPreferencesChanged(); }),
            ^{ DKFilterPreferencesChanged(); });
    });
}

#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
// DKTopChannelFilter.xm — 首页顶栏频道过滤：重建频道时移除已勾选频道，保留主频道。

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKTopChannels.h"
#import "DKUtils.h"

#pragma mark - 目录

NSString *DKTopChannelHideKey(NSString *channelID) {
    return [DKKeyTopChannelHidePrefix stringByAppendingString:channelID ?: @""];
}

NSArray<NSDictionary *> *DKTopChannelCatalog(void) {
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:DKKeyTopChannelCatalog];
    if (![stored isKindOfClass:NSArray.class]) return @[];
    NSMutableArray *catalog = [NSMutableArray array];
    for (id entry in stored) {
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        id channelID = entry[DKTopChannelFieldID];
        if ([channelID isKindOfClass:NSString.class] && [channelID length]) [catalog addObject:entry];
    }
    return catalog;
}

NSInteger DKTopChannelHiddenCount(void) {
    NSInteger count = 0;
    for (NSDictionary *entry in DKTopChannelCatalog()) {
        if ([entry[DKTopChannelFieldLocked] boolValue]) continue;
        if (DKPrefBool(DKTopChannelHideKey(entry[DKTopChannelFieldID]))) count++;
    }
    return count;
}

static void DKTopChannelSave(NSArray *catalog, NSArray *old) {
    if ([catalog isEqualToArray:old]) return;
    [NSUserDefaults.standardUserDefaults setObject:catalog forKey:DKKeyTopChannelCatalog];
}

#pragma mark - 频道模型

static NSString *DKTopChannelIdentifier(id value) {
    if ([value isKindOfClass:NSString.class]) return [value length] ? value : nil;
    return [value isKindOfClass:NSNumber.class] ? [value stringValue] : nil;
}

static NSString *DKModelChannelID(id object) {
    if (![object respondsToSelector:@selector(channelID)]) return nil;
    return DKTopChannelIdentifier(((AWEHPTabNodeModel *)object).channelID);
}

static BOOL DKModelIsMain(id object) {
    return [object respondsToSelector:@selector(isMainTab)] && ((AWEHPTabNodeModel *)object).isMainTab;
}

static BOOL DKModelLocked(id object) {
    // deletable controls Douyin's own channel editor. It does not describe
    // whether this plugin can hide a tab: many ordinary tabs are non-deletable.
    return DKModelIsMain(object);
}

// 按本次顶栏顺序重写目录；目录中未出现在本次列表的频道追加在后并标记 present=NO。
static void DKTopChannelRecord(NSArray *models, NSArray *channelIDs) {
    NSMutableDictionary<NSString *, id> *modelByID = [NSMutableDictionary dictionary];
    for (id model in models) {
        NSString *channelID = DKModelChannelID(model);
        if (channelID && !modelByID[channelID]) modelByID[channelID] = model;
    }

    NSArray<NSDictionary *> *old = DKTopChannelCatalog();
    NSMutableDictionary<NSString *, NSDictionary *> *oldByID = [NSMutableDictionary dictionary];
    for (NSDictionary *entry in old) oldByID[entry[DKTopChannelFieldID]] = entry;

    NSMutableArray *catalog = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (id rawID in channelIDs) {
        NSString *channelID = DKTopChannelIdentifier(rawID);
        if (!channelID || [seen containsObject:channelID]) continue;
        id model = modelByID[channelID];
        if (!model) continue;
        [seen addObject:channelID];

        id modelTitle = [model respondsToSelector:@selector(title)] ? ((AWEHPTabNodeModel *)model).title : nil;
        NSString *name = [modelTitle isKindOfClass:NSString.class] && [modelTitle length] ? modelTitle : channelID;
        id oldTitle = oldByID[channelID][DKTopChannelFieldTitle];
        NSString *title = [oldTitle isKindOfClass:NSString.class] && [oldTitle length] ? oldTitle : name;
        [catalog addObject:@{
            DKTopChannelFieldID: channelID,
            DKTopChannelFieldName: name,
            DKTopChannelFieldTitle: title,
            DKTopChannelFieldLocked: @(DKModelLocked(model)),
            DKTopChannelFieldPresent: @YES,
        }];
    }
    if (catalog.count == 0) return;

    for (NSDictionary *entry in old) {
        NSString *channelID = entry[DKTopChannelFieldID];
        if ([seen containsObject:channelID]) continue;
        [seen addObject:channelID];
        NSMutableDictionary *stale = [entry mutableCopy];
        stale[DKTopChannelFieldPresent] = @NO;
        [catalog addObject:stale];
    }
    DKTopChannelSave(catalog, old);
}

// 原方法执行后顶栏频道才有实际文案（同城显示为城市名），补记到目录。
static void DKTopChannelRecordTitles(AWEFeedChannelManager *manager) {
    if (![manager respondsToSelector:@selector(currentChannels)]) return;
    NSArray *channels = [manager currentChannels];
    if (![channels isKindOfClass:NSArray.class]) return;

    NSMutableDictionary<NSString *, NSString *> *titleByID = [NSMutableDictionary dictionary];
    for (id channel in channels) {
        if (![channel respondsToSelector:@selector(channelTitle)]) continue;
        NSString *channelID = DKModelChannelID(channel);
        id title = ((AWEFeedChannelObject *)channel).channelTitle;
        if (channelID && [title isKindOfClass:NSString.class] && [title length]) titleByID[channelID] = title;
    }
    if (titleByID.count == 0) return;

    NSArray<NSDictionary *> *old = DKTopChannelCatalog();
    NSMutableArray *catalog = [NSMutableArray arrayWithCapacity:old.count];
    for (NSDictionary *entry in old) {
        NSString *title = titleByID[entry[DKTopChannelFieldID]];
        if (!title || [title isEqual:entry[DKTopChannelFieldTitle]]) {
            [catalog addObject:entry];
            continue;
        }
        NSMutableDictionary *updated = [entry mutableCopy];
        updated[DKTopChannelFieldTitle] = title;
        [catalog addObject:updated];
    }
    DKTopChannelSave(catalog, old);
}

// Keep the models, displayed IDs and selection consistent. A partial channel
// response may omit the main tab; hiding its last optional tab must not bring
// every hidden tab back, so preserve one native tab in that case.
static BOOL DKTopChannelFilterModels(NSArray *models, NSArray *channelIDs, id selectedChannelID,
                                    NSArray **outModels, NSArray **outIDs, id *outSelected) {
    NSMutableSet<NSString *> *hidden = [NSMutableSet set];
    NSMutableArray *keptModels = [NSMutableArray array];
    NSString *mainID = nil;
    for (id model in models) {
        NSString *channelID = DKModelChannelID(model);
        if (channelID && !DKModelLocked(model) && DKPrefBool(DKTopChannelHideKey(channelID))) {
            [hidden addObject:channelID];
            continue;
        }
        if (!mainID && channelID && DKModelIsMain(model)) mainID = channelID;
        [keptModels addObject:model];
    }

    if (!hidden.count) return NO;

    NSMutableArray *keptIDs = [NSMutableArray array];
    for (id rawID in channelIDs) {
        NSString *channelID = DKTopChannelIdentifier(rawID);
        if (!channelID || ![hidden containsObject:channelID]) [keptIDs addObject:rawID];
    }

    if (!keptIDs.count && channelIDs.count) {
        NSString *fallbackID = nil;
        for (id rawID in channelIDs) {
            NSString *channelID = DKTopChannelIdentifier(rawID);
            if (!channelID) continue;
            fallbackID = channelID;
            [keptIDs addObject:rawID];
            [hidden removeObject:channelID];
            break;
        }
        if (fallbackID) {
            [keptModels removeAllObjects];
            for (id model in models) {
                NSString *channelID = DKModelChannelID(model);
                if (!channelID || ![hidden containsObject:channelID]) [keptModels addObject:model];
            }
        }
    }
    if (!keptModels.count || !keptIDs.count) return NO;

    // 抖音选中失败时不会自行改选，被移除的选中频道换成主频道。
    id selected = selectedChannelID;
    NSString *selectedID = DKTopChannelIdentifier(selected);
    if (selectedID && [hidden containsObject:selectedID]) {
        selected = keptIDs.firstObject;
        for (id rawID in keptIDs) {
            if ([DKTopChannelIdentifier(rawID) isEqualToString:mainID]) { selected = rawID; break; }
        }
    }
    *outModels = keptModels;
    *outIDs = keptIDs;
    *outSelected = selected;
    return YES;
}

#pragma mark - 钩子

%hook AWEFeedChannelManager

- (void)reloadChannelWithChannelModels:(id)models currentChannelIDList:(id)channelIDs
                            reloadType:(id)reloadType selectedChannelID:(id)selectedChannelID {
    if (![models isKindOfClass:NSArray.class] || ![channelIDs isKindOfClass:NSArray.class]) {
        %orig;
        return;
    }
    DKTopChannelRecord(models, channelIDs);
    NSArray *keptModels = nil, *keptIDs = nil;
    id selected = selectedChannelID;
    if (DKTopChannelFilterModels(models, channelIDs, selectedChannelID, &keptModels, &keptIDs, &selected)) {
        %orig(keptModels, keptIDs, reloadType, selected);
    } else {
        %orig;
    }
    DKTopChannelRecordTitles(self);
}

%end

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    %init;
}

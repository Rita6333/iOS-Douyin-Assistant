#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKDY778Bridge.h"

#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DY778Core.h"
#import "DY778DisplayStats.h"
#import "DY778ListClear.h"
#import "DY778RadarStore.h"
#import "DY778RadarUI.h"
#import "DY778Spark.h"
#import "DY778AutoSpark.h"

static BOOL gDKDY778Syncing = NO;

static void DKDY778SyncPair(NSString *dkKey, NSString *dyKey, BOOL preferStandard) {
    if (gDKDY778Syncing) return;
    gDKDY778Syncing = YES;
    NSUserDefaults *std = NSUserDefaults.standardUserDefaults;
    id stdObj = [std objectForKey:dkKey];
    if (preferStandard) {
        if (stdObj) {
            BOOL on = [std boolForKey:dkKey];
            if (DY778Bool(dyKey) != on) {
                DY778Set(dyKey, @(on));
            }
        }
    } else {
        BOOL on = DY778Bool(dyKey);
        if (!stdObj || [std boolForKey:dkKey] != on) {
            [std setBool:on forKey:dkKey];
        }
    }
    gDKDY778Syncing = NO;
}

static void DKDY778InitialSync(void) {
    NSUserDefaults *std = NSUserDefaults.standardUserDefaults;
    if ([std objectForKey:DKKeyDY778Fans]) {
        DKDY778SyncPair(DKKeyDY778Fans, @"fans.enabled", YES);
    } else if (DY778Bool(@"fans.enabled")) {
        DKDY778SyncPair(DKKeyDY778Fans, @"fans.enabled", NO);
    }
    if ([std objectForKey:DKKeyDY778SuspectedAds]) {
        DKDY778SyncPair(DKKeyDY778SuspectedAds, @"experimental.skipAds", YES);
    } else if (DY778Bool(@"experimental.skipAds")) {
        DKDY778SyncPair(DKKeyDY778SuspectedAds, @"experimental.skipAds", NO);
    }
}

void DKDY778OpenPage(UIViewController *presenter, NSString *page) {
    UIViewController *host = presenter ?: DY778TopController();
    if ([page isEqualToString:@"radar"]) {
        DY778RadarOpenSettings();
        return;
    }
    UIViewController *controller = nil;
    if ([page isEqualToString:@"displayStats"]) {
        controller = DY778DisplayStatsController();
    } else if ([page isEqualToString:@"spark"]) {
        controller = DY778SparkSettingsController();
    } else if ([page isEqualToString:@"listClear"]) {
        controller = DY778ListClearSettingsController();
    } else {
        controller = DY778SettingsControllerForPage(page);
    }
    if (controller) {
        DY778PresentController(host, controller);
    }
}

static BOOL DKDY778IsPageActive(NSString *page) {
    if ([page isEqualToString:@"recall"]) return DY778Bool(@"recall.enabled");
    if ([page isEqualToString:@"edit"]) return DY778Bool(@"edit.enabled");
    if ([page isEqualToString:@"radar"]) return [DY778RadarStore.shared.options[@"enabled"] boolValue];
    if ([page isEqualToString:@"spark"]) return DY778Bool(@"spark.enabled") || DY778AutoSparkEnabled();
    if ([page isEqualToString:@"time"]) return DY778Bool(@"time.enabled");
    if ([page isEqualToString:@"lucky"]) return DY778Bool(@"lucky.enabled");
    if ([page isEqualToString:@"liveLike"]) return DY778Bool(@"liveLike.enabled");
    if ([page isEqualToString:@"liveInfo"]) {
        return DY778Bool(@"liveInfo.viewers") || DY778Bool(@"liveInfo.cardDuration") || DY778Bool(@"liveInfo.duration");
    }
    if ([page isEqualToString:@"playback"]) {
        return DY778Bool(@"playback.stopAtEnd") || DY778Bool(@"playback.longPressEnabled") || DY778Bool(@"playback.defaultEnabled");
    }
    if ([page isEqualToString:@"confirm"]) {
        return DY778Bool(@"confirm.like") || DY778Bool(@"confirm.favorite") || DY778Bool(@"confirm.follow") ||
               DY778Bool(@"confirm.commentLike") || DY778Bool(@"confirm.commentDislike");
    }
    if ([page isEqualToString:@"displayStats"]) return DY778Bool(@"displayStats.enabled");
    if ([page isEqualToString:@"listClear"]) return DY778Bool(@"listClear.enabled");
    if ([page isEqualToString:@"cache"]) {
        return DY778Bool(@"cache.enabled") || DY778Bool(@"cache.onLaunch") || DY778Bool(@"cache.onReturn");
    }
    return NO;
}

static void DKDY778RegisterPageRow(NSString *key, NSString *page, NSString *title, NSString *subtitle) {
    DKSettingsRegister(key, ^AWESettingItemModel * {
        NSString *detail = [page isEqualToString:@"home"]
            ? subtitle
            : [NSString stringWithFormat:@"%@ · %@", DKDY778IsPageActive(page) ? @"已开启" : @"未开启", subtitle];
        return DKSettingsWithoutBackup(DKMakeAction(key, title, detail, ^(AWESettingItemModel *item, UIViewController *presenter) {
            (void)item;
            DKDY778OpenPage(presenter, page);
        }));
    });
}

__attribute__((constructor)) static void DKDY778BridgeInit(void) {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        DKDY778InitialSync();
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification
                                                        object:nil
                                                         queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *note) {
            NSString *changed = note.userInfo[@"key"];
            if (!changed.length || [changed isEqualToString:@"fans.enabled"]) {
                DKDY778SyncPair(DKKeyDY778Fans, @"fans.enabled", NO);
            }
            if (!changed.length || [changed isEqualToString:@"experimental.skipAds"]) {
                DKDY778SyncPair(DKKeyDY778SuspectedAds, @"experimental.skipAds", NO);
            }
            DKSettingsReloadCurrentPage();
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification
                                                        object:NSUserDefaults.standardUserDefaults
                                                         queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(__unused NSNotification *note) {
            DKDY778SyncPair(DKKeyDY778Fans, @"fans.enabled", YES);
            DKDY778SyncPair(DKKeyDY778SuspectedAds, @"experimental.skipAds", YES);
        }];
    });

    DKDY778RegisterPageRow(DKKeyDY778Home,        @"home",         @"全部功能设置", @"查看完整设置与外观主题");
    DKDY778RegisterPageRow(DKKeyDY778Recall,      @"recall",       @"消息防撤回与留存", @"保留撤回文字/图片/视频、提醒及归档");
    DKDY778RegisterPageRow(DKKeyDY778EditHistory, @"edit",         @"消息编辑历史",     @"记录原文与编辑版本、气泡底色及提醒");
    DKDY778RegisterPageRow(DKKeyDY778Radar,       @"radar",        @"特别关注雷达",     @"监测好友可见数据变化与动态档案");
    DKDY778RegisterPageRow(DKKeyDY778Spark,       @"spark",        @"聊天火花助手",     @"自动续火、好友选择、消息与发送时间");
    DKDY778RegisterPageRow(DKKeyDY778TimeLabel,   @"time",         @"聊天时间标签",     @"自定义每条消息时间戳格式、位置与颜色");
    DKDY778RegisterPageRow(DKKeyDY778LuckyBag,    @"lucky",        @"直播福袋助手",     @"自动/确认参与免费福袋与资格检测");
    DKDY778RegisterPageRow(DKKeyDY778LiveLike,    @"liveLike",     @"直播自动点赞",     @"双击启动按节奏与目标次数自动点赞");
    DKDY778RegisterPageRow(DKKeyDY778LiveInfo,    @"liveInfo",     @"直播人数与时长",   @"推荐页卡片人数及直播间可拖时间胶囊");
    DKDY778RegisterPageRow(DKKeyDY778Playback,    @"playback",     @"默认倍速与长按加速", @"默认倍速、长按倍速及播完自动暂停");
    DKDY778RegisterPageRow(DKKeyDY778Confirm,     @"confirm",      @"互动操作防误触",   @"点赞、收藏、关注、评论赞踩二次确认");
    DKDY778RegisterPageRow(DKKeyDY778DisplayStats,@"displayStats", @"主页与作品数字",   @"本机自定义个人主页及作品互动数字");
    DKDY778RegisterPageRow(DKKeyDY778ListClear,   @"listClear",    @"主页列表批量清理", @"长按个人主页标签确认后清空喜欢/收藏");
    DKDY778RegisterPageRow(DKKeyDY778Cache,       @"cache",        @"缓存管理与清理",   @"统计占用、一键清理及按规则自动整理");

    DKSettingsRegister(DKKeyDY778Fans, ^AWESettingItemModel * {
        DKDY778SyncPair(DKKeyDY778Fans, @"fans.enabled", YES);
        AWESettingItemModel *item = DKMakeSwitch(DKKeyDY778Fans, @"星牌与消费等级查询",
                                                 @"在用户主页显示查询按钮，查看对方消费等级与粉丝灯牌");
        return DKSettingsOnChange(item, ^{
            DKDY778SyncPair(DKKeyDY778Fans, @"fans.enabled", YES);
        });
    });

    DKSettingsRegister(DKKeyDY778SuspectedAds, ^AWESettingItemModel * {
        DKDY778SyncPair(DKKeyDY778SuspectedAds, @"experimental.skipAds", YES);
        AWESettingItemModel *item = DKMakeSwitch(DKKeyDY778SuspectedAds, @"智能跳过疑似推广",
                                                 @"综合广告标记与促销特征谨慎跳过（自动保护已关注/点赞/收藏）");
        return DKSettingsOnChange(item, ^{
            DKDY778SyncPair(DKKeyDY778SuspectedAds, @"experimental.skipAds", YES);
        });
    });
}

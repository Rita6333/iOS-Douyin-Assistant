#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKRuntimeLog.h"
#import "DKSettings.h"
#import "DKKeys.h"
#import "DKPrompt.h"

static void DKLogShowResult(UIViewController *presenter, NSString *title, BOOL success) {
    DKPromptContent *content = [DKPromptContent new];
    content.title = title;
    content.tone = success ? DKPromptToneSuccess : DKPromptToneFailure;
    DKPromptPostResult(content, DKPromptSceneForResponder(presenter), @"runtime_log");
}

static void DKLogShare(UIViewController *presenter) {
    __weak UIViewController *weakPresenter = presenter;
    DKRuntimeLogRead(^(NSString *text) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSURL *directory = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
                URLByAppendingPathComponent:[@"DYKillerLog-" stringByAppendingString:NSUUID.UUID.UUIDString] isDirectory:YES];
            NSURL *file = [directory URLByAppendingPathComponent:@"Douyin-Assistant-runtime.log"];
            NSError *error = nil;
            BOOL saved = [NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:&error]
                && [text writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:&error];
            dispatch_async(dispatch_get_main_queue(), ^{
                UIViewController *owner = weakPresenter;
                if (!saved || !owner.viewIfLoaded.window || owner.presentedViewController) {
                    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ [NSFileManager.defaultManager removeItemAtURL:directory error:NULL]; });
                    if (!saved && owner) DKLogShowResult(owner, @"日志导出失败", NO);
                    if (error) DKRuntimeLogEvent(@"runtime_log", @"export_failed", @{@"domain": error.domain, @"code": @(error.code)});
                    return;
                }
                UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
                activity.popoverPresentationController.sourceView = owner.view;
                activity.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(owner.view.bounds), CGRectGetMidY(owner.view.bounds), 1, 1);
                activity.completionWithItemsHandler = ^(__unused UIActivityType type, __unused BOOL completed, __unused NSArray *items, __unused NSError *activityError) {
                    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ [NSFileManager.defaultManager removeItemAtURL:directory error:NULL]; });
                };
                [owner presentViewController:activity animated:YES completion:nil];
            });
        });
    });
}

static void DKLogConfirmClear(UIViewController *presenter, dispatch_block_t completion) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空诊断日志？" message:@"只删除插件的本地日志，保留设置。记录开启时后续操作会继续生成日志。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        DKRuntimeLogClear(^(NSError *error) {
            DKLogShowResult(presenter, error ? @"清空日志失败" : @"日志已清空", !error);
            if (completion) completion();
        });
    }]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

@interface DKRuntimeLogViewController : UIViewController
@property (nonatomic, strong) UITextView *textView;
- (void)refreshLog;
@end

@implementation DKRuntimeLogViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"诊断日志";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.textView = [[UITextView alloc] initWithFrame:self.view.bounds];
    self.textView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.textView.editable = NO;
    self.textView.alwaysBounceVertical = YES;
    self.textView.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    self.textView.textContainerInset = UIEdgeInsetsMake(16, 12, 16, 12);
    [self.view addSubview:self.textView];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(closeLog)];
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction target:self action:@selector(shareLog)],
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(refreshLog)],
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemTrash target:self action:@selector(clearLog)]
    ];
    [self refreshLog];
}
- (void)refreshLog {
    __weak typeof(self) weakSelf = self;
    DKRuntimeLogRead(^(NSString *text) { weakSelf.textView.text = text; });
}
- (void)closeLog { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)shareLog { DKLogShare(self); }
- (void)clearLog {
    __weak typeof(self) weakSelf = self;
    DKLogConfirmClear(self, ^{ [weakSelf refreshLog]; });
}
@end

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    DKRuntimeLogInstall();
    for (NSNotificationName notification in @[UIApplicationDidBecomeActiveNotification, UIApplicationDidEnterBackgroundNotification, UIApplicationDidReceiveMemoryWarningNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:notification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *event = [note.name isEqualToString:UIApplicationDidReceiveMemoryWarningNotification] ? @"memory_warning"
                : [note.name isEqualToString:UIApplicationDidEnterBackgroundNotification] ? @"background" : @"foreground";
            DKRuntimeLogEvent(@"runtime", event, @{});
        }];
    }
    DKSettingsRegister(DKKeyRuntimeLogEnabled, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyRuntimeLogEnabled, @"记录诊断日志", @"默认开启，后台写入并自动轮转。关闭后停止新增日志，已有记录仍可查看和导出。");
        return DKSettingsWithoutBackup(DKSettingsOnChange(item, ^{
            DKRuntimeLogSetEnabled([NSUserDefaults.standardUserDefaults boolForKey:DKKeyRuntimeLogEnabled]);
        }));
    });
    DKSettingsRegister(DKKeyRuntimeLogView, ^AWESettingItemModel *{
        return DKSettingsWithoutBackup(DKMakeAction(DKKeyRuntimeLogView, @"查看日志", @"版本、关键操作和界面状态", ^(__unused AWESettingItemModel *item, UIViewController *presenter) {
            DKRuntimeLogViewController *viewer = [DKRuntimeLogViewController new];
            UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:viewer];
            navigation.modalPresentationStyle = UIModalPresentationPageSheet;
            [presenter presentViewController:navigation animated:YES completion:nil];
        }));
    });
    DKSettingsRegister(DKKeyRuntimeLogExport, ^AWESettingItemModel *{
        return DKSettingsWithoutBackup(DKMakeAction(DKKeyRuntimeLogExport, @"导出日志", @"通过系统分享保存 .log 文件", ^(__unused AWESettingItemModel *item, UIViewController *presenter) { DKLogShare(presenter); }));
    });
    DKSettingsRegister(DKKeyRuntimeLogClear, ^AWESettingItemModel *{
        return DKSettingsMarkDestructive(DKSettingsWithoutBackup(DKMakeAction(DKKeyRuntimeLogClear, @"清空日志", @"删除本地记录", ^(__unused AWESettingItemModel *item, UIViewController *presenter) { DKLogConfirmClear(presenter, nil); })));
    });
}

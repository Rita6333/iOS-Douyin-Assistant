#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKRuntimeLog.h"
#import "DKRuntimeLogSettings.h"
#import "DKHookCoverage.h"
#import "DKDySkinRuntime.h"
#import "DKDYinsRuntime.h"
#import "DKDYtcSRuntime.h"
#import <CommonCrypto/CommonDigest.h>

static NSString *DKLogImageFileHash(NSString *path) {
    NSInputStream *stream = [NSInputStream inputStreamWithFileAtPath:path];
    if (!stream) return @"unavailable";
    CC_SHA256_CTX hash;
    CC_SHA256_Init(&hash);
    uint8_t buffer[16 * 1024];
    NSInteger length;
    [stream open];
    while ((length = [stream read:buffer maxLength:sizeof(buffer)]) > 0) {
        CC_SHA256_Update(&hash, buffer, (CC_LONG)length);
    }
    [stream close];
    if (length < 0) return @"unavailable";
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &hash);
    NSMutableString *text = [NSMutableString stringWithCapacity:sizeof(digest) * 2];
    for (NSUInteger index = 0; index < sizeof(digest); index++) [text appendFormat:@"%02x", (unsigned int)digest[index]];
    return text;
}

static void DKReadLogWithHookStatus(void (^completion)(NSString *)) {
    DKRuntimeLogRead(^(NSString *logText) {
        NSString *dySkinStatus = DKDySkinStatus();
        NSString *dyInsStatus = DKDYinsStatus();
        NSString *dyTcSStatus = DKDYtcSStatus();
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSDictionary *license = DKLicenseDiagnostics();
            NSMutableString *text = [NSMutableString stringWithFormat:
                @"当前授权与 Hook 状态\nlaunch_valid=%@ authorized=%@ features_enabled=%@ receipt=%@ keychain_read_status=%@ verification=%@\nDySkin %@\nDYins %@\nDYtcS %@\n\n%@\n\n当前相关映像\n",
                license[@"launch_valid"], license[@"authorized"], license[@"features_enabled"], license[@"receipt"],
                license[@"keychain_read_status"], license[@"verification"], dySkinStatus, dyInsStatus, dyTcSStatus, DKHookCoverageReport()];
            for (NSDictionary *image in DKRuntimeLoadGuardLoadedImages()) {
                NSMutableString *path = [NSMutableString string];
                for (NSUInteger index = 0; index < [image[@"path_parts"] unsignedIntegerValue]; index++) {
                    [path appendString:image[[NSString stringWithFormat:@"path_%lu", (unsigned long)index]] ?: @""];
                }
                NSString *sha = image[@"file_size"] && ![image[@"path_truncated"] boolValue] ? DKLogImageFileHash(path) : @"unavailable";
                [text appendFormat:@"%@ %@ uuid=%@ on_disk_size=%@ on_disk_sha256=%@\n", image[@"kind"], image[@"name"],
                    image[@"uuid"], image[@"file_size"] ?: @"unavailable", sha];
            }
            [text appendFormat:@"\n%@", logText];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(text); });
        });
    });
}

static void DKLogShowError(UIViewController *presenter, NSString *title) {
    if (!presenter.viewIfLoaded.window || presenter.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

static void DKLogShare(UIViewController *presenter) {
    __weak UIViewController *weakPresenter = presenter;
    DKReadLogWithHookStatus(^(NSString *text) {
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
                    if (!saved) DKLogShowError(owner, @"日志导出失败");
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
            if (error) DKLogShowError(presenter, @"清空日志失败");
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
    DKReadLogWithHookStatus(^(NSString *text) { weakSelf.textView.text = text; });
}
- (void)closeLog { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)shareLog { DKLogShare(self); }
- (void)clearLog {
    __weak typeof(self) weakSelf = self;
    DKLogConfirmClear(self, ^{ [weakSelf refreshLog]; });
}
@end

void DKRuntimeLogOpen(UIViewController *presenter) {
    if (!presenter.viewIfLoaded.window || presenter.presentedViewController || !DKLicenseFeaturesEnabledAtLaunch()) return;
    DKRuntimeLogViewController *viewer = [DKRuntimeLogViewController new];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:viewer];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    [presenter presentViewController:navigation animated:YES completion:nil];
}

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
}

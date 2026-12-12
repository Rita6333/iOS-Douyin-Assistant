#import "DKProfileStudio.h"
#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKSettings.h"
#import "DKKeys.h"
#import "DY778Core.h"
#import <PhotosUI/PHPicker.h>
#import <ImageIO/ImageIO.h>

static NSString *DKProfileStudioBackgroundDirectory(void) {
    NSString *base = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    return base.length ? [base stringByAppendingPathComponent:@"DYKiller/ProfileStudio"] : nil;
}
static void DKProfileStudioRemoveBackground(NSString *path) {
    if (![path isKindOfClass:NSString.class] || !path.length ||
        ![path.stringByDeletingLastPathComponent isEqual:DKProfileStudioBackgroundDirectory()] ||
        ![path.pathExtension isEqual:@"jpg"] || ![[NSUUID alloc] initWithUUIDString:path.lastPathComponent.stringByDeletingPathExtension]) return;
    if (![DKProfileStudioConfig()[@"background"] isEqual:path]) [NSFileManager.defaultManager removeItemAtPath:path error:nil];
}
static NSData *DKProfileStudioBackgroundJPEG(NSURL *url) {
    CGImageSourceRef source = url ? CGImageSourceCreateWithURL((__bridge CFURLRef)url,
        (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageSourceShouldCache:@NO}) : NULL;
    if (!source) return nil;
    CGImageRef thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@1800});
    CFRelease(source); if (!thumb) return nil;
    NSData *data = UIImageJPEGRepresentation([UIImage imageWithCGImage:thumb], .88); CGImageRelease(thumb); return data;
}
static UITableViewCell *DKProfileStudioCell(NSString *title, NSString *detail, BOOL action) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor; cell.textLabel.text = title;
    cell.textLabel.textColor = action ? UIColor.systemBlueColor : UIColor.labelColor; cell.textLabel.numberOfLines = 0;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody]; cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.text = detail; cell.detailTextLabel.textColor = UIColor.secondaryLabelColor; cell.detailTextLabel.numberOfLines = 0;
    cell.selectionStyle = action ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone; return cell;
}

@interface DKProfileStudioSettingsPage : UITableViewController <PHPickerViewControllerDelegate>
@property(nonatomic, copy) NSString *account;
@property(nonatomic) BOOL loading;
@property(nonatomic) NSUInteger photoGeneration;
@property(nonatomic) UIUserInterfaceStyle appliedStyle;
- (void)reload;
- (void)close;
@end
@implementation DKProfileStudioSettingsPage
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"个人主页装扮";
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 70;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:DKProfileStudioChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:UIApplicationDidBecomeActiveNotification object:nil];
    [self applyTheme];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reload]; }
- (void)viewWillLayoutSubviews { [super viewWillLayoutSubviews]; [self applyTheme]; }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)applyTheme {
    UIUserInterfaceStyle style = self.viewIfLoaded.window.windowScene.traitCollection.userInterfaceStyle;
    if (!style) style = UIScreen.mainScreen.traitCollection.userInterfaceStyle; if (!style) style = UIUserInterfaceStyleLight;
    if (style == self.appliedStyle) return; self.appliedStyle = style; self.overrideUserInterfaceStyle = style;
    self.view.backgroundColor = self.tableView.backgroundColor = UIColor.systemGroupedBackgroundColor;
    UINavigationBarAppearance *appearance = [UINavigationBarAppearance new]; [appearance configureWithOpaqueBackground];
    appearance.backgroundColor = UIColor.systemGroupedBackgroundColor; appearance.titleTextAttributes = @{NSForegroundColorAttributeName:UIColor.labelColor};
    appearance.largeTitleTextAttributes = appearance.titleTextAttributes;
    UIBarButtonItemAppearance *button = [[UIBarButtonItemAppearance alloc] initWithStyle:UIBarButtonItemStylePlain];
    button.normal.titleTextAttributes = @{NSForegroundColorAttributeName:UIColor.systemBlueColor};
    appearance.buttonAppearance = appearance.doneButtonAppearance = appearance.backButtonAppearance = button;
    self.navigationItem.standardAppearance = self.navigationItem.scrollEdgeAppearance = self.navigationItem.compactAppearance = appearance;
    if (@available(iOS 15.0, *)) self.navigationItem.compactScrollEdgeAppearance = appearance;
    self.navigationItem.rightBarButtonItem.tintColor = UIColor.systemBlueColor;
}
- (void)reload { if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self reload]; }); return; } [self applyTheme]; [self.tableView reloadData]; }
- (BOOL)valid {
    if (self.account.length && [self.account isEqual:DY778CurrentAccountID()]) return YES;
    DY778Toast(@"账号已切换，请重新打开个人主页装扮"); return NO;
}
- (BOOL)write:(id)value key:(NSString *)key {
    if (![self valid]) return NO; NSMutableDictionary *config = [DKProfileStudioConfig() mutableCopy]; id previous = config[key]; config[key] = value;
    if (!DKProfileStudioSaveConfig(config)) { DY778Toast(@"保存失败，请重新打开设置"); return NO; }
    if ([key isEqual:@"background"] && ![previous isEqual:value]) DKProfileStudioRemoveBackground(previous);
    [self reload]; return YES;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 4; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 1 : section == 1 ? 3 : section == 2 ? 4 : 1; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return @[@"装扮开关", @"背景", @"原生资料与卡片", @"适配状态"][section]; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"首次关闭，配置按抖音账号分别保存。只调整自己的个人主页，关闭后恢复原生外观。";
    if (section == 1) return self.loading ? @"正在处理照片…" : @"默认使用浅灰柔光背景。浅灰玻璃搭配深色文字、独立胶囊标签和圆角作品；海蓝玻璃搭配白色文字。可选择本地背景照片，图片只保存在本机。";
    if (section == 2) return @"保留原生头像、昵称、数据、作品和点击操作。浅灰风格的选中标签显示白色胶囊；资料居中的实际结果显示在下方适配状态。";
    return @"请先打开自己的主页建立适配。数据栏或作品标签尚未识别时保持原生，避免覆盖原有入口。";
}
- (UITableViewCell *)switchCell:(NSString *)title detail:(NSString *)detail key:(NSString *)key {
    UITableViewCell *cell = DKProfileStudioCell(title, detail, NO); UISwitch *toggle = [UISwitch new]; toggle.onTintColor = UIColor.systemBlueColor;
    toggle.on = [DKProfileStudioConfig()[key] boolValue]; toggle.accessibilityIdentifier = key;
    toggle.enabled = self.account.length && [self.account isEqual:DY778CurrentAccountID()] && DKLicenseIsAuthorized();
    [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged]; cell.accessoryView = toggle; return cell;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 0) return [self switchCell:@"启用个人主页装扮" detail:@"柔光背景、居中资料与玻璃胶囊" key:@"enabled"];
    if (path.section == 1) {
        if (!path.row) { UITableViewCell *cell = DKProfileStudioCell(@"选择背景照片", [DKProfileStudioConfig()[@"background"] length] ? @"已选择本地背景 · 点击更换" : @"使用内置背景 · 可换为本地图片", YES); cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator; return cell; }
        if (path.row == 1) return DKProfileStudioCell(@"恢复内置背景", @"移除自定义背景，保留其他装扮设置", YES);
        return DKProfileStudioCell(@"主页风格", [DKProfileStudioConfig()[@"appearance"] isEqual:@"ocean"] ? @"海蓝玻璃 · 白色文字" : @"浅灰玻璃 · 参考图风格", YES);
    }
    if (path.section == 2) {
        if (!path.row) return [self switchCell:@"玻璃数据栏" detail:@"获赞、互关、关注与粉丝保持原生数据" key:@"glassStats"];
        if (path.row == 1) return [self switchCell:@"玻璃作品标签" detail:@"作品、喜欢、收藏等原生分页" key:@"glassTabs"];
        if (path.row == 3) return DKProfileStudioCell(@"液态玻璃模式", [DKProfileStudioConfig()[@"glassStyle"] isEqual:@"regular"] ? @"柔和 · 增加模糊" : @"清透 · 透出背景", YES);
        return [self switchCell:@"资料居中" detail:@"头像和昵称上下居中，资料加载完成后展示统计栏" key:@"centerInfo"];
    }
    return DKProfileStudioCell(@"自己的主页", DKProfileStudioStatus(), NO);
}
- (void)toggle:(UISwitch *)toggle { [self write:@(toggle.on) key:toggle.accessibilityIdentifier]; [self reload]; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES]; if (![self valid]) return;
    if (path.section == 1 && path.row == 2 && !self.presentedViewController) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"主页风格" message:@"背景照片会保留，可按照片的明暗选择文字与玻璃配色。" preferredStyle:UIAlertControllerStyleActionSheet];
        __weak typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"浅灰玻璃 · 参考图风格" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { [weakSelf write:@"pearl" key:@"appearance"]; }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"海蓝玻璃 · 白色文字" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { [weakSelf write:@"ocean" key:@"appearance"]; }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        alert.popoverPresentationController.sourceView = [tableView cellForRowAtIndexPath:path] ?: tableView;
        alert.popoverPresentationController.sourceRect = alert.popoverPresentationController.sourceView.bounds;
        [self presentViewController:alert animated:YES completion:nil]; return;
    }
    if (path.section == 2 && path.row == 3 && !self.presentedViewController) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"液态玻璃模式" message:@"参照评论区材质：清透突出背景，柔和增加模糊。" preferredStyle:UIAlertControllerStyleActionSheet];
        __weak typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"清透" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { [weakSelf write:@"clear" key:@"glassStyle"]; }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"柔和" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { [weakSelf write:@"regular" key:@"glassStyle"]; }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        alert.popoverPresentationController.sourceView = [tableView cellForRowAtIndexPath:path] ?: tableView;
        alert.popoverPresentationController.sourceRect = alert.popoverPresentationController.sourceView.bounds;
        [self presentViewController:alert animated:YES completion:nil]; return;
    }
    if (path.section != 1 || path.row > 1) return;
    if (path.row == 1) { ++self.photoGeneration; self.loading = NO; [self write:@"" key:@"background"]; return; }
    if (self.loading || self.presentedViewController) return;
    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init]; configuration.filter = PHPickerFilter.imagesFilter; configuration.selectionLimit = 1;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration]; picker.delegate = self; ++self.photoGeneration;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil]; if (!results.count || ![self valid]) return;
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (![provider hasItemConformingToTypeIdentifier:@"public.image"]) { DY778Toast(@"请选择可读取的照片"); return; }
    self.loading = YES; [self reload]; NSUInteger generation = self.photoGeneration; NSString *account = self.account; __weak typeof(self) weakSelf = self;
    [provider loadFileRepresentationForTypeIdentifier:@"public.image" completionHandler:^(NSURL *url, NSError *error) {
        NSData *data = !error ? DKProfileStudioBackgroundJPEG(url) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf; if (!self || generation != self.photoGeneration) return;
            self.loading = NO; if (![account isEqual:DY778CurrentAccountID()] || ![self valid]) { [self reload]; return; }
            if (!data.length || data.length > 12 * 1024 * 1024) { DY778Toast(@"照片读取失败，请选择其他图片"); [self reload]; return; }
            NSString *directory = DKProfileStudioBackgroundDirectory(); NSError *writeError = nil;
            if (!directory.length || ![NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:&writeError]) {
                DY778Toast(@"背景保存失败，请检查存储空间"); [self reload]; return;
            }
            NSString *path = [directory stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"jpg"]];
            if (![data writeToFile:path options:NSDataWritingAtomic error:&writeError]) { DY778Toast(@"背景保存失败"); [self reload]; return; }
            if (![self write:path key:@"background"]) [NSFileManager.defaultManager removeItemAtPath:path error:nil];
        });
    }];
}
@end

UIViewController *DKProfileStudioSettingsController(void) {
    DKProfileStudioSettingsPage *page = [DKProfileStudioSettingsPage new]; page.account = DY778CurrentAccountID(); return page;
}
__attribute__((constructor)) static void DKProfileStudioRegisterSettings(void) {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    DKSettingsRegister(DKKeyProfileStudioSettings, ^AWESettingItemModel *{
        return DKSettingsWithoutBackup(DKMakeAction(DKKeyProfileStudioSettings, @"个人主页装扮", @"浅灰玻璃、居中资料与圆角作品",
            ^(__unused AWESettingItemModel *item, UIViewController *presenter) {
                if (!presenter) return; UIViewController *page = DKProfileStudioSettingsController();
                if (presenter.navigationController) [presenter.navigationController pushViewController:page animated:YES];
                else { UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:page];
                    page.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleDone target:page action:@selector(close)];
                    [presenter presentViewController:nav animated:YES completion:nil]; }
            }));
    });
}

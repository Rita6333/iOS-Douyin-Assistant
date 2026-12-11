#import "DKRuntimeConfigSettings.h"
#import "DKRuntimeConfig.h"
#import "DKSettings.h"
#import "DKKeys.h"
#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"

static UITableViewCell *DKConfigCell(NSString *title, NSString *detail, BOOL action) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    cell.textLabel.text = title;
    cell.textLabel.textColor = action ? UIColor.systemBlueColor : UIColor.labelColor;
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.text = detail;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.detailTextLabel.numberOfLines = 0;
    cell.selectionStyle = action ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    return cell;
}

static NSString *DKConfigTime(id value, NSString *fallback) {
    if (![value isKindOfClass:NSNumber.class] || [value doubleValue] <= 0) return fallback;
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateStyle = NSDateFormatterMediumStyle; formatter.timeStyle = NSDateFormatterShortStyle;
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:[value doubleValue]]];
}

@interface DKRuntimeConfigPage : UITableViewController
@property(nonatomic) UIUserInterfaceStyle appliedStyle;
@property(nonatomic, copy) NSString *feedback;
@property(nonatomic) NSUInteger checkGeneration;
- (void)reload;
@end

@implementation DKRuntimeConfigPage
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 66;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:DKRuntimeConfigChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:DKLicenseChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:UIApplicationDidBecomeActiveNotification object:nil];
    [self applyTheme];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reload]; }
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; [self applyTheme]; }
- (void)viewWillLayoutSubviews { [super viewWillLayoutSubviews]; [self applyTheme]; }
- (void)dismissSettings { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)applyTheme {
    UIUserInterfaceStyle style = self.viewIfLoaded.window.windowScene.traitCollection.userInterfaceStyle;
    if (style == UIUserInterfaceStyleUnspecified) style = UIScreen.mainScreen.traitCollection.userInterfaceStyle;
    if (style == UIUserInterfaceStyleUnspecified) style = UIUserInterfaceStyleLight;
    if (style == self.appliedStyle) return;
    self.appliedStyle = style; self.overrideUserInterfaceStyle = style;
    self.view.backgroundColor = self.tableView.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.tableView.separatorColor = UIColor.separatorColor;
    UINavigationBarAppearance *appearance = [UINavigationBarAppearance new];
    [appearance configureWithOpaqueBackground]; appearance.backgroundColor = UIColor.systemGroupedBackgroundColor;
    appearance.titleTextAttributes = @{NSForegroundColorAttributeName:UIColor.labelColor};
    appearance.largeTitleTextAttributes = appearance.titleTextAttributes;
    UIBarButtonItemAppearance *button = [[UIBarButtonItemAppearance alloc] initWithStyle:UIBarButtonItemStylePlain];
    button.normal.titleTextAttributes = @{NSForegroundColorAttributeName:UIColor.systemBlueColor};
    appearance.buttonAppearance = button; appearance.doneButtonAppearance = button; appearance.backButtonAppearance = button;
    self.navigationItem.standardAppearance = appearance; self.navigationItem.scrollEdgeAppearance = appearance;
    self.navigationItem.compactAppearance = appearance;
    if (@available(iOS 15.0, *)) self.navigationItem.compactScrollEdgeAppearance = appearance;
    self.navigationItem.rightBarButtonItem.tintColor = UIColor.systemBlueColor;
}
- (void)reload {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self reload]; }); return; }
    [self applyTheme]; [self.tableView reloadData];
}
@end

@interface DKRuntimeConfigKeywordsPage : DKRuntimeConfigPage
@property(nonatomic, copy) NSArray<NSString *> *keywords;
@end
@implementation DKRuntimeConfigKeywordsPage
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"在线补充过滤词"; }
- (void)reload {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self reload]; }); return; }
    self.keywords = DKRuntimeConfigKeywords(); [super reload];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return MAX((NSUInteger)1, self.keywords.count); }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"这里只显示当前生效的在线补充词，不包含你手动填写的过滤词。关闭配置热更新或补充过滤词后立即停用。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    if (self.keywords.count) return DKConfigCell(self.keywords[path.row], nil, NO);
    NSString *detail = !DKRuntimeConfigEnabled() ? @"请先开启配置热更新。" : !DKRuntimeConfigRulesEnabled() ?
        @"请先开启“使用在线补充过滤词”。" : @"当前没有可生效的在线过滤词，请检查配置版本、到期时间和更新状态。";
    return DKConfigCell(@"暂无在线补充过滤词", detail, NO);
}
@end

@interface DKRuntimeConfigSettingsPage : DKRuntimeConfigPage
@end
@implementation DKRuntimeConfigSettingsPage
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"配置热更新"; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 4; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 2 : section == 1 ? 4 : section == 2 ? 2 : 1; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"更新开关", @"当前配置", @"更新与查看", @"恢复"][section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"默认关闭。开启后，在抖音前台定期检查配置，仅更新已支持的界面文案、外观参数和补充过滤词；功能代码仍需安装新版插件。在线过滤词需要单独开启。";
    if (section == 1) return @"关闭、过期或无法使用在线配置时采用内置配置；不会改写你保存的设置和过滤词。";
    if (section == 2) return self.feedback ?: @"手动检查需要先开启配置热更新。检查结果会显示在上方状态中。";
    return @"恢复后关闭自动更新并停用在线配置，可随时重新开启。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    NSDictionary *status = DKRuntimeConfigStatus();
    if (path.section == 0) {
        BOOL automatic = path.row == 0;
        UITableViewCell *cell = DKConfigCell(automatic ? @"启用配置热更新" : @"使用在线补充过滤词",
            automatic ? @"在前台自动检查可用配置" : @"在手动过滤词之外应用在线补充规则", NO);
        UISwitch *toggle = [UISwitch new]; toggle.onTintColor = UIColor.systemBlueColor;
        toggle.on = automatic ? DKRuntimeConfigEnabled() : DKRuntimeConfigRulesEnabled();
        toggle.enabled = DKLicenseIsAuthorized();
        [toggle addTarget:self action:automatic ? @selector(toggleAutomatic:) : @selector(toggleRules:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle; return cell;
    }
    if (path.section == 1) {
        if (path.row == 0) {
            NSNumber *revision = [status[@"revision"] isKindOfClass:NSNumber.class] ? status[@"revision"] : nil;
            return DKConfigCell(@"配置版本", revision.longLongValue > 0 ? [NSString stringWithFormat:@"第 %@ 版", revision] : @"内置配置", NO);
        }
        if (path.row == 1) return DKConfigCell(@"最近检查", DKConfigTime(status[@"updatedAt"], @"尚未检查"), NO);
        if (path.row == 2) return DKConfigCell(@"到期时间", DKConfigTime(status[@"expiresAt"], @"内置配置不设到期时间"), NO);
        NSString *message = [status[@"message"] isKindOfClass:NSString.class] ? status[@"message"] : nil;
        if ([status[@"pending"] boolValue]) message = @"正在检查更新…";
        return DKConfigCell(@"运行状态", message.length ? message : DKRuntimeConfigEnabled() ? @"已开启，等待检查" : @"已关闭，使用内置配置", NO);
    }
    if (path.section == 2) {
        if (path.row == 0) {
            BOOL available = DKRuntimeConfigEnabled() && DKLicenseIsAuthorized() && ![status[@"pending"] boolValue];
            UITableViewCell *cell = DKConfigCell(@"立即检查更新", [status[@"pending"] boolValue] ? @"正在检查…" : nil, available);
            if (!available) cell.textLabel.textColor = UIColor.secondaryLabelColor;
            return cell;
        }
        UITableViewCell *cell = DKConfigCell(@"查看在线补充过滤词", [NSString stringWithFormat:@"当前生效 %lu 个", (unsigned long)DKRuntimeConfigKeywords().count], YES);
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator; return cell;
    }
    UITableViewCell *cell = DKConfigCell(@"恢复内置配置", @"关闭自动更新，立即使用内置内容", YES);
    cell.textLabel.textColor = UIColor.systemRedColor; return cell;
}
- (void)toggleAutomatic:(UISwitch *)toggle {
    ++self.checkGeneration; self.feedback = nil; DKRuntimeConfigSetEnabled(toggle.on); [self reload];
}
- (void)toggleRules:(UISwitch *)toggle { self.feedback = nil; DKRuntimeConfigSetRulesEnabled(toggle.on); [self reload]; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 2 && path.row == 1) {
        [self.navigationController pushViewController:[DKRuntimeConfigKeywordsPage new] animated:YES]; return;
    }
    if (path.section == 2 && path.row == 0) {
        if (!DKRuntimeConfigEnabled() || !DKLicenseIsAuthorized() || [DKRuntimeConfigStatus()[@"pending"] boolValue]) return;
        NSUInteger generation = ++self.checkGeneration; self.feedback = @"正在检查更新…";
        __weak typeof(self) weakSelf = self;
        DKRuntimeConfigRefresh(^(BOOL success, NSString *message) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) self = weakSelf;
                if (!self || generation != self.checkGeneration) return;
                self.feedback = message.length ? message : success ? @"配置检查完成" : @"检查失败，请稍后重试"; [self reload];
            });
        });
        [self reload]; return;
    }
    if (path.section != 3 || self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复内置配置？"
        message:@"将关闭自动更新并清除当前在线配置，补充过滤词会立即停用。你手动保存的设置和过滤词会保留。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"恢复内置配置" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        __strong typeof(weakSelf) self = weakSelf; if (!self) return;
        ++self.checkGeneration; DKRuntimeConfigRestoreBuiltin(); self.feedback = @"已恢复内置配置并关闭自动更新"; [self reload];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end

UIViewController *DKRuntimeConfigSettingsController(void) { return [DKRuntimeConfigSettingsPage new]; }

__attribute__((constructor)) static void DKRuntimeConfigRegisterSettings(void) {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    DKSettingsRegister(DKKeyRuntimeConfigSettings, ^AWESettingItemModel *{
        return DKSettingsWithoutBackup(DKMakeAction(DKKeyRuntimeConfigSettings, @"配置热更新",
            DKRuntimeConfigEnabled() ? @"已开启 · 版本、检查状态与在线补充过滤词" : @"默认关闭 · 按需启用在线配置",
            ^(__unused AWESettingItemModel *item, UIViewController *presenter) {
                if (!presenter) return;
                UIViewController *page = DKRuntimeConfigSettingsController();
                if (presenter.navigationController) [presenter.navigationController pushViewController:page animated:YES];
                else {
                    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
                    page.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleDone target:page action:@selector(dismissSettings)];
                    [presenter presentViewController:navigation animated:YES completion:nil];
                }
            }));
    });
}

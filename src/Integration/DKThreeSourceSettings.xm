#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <string.h>
#import "DKKeys.h"
#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKHookCoverage.h"
#import "DKRuntimeLog.h"
#import "DKRuntimeLogSettings.h"
#import "DKDySkinRuntime.h"
#import "DKDYinsRuntime.h"
#import "DKDYtcSRuntime.h"

// The declarations used by the existing host settings entry.
@interface AWESettingItemModel : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *detail;
@property (nonatomic, assign) NSInteger type;
@property (nonatomic, copy) NSString *svgIconImageName;
@property (nonatomic, assign) NSInteger cellType;
@property (nonatomic, assign) NSInteger colorStyle;
@property (nonatomic, assign) BOOL isEnable;
@property (nonatomic, copy) void (^cellTappedBlock)(void);
@end

@interface AWESettingSectionModel : NSObject
@property (nonatomic, assign) NSInteger type;
@property (nonatomic, assign) CGFloat sectionHeaderHeight;
@property (nonatomic, copy) NSString *sectionHeaderTitle;
@property (nonatomic, strong) NSArray *itemArray;
@end

@interface AWESettingsViewModel : NSObject
@property (nonatomic, strong) NSArray *sectionDataArray;
@property (nonatomic, weak) id controllerDelegate;
@end

static NSString *const DKThreeSourceTitle = @"抖音助手";

static void DKShowSourceStatus(UIViewController *presenter, NSString *title, NSString *status) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:status preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

@interface DKThreeSourceSettingsController : UITableViewController
@end

@implementation DKThreeSourceSettingsController
- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [NSString stringWithFormat:@"%@ %@", DKThreeSourceTitle, DK_VERSION];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 54;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(closeSettings)];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

- (void)closeSettings {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? 4 : 3;
}

- (NSString *)tableView:(__unused UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"来源" : @"授权与诊断";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"SourceSettings"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"SourceSettings"];
    cell.detailTextLabel.numberOfLines = 0;
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.detailTextLabel.text = nil;
    if (indexPath.section == 0) {
        NSArray<NSString *> *titles = @[@"DySkin 消息页装扮", @"DySkin 私信聊天装扮", @"DYins 还原版", @"DYtcS 适配状态"];
        cell.textLabel.text = titles[indexPath.row];
        if (indexPath.row == 2) cell.detailTextLabel.text = @"四条还原路径的挂载状态";
        if (indexPath.row == 3) cell.detailTextLabel.text = @"静态重建、非原代码、待真机验证";
    } else if (indexPath.row == 0) {
        cell.textLabel.text = @"卡密与授权";
        cell.detailTextLabel.text = DKLicenseStatusText();
    } else if (indexPath.row == 1) {
        cell.textLabel.text = @"诊断日志";
        cell.detailTextLabel.text = @"查看并导出来源、映像和 Hook 状态";
    } else {
        UISwitch *toggle = [UISwitch new];
        toggle.on = DKRuntimeLogEnabled();
        toggle.accessibilityLabel = @"记录诊断日志";
        [toggle addTarget:self action:@selector(setRecording:) forControlEvents:UIControlEventValueChanged];
        cell.textLabel.text = @"记录诊断日志";
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.accessoryView = toggle;
    }
    return cell;
}

- (void)setRecording:(UISwitch *)toggle {
    if (!DKLicenseFeaturesEnabledAtLaunch()) {
        toggle.on = DKRuntimeLogEnabled();
        DKLicenseOpen(self);
        return;
    }
    DKRuntimeLogSetEnabled(toggle.on);
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (!DKLicenseFeaturesEnabledAtLaunch() || (indexPath.section == 1 && indexPath.row == 0)) {
        DKLicenseOpen(self);
        return;
    }
    if (indexPath.section == 1) {
        if (indexPath.row == 1) DKRuntimeLogOpen(self);
        return;
    }
    if (indexPath.row == 2) {
        DKShowSourceStatus(self, @"DYins 还原版", DKDYinsStatus());
        return;
    }
    if (indexPath.row == 3) {
        DKShowSourceStatus(self, @"DYtcS 适配状态", DKDYtcSStatus());
        return;
    }
    UIViewController *page = DKDySkinSettingsControllerForSection(indexPath.row == 0 ? DKDySkinSettingsPageMessages : DKDySkinSettingsPageChat);
    if (page) [self presentViewController:page animated:YES completion:nil];
    else DKShowSourceStatus(self, @"DySkin 暂不可用", DKDySkinStatus());
}
@end

static DKHookCoverageCounter DKThreeSourceSettingsHook;

static void DKOpenThreeSourceSettings(UIViewController *presenter) {
    if (!presenter.viewIfLoaded.window || presenter.presentedViewController) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) {
        DKLicenseOpen(presenter);
        return;
    }
    UINavigationController *navigation = [[UINavigationController alloc]
        initWithRootViewController:[DKThreeSourceSettingsController new]];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    [presenter presentViewController:navigation animated:YES completion:nil];
}

static BOOL DKThreeSourceSignature(Method method, const char *result, const char *parameter) {
    if (!method || method_getNumberOfArguments(method) != (parameter ? 3 : 2)) return NO;
    char type[16] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (strcmp(type, result) != 0) return NO;
    if (!parameter) return YES;
    method_getArgumentType(method, 2, type, sizeof(type));
    return strcmp(type, parameter) == 0;
}

static BOOL DKThreeSourceHasSettingsABI(Class itemClass, Class sectionClass, Class viewModelClass) {
    const struct { Class cls; SEL selector; const char *argument; } setters[] = {
        {itemClass, @selector(setIdentifier:), "@"},
        {itemClass, @selector(setTitle:), "@"},
        {itemClass, @selector(setDetail:), "@"},
        {itemClass, @selector(setType:), @encode(NSInteger)},
        {itemClass, @selector(setSvgIconImageName:), "@"},
        {itemClass, @selector(setCellType:), @encode(NSInteger)},
        {itemClass, @selector(setColorStyle:), @encode(NSInteger)},
        {itemClass, @selector(setIsEnable:), @encode(BOOL)},
        {itemClass, @selector(setCellTappedBlock:), "@?"},
        {sectionClass, @selector(setType:), @encode(NSInteger)},
        {sectionClass, @selector(setSectionHeaderHeight:), @encode(CGFloat)},
        {sectionClass, @selector(setSectionHeaderTitle:), "@"},
        {sectionClass, @selector(setItemArray:), "@"},
    };
    for (NSUInteger index = 0; index < sizeof(setters) / sizeof(setters[0]); index++) {
        Method setter = class_getInstanceMethod(setters[index].cls, setters[index].selector);
        if (!DKThreeSourceSignature(setter, "v", setters[index].argument)) return NO;
    }
    return DKThreeSourceSignature(class_getInstanceMethod(viewModelClass, @selector(controllerDelegate)), "@", NULL);
}

%group DKThreeSourceSettingsEntry
%hook AWESettingsViewModel
- (NSArray *)sectionDataArray {
    NSArray *sections = %orig;
    DKHookCoverageHit(&DKThreeSourceSettingsHook);
    if (![sections isKindOfClass:NSArray.class]) return sections;

    BOOL mainPage = NO;
    for (id section in sections) {
        if (![section respondsToSelector:@selector(sectionHeaderTitle)]) continue;
        NSString *title = [section sectionHeaderTitle];
        if (![title isKindOfClass:NSString.class]) continue;
        if ([title isEqualToString:DKThreeSourceTitle] || [title isEqualToString:@"Douyin-Assistant"] ||
            [title isEqualToString:@"DYKiller"]) return sections;
        if ([title isEqualToString:@"账号"] || [title isEqualToString:@"帳號"] || [title isEqualToString:@"Account"] ||
            [title isEqualToString:@"通用"] || [title isEqualToString:@"General"]) mainPage = YES;
    }
    if (!mainPage) return sections;

    AWESettingItemModel *entry = [[%c(AWESettingItemModel) alloc] init];
    AWESettingSectionModel *section = [[%c(AWESettingSectionModel) alloc] init];
    if (!entry || !section) return sections;
    entry.identifier = @"DYKiller";
    entry.title = DKThreeSourceTitle;
    entry.detail = DK_VERSION;
    entry.type = 0;
    entry.svgIconImageName = @"ic_gearsimplify_outlined_20";
    entry.cellType = 26;
    entry.colorStyle = 0;
    entry.isEnable = YES;
    __weak AWESettingsViewModel *viewModel = self;
    entry.cellTappedBlock = ^{
        id delegate = viewModel.controllerDelegate;
        if ([delegate isKindOfClass:UIViewController.class]) DKOpenThreeSourceSettings(delegate);
    };

    section.itemArray = @[entry];
    section.type = 0;
    section.sectionHeaderHeight = 40;
    section.sectionHeaderTitle = DKThreeSourceTitle;
    return [@[section] arrayByAddingObjectsFromArray:sections];
}
%end
%end

static void DKInstallThreeSourceSettingsEntry(void) {
    static BOOL installed;
    if (installed) return;

    Class viewModelClass = NSClassFromString(@"AWESettingsViewModel");
    Class itemClass = NSClassFromString(@"AWESettingItemModel");
    Class sectionClass = NSClassFromString(@"AWESettingSectionModel");
    Method method = viewModelClass ? class_getInstanceMethod(viewModelClass, @selector(sectionDataArray)) : NULL;
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    IMP original = method ? method_getImplementation(method) : NULL;
    NSString *reason = nil;
    if (!viewModelClass || !itemClass || !sectionClass) reason = @"class_missing";
    else if (!method) reason = @"selector_missing";
    else if (!original || !DKThreeSourceSignature(method, "@", NULL) ||
             !DKThreeSourceHasSettingsABI(itemClass, sectionClass, viewModelClass)) reason = @"settings_abi_unavailable";
    if (!reason) {
        %init(DKThreeSourceSettingsEntry);
        installed = method_getImplementation(class_getInstanceMethod(viewModelClass, @selector(sectionDataArray))) != original;
        if (!installed) reason = @"implementation_install_failed";
    }
    DKHookCoverageSetStatus(@"Host", @"AWESettingsViewModel", @"sectionDataArray", &DKThreeSourceSettingsHook,
        installed, encoding, original, reason);
}

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        DKInstallThreeSourceSettingsEntry();
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *notification) { DKInstallThreeSourceSettingsEntry(); }];
    });
}

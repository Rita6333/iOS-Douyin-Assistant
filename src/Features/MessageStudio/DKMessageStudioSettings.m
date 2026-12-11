#import "DKMessageStudio.h"
#import "DKSettings.h"
#import "DKKeys.h"
#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DY778Core.h"
#import <PhotosUI/PHPicker.h>
#import <ImageIO/ImageIO.h>

static NSString *DKStudioString(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }

static UITableViewCell *DKStudioCell(NSString *title, NSString *detail, BOOL arrow) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.text = title; cell.textLabel.numberOfLines = 0;
    cell.textLabel.textColor = UIColor.labelColor; cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.text = detail; cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor; cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    cell.accessoryType = arrow ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    cell.selectionStyle = arrow ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    return cell;
}

static BOOL DKStudioAccountMatches(NSString *account) {
    if (account.length && [account isEqualToString:DY778CurrentAccountID()]) return YES;
    DY778Toast(@"账号已切换，请重新打开消息页装扮"); return NO;
}

static NSString *DKStudioImageDirectory(void) {
    NSString *base = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    return base.length ? [base stringByAppendingPathComponent:@"DYKiller/MessageStudio"] : nil;
}

static BOOL DKStudioImageKey(NSString *key) {
    return key.length && [@[@"selfAvatar", @"peerAvatar", @"wallpaper"] containsObject:key];
}

static void DKStudioRemoveUnusedImage(NSString *path) {
    NSString *directory = DKStudioImageDirectory().stringByStandardizingPath;
    NSString *candidate = path.stringByStandardizingPath;
    if (!path.isAbsolutePath || !directory.length || ![candidate.stringByDeletingLastPathComponent isEqualToString:directory] ||
        ![candidate.pathExtension isEqualToString:@"jpg"] || ![[NSUUID alloc] initWithUUIDString:candidate.lastPathComponent.stringByDeletingPathExtension]) return;
    NSDictionary *accounts = [DY778Preferences() objectForKey:@"message.studio.accounts"];
    if (accounts && ![accounts isKindOfClass:NSDictionary.class]) return;
    for (id value in accounts.allValues) {
        if (![value isKindOfClass:NSDictionary.class]) continue;
        for (NSString *key in @[@"selfAvatar", @"peerAvatar", @"wallpaper"])
            if ([DKStudioString(value[key]).stringByStandardizingPath isEqualToString:candidate]) return;
    }
    [NSFileManager.defaultManager removeItemAtPath:candidate error:nil];
}

static NSDateFormatter *DKStudioDateFormatter(void) {
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    formatter.timeZone = NSTimeZone.localTimeZone; formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"yyyy-MM-dd"; formatter.lenient = NO; return formatter;
}

static NSDate *DKStudioDate(NSString *value) {
    if (value.length != 10) return nil;
    NSDateFormatter *formatter = DKStudioDateFormatter(); NSDate *date = [formatter dateFromString:value];
    return date && [[formatter stringFromDate:date] isEqualToString:value] ? date : nil;
}

@interface DKStudioSettingsBase : UITableViewController
@property(nonatomic, copy) NSString *account;
@property(nonatomic) UIUserInterfaceStyle appliedStyle;
- (void)reload;
@end
@implementation DKStudioSettingsBase
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 70;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:DKMessageStudioChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:UIApplicationDidBecomeActiveNotification object:nil];
    [self applyTheme];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reload]; }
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
    appearance.titleTextAttributes = @{NSForegroundColorAttributeName:UIColor.labelColor}; appearance.largeTitleTextAttributes = appearance.titleTextAttributes;
    UIBarButtonItemAppearance *buttons = [[UIBarButtonItemAppearance alloc] initWithStyle:UIBarButtonItemStylePlain];
    buttons.normal.titleTextAttributes = @{NSForegroundColorAttributeName:UIColor.systemBlueColor};
    appearance.buttonAppearance = appearance.doneButtonAppearance = appearance.backButtonAppearance = buttons;
    self.navigationItem.standardAppearance = self.navigationItem.scrollEdgeAppearance = self.navigationItem.compactAppearance = appearance;
    if (@available(iOS 15.0, *)) self.navigationItem.compactScrollEdgeAppearance = appearance;
    self.navigationItem.rightBarButtonItem.tintColor = UIColor.systemBlueColor;
}
- (void)reload {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self reload]; }); return; }
    [self applyTheme]; [self.tableView reloadData];
}
@end

@interface DKStudioDateEditor : DKStudioSettingsBase
@property(nonatomic, copy) NSString *configKey;
@property(nonatomic, strong) UIDatePicker *picker;
@property(nonatomic, copy) NSString *initialValue;
@end
@implementation DKStudioDateEditor
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = [self.configKey isEqualToString:@"anniversaryDate"] ? @"纪念日日期" : @"下次见面日期";
    self.picker = [UIDatePicker new]; self.picker.datePickerMode = UIDatePickerModeDate;
    self.picker.preferredDatePickerStyle = UIDatePickerStyleWheels;
    self.picker.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    self.picker.timeZone = NSTimeZone.localTimeZone; self.picker.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    self.picker.date = DKStudioDate(self.initialValue) ?: NSDate.date;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone target:self action:@selector(save)];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return 2; }
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)path { return path.row == 0 ? 220 : 54; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"按手机当前时区保存公历日期。选择后点“保存”才会生效；清空后卡片提示待设置。纪念日在未来时显示尚未开始。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = DKStudioCell(path.row ? @"清空日期" : nil, nil, NO);
    if (path.row) { cell.textLabel.textColor = UIColor.systemRedColor; cell.selectionStyle = UITableViewCellSelectionStyleDefault; }
    else { self.picker.frame = cell.contentView.bounds; self.picker.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; [cell.contentView addSubview:self.picker]; }
    return cell;
}
- (void)writeDate:(NSString *)date {
    if (!DKStudioAccountMatches(self.account)) return;
    NSMutableDictionary *config = [DKMessageStudioConfig() mutableCopy]; config[self.configKey] = date;
    if (DKMessageStudioSaveConfig(config)) [self.navigationController popViewControllerAnimated:YES];
    else DY778Toast(@"日期保存失败，请重新打开设置");
}
- (void)save {
    NSString *date = [DKStudioDateFormatter() stringFromDate:self.picker.date];
    if (!DKStudioDate(date)) { DY778Toast(@"请选择有效的公历日期"); return; } [self writeDate:date];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES]; if (path.row == 1) [self writeDate:@""];
}
@end

@interface DKMessageStudioSettingsPage : DKStudioSettingsBase <PHPickerViewControllerDelegate>
@property(nonatomic, copy) NSString *pickingKey;
@property(nonatomic, weak) PHPickerViewController *photoPicker;
@property(nonatomic) NSUInteger photoGeneration;
@property(nonatomic) BOOL photoLoading;
@end

// Decode a bounded local thumbnail; the selected original and metadata are never copied or uploaded.
static NSData *DKStudioImageJPEG(NSURL *url, BOOL wallpaper) {
    CGImageSourceRef source = url ? CGImageSourceCreateWithURL((__bridge CFURLRef)url,
        (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageSourceShouldCache:@NO}) : NULL;
    if (!source) return nil;
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:wallpaper ? @2048 : @512,
        (__bridge NSString *)kCGImageSourceShouldCacheImmediately:@YES});
    CFRelease(source); if (!image) return nil;
    NSData *data = UIImageJPEGRepresentation([UIImage imageWithCGImage:image], .88); CGImageRelease(image); return data;
}

@implementation DKMessageStudioSettingsPage
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"消息页装扮"; }
- (void)reload {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self reload]; }); return; }
    if (![self.account isEqualToString:DY778CurrentAccountID()] && (self.photoLoading || self.pickingKey.length)) {
        ++self.photoGeneration; self.photoLoading = NO; self.pickingKey = nil;
    }
    [super reload];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 5; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? 5 : section == 1 ? 4 : section == 2 ? 3 : section == 3 ? 2 : 1;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"页面样式", @"双方信息", @"纪念日", @"下次见面", @"适配状态"][section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (!self.account.length || ![self.account isEqualToString:DY778CurrentAccountID()]) return @"账号已切换或尚未登录，请返回后重新打开消息页装扮。";
    if (section == 0) return self.photoLoading ? @"正在处理选择的照片…可重新选择或恢复默认以取消本次处理。" : @"仅装扮消息主页，保留原生会话与入口。玻璃模式参照评论区：清透突出壁纸，柔和增加模糊。壁纸优先于渐变；图片与账号配置仅保存在本机，不上传、不随通用设置备份导出。";
    if (section == 1) return self.photoLoading ? @"正在处理选择的照片…可重新选择或恢复默认以取消本次处理。" : @"头像只保存在本机，不上传、不随通用设置备份导出。仅选择头像不会修改抖音账号头像；点击头像项可从照片选择或恢复默认。";
    if (section == 2) return @"日期首次为空，可稍后填写。按本地公历天数计算，纪念日当天为第 1 天；未来日期显示尚未开始。";
    if (section == 3) return @"日期首次为空，支持未来或过去的日期；卡片会区分倒计时、今天和已过期。";
    return @"若尚未识别消息主页，请先打开抖音“消息”页。不同抖音版本的可用入口以实际适配状态为准。";
}
- (UITableViewCell *)switchCell:(NSString *)title detail:(NSString *)detail key:(NSString *)key {
    UITableViewCell *cell = DKStudioCell(title, detail, NO);
    UISwitch *toggle = [UISwitch new]; toggle.onTintColor = UIColor.systemPinkColor;
    NSDictionary *config = DKMessageStudioConfig(); toggle.on = [config[key] boolValue];
    toggle.accessibilityIdentifier = key;
    toggle.enabled = self.account.length && [self.account isEqualToString:DY778CurrentAccountID()] && DKLicenseIsAuthorized();
    [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged]; cell.accessoryView = toggle; return cell;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    NSDictionary *config = DKMessageStudioConfig();
    if (path.section == 0) {
        if (path.row == 0) return [self switchCell:@"启用消息页装扮" detail:@"液态玻璃、自定义壁纸与纪念日卡片" key:@"enabled"];
        if (path.row == 1) return [self switchCell:@"渐变背景" detail:DKStudioString(config[@"wallpaper"]).length ? @"已使用壁纸；此开关控制无壁纸时的背景" : @"无壁纸时生效；关闭后使用简洁背景" key:@"gradient"];
        if (path.row == 2) return [self switchCell:@"显示双方头像" detail:@"在纪念日区域展示双方头像和名称" key:@"showAvatars"];
        if (path.row == 3) return DKStudioCell(@"液态玻璃模式", [DKStudioString(config[@"glassStyle"]) isEqualToString:@"regular"] ? @"柔和 · 增加模糊，参照评论区" : @"清透 · 突出壁纸，参照评论区", YES);
        return DKStudioCell(@"消息页壁纸", DKStudioString(config[@"wallpaper"]).length ? @"已自定义 · 点按更换或恢复默认背景" : @"渐变或默认背景 · 从照片选择", YES);
    }
    if (path.section == 1) {
        if (path.row == 0) return DKStudioCell(@"我的名称", DKStudioString(config[@"selfName"]), YES);
        if (path.row == 1) return DKStudioCell(@"对方名称", DKStudioString(config[@"peerName"]), YES);
        NSString *key = path.row == 2 ? @"selfAvatar" : @"peerAvatar";
        return DKStudioCell(path.row == 2 ? @"我的头像" : @"对方头像", DKStudioString(config[key]).length ? @"已自定义 · 点按更换或恢复默认" : @"默认头像 · 从照片选择", YES);
    }
    if (path.section == 2) {
        if (path.row == 0) return [self switchCell:@"显示纪念日卡片" detail:@"日期与标题由你填写" key:@"anniversaryEnabled"];
        if (path.row == 1) return DKStudioCell(@"卡片标题", DKStudioString(config[@"title"]), YES);
        NSString *value = DKStudioString(config[@"anniversaryDate"]); return DKStudioCell(@"纪念日日期", value.length ? value : @"待设置", YES);
    }
    if (path.section == 3) {
        if (!path.row) return [self switchCell:@"显示下次见面卡片" detail:@"显示距离下一次见面的天数" key:@"meetingEnabled"];
        NSString *value = DKStudioString(config[@"meetingDate"]); return DKStudioCell(@"下次见面日期", value.length ? value : @"待设置", YES);
    }
    return DKStudioCell(@"消息主页", DKMessageStudioStatus(), NO);
}
- (BOOL)write:(id)value key:(NSString *)key {
    if (!DKStudioAccountMatches(self.account)) return NO;
    NSMutableDictionary *config = [DKMessageStudioConfig() mutableCopy];
    NSString *previous = DKStudioImageKey(key) ? DKStudioString(config[key]) : nil;
    config[key] = value;
    if (!DKMessageStudioSaveConfig(config)) { DY778Toast(@"保存失败，请重新打开消息页装扮"); return NO; }
    if (![previous isEqual:value]) DKStudioRemoveUnusedImage(previous);
    [self reload]; return YES;
}
- (void)toggle:(UISwitch *)toggle { [self write:@(toggle.on) key:toggle.accessibilityIdentifier]; [self reload]; }
- (void)editText:(NSString *)key title:(NSString *)title limit:(NSUInteger)limit {
    if (!DKStudioAccountMatches(self.account) || self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
        message:[NSString stringWithFormat:@"最多 %lu 字，不支持换行。", (unsigned long)limit] preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = DKStudioString(DKMessageStudioConfig()[key]); field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.autocorrectionType = UITextAutocorrectionTypeNo; field.returnKeyType = UIReturnKeyDone;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf write:[key isEqualToString:@"title"] ? @"相恋纪念" : [key isEqualToString:@"selfName"] ? @"我" : @"对方" key:key];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *value = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!value.length || value.length > limit || [value rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound ||
            [value rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound) {
            DY778Toast([NSString stringWithFormat:@"请输入 1–%lu 字的单行内容", (unsigned long)limit]); return;
        }
        [weakSelf write:value key:key];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)editDate:(NSString *)key {
    if (!DKStudioAccountMatches(self.account)) return;
    DKStudioDateEditor *editor = [DKStudioDateEditor new]; editor.account = self.account; editor.configKey = key;
    editor.initialValue = DKStudioString(DKMessageStudioConfig()[key]); [self.navigationController pushViewController:editor animated:YES];
}
- (void)editGlassStyle:(NSIndexPath *)path {
    if (!DKStudioAccountMatches(self.account) || self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"液态玻璃模式"
        message:@"参照评论区玻璃效果；清透突出背景，柔和增加模糊。" preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"清透" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf write:@"clear" key:@"glassStyle"];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"柔和" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf write:@"regular" key:@"glassStyle"];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    alert.popoverPresentationController.sourceView = [self.tableView cellForRowAtIndexPath:path] ?: self.tableView;
    alert.popoverPresentationController.sourceRect = alert.popoverPresentationController.sourceView.bounds;
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)beginPhotoSelection:(NSString *)key {
    if (!DKStudioImageKey(key) || !DKStudioAccountMatches(self.account) || self.presentedViewController) return;
    ++self.photoGeneration; self.photoLoading = NO; self.pickingKey = key;
    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
    configuration.filter = PHPickerFilter.imagesFilter; configuration.selectionLimit = 1;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
    picker.delegate = self; self.photoPicker = picker;
    [self reload]; [self presentViewController:picker animated:YES completion:nil];
}
- (void)editImage:(NSString *)key source:(NSIndexPath *)path {
    if (!DKStudioImageKey(key) || !DKStudioAccountMatches(self.account) || self.presentedViewController) return;
    BOOL wallpaper = [key isEqualToString:@"wallpaper"];
    NSString *title = wallpaper ? @"消息页壁纸" : [key isEqualToString:@"selfAvatar"] ? @"我的头像" : @"对方头像";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
        message:wallpaper ? @"选择照片作为消息页背景，仅保存在本机。恢复默认后使用渐变开关指定的背景。" : @"选择的照片仅用于本机消息页装扮。"
        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"从照片选择" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakAlert dismissViewControllerAnimated:YES completion:^{
            [weakSelf beginPhotoSelection:key];
        }];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:wallpaper ? @"恢复渐变／默认背景" : @"恢复默认头像" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !DKStudioAccountMatches(self.account)) return;
        ++self.photoGeneration; self.photoLoading = NO; self.pickingKey = nil;
        [self write:@"" key:key];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    alert.popoverPresentationController.sourceView = [self.tableView cellForRowAtIndexPath:path] ?: self.tableView;
    alert.popoverPresentationController.sourceRect = alert.popoverPresentationController.sourceView.bounds;
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    if (picker != self.photoPicker) return;
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSString *key = self.pickingKey; self.pickingKey = nil; self.photoPicker = nil;
    if (!results.count || !DKStudioImageKey(key) || !DKStudioAccountMatches(self.account)) return;
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (![provider hasItemConformingToTypeIdentifier:@"public.image"]) { DY778Toast(@"请选择可读取的照片"); return; }
    NSUInteger generation = self.photoGeneration; NSString *account = [self.account copy];
    BOOL wallpaper = [key isEqualToString:@"wallpaper"]; self.photoLoading = YES; [self reload];
    __weak typeof(self) weakSelf = self;
    [provider loadFileRepresentationForTypeIdentifier:@"public.image" completionHandler:^(NSURL *url, NSError *error) {
        NSData *data = !error ? DKStudioImageJPEG(url, wallpaper) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf; if (!self || generation != self.photoGeneration) return;
            self.photoLoading = NO;
            if (![self.account isEqualToString:account] || !DKStudioAccountMatches(account)) { [self reload]; return; }
            NSUInteger maximumBytes = (wallpaper ? 12 : 2) * 1024 * 1024;
            if (!data.length || data.length > maximumBytes) { DY778Toast(@"照片读取失败或处理后过大，请换一张图片"); [self reload]; return; }
            NSString *directory = DKStudioImageDirectory();
            NSError *writeError = nil;
            if (!directory.length || ![NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:&writeError]) {
                DY778Toast(@"图片保存失败，请检查存储空间"); [self reload]; return;
            }
            NSString *file = [directory stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"jpg"]];
            if (![data writeToFile:file options:NSDataWritingAtomic error:&writeError]) { DY778Toast(@"图片保存失败，请检查存储空间"); [self reload]; return; }
            if (![self write:file key:key]) DKStudioRemoveUnusedImage(file);
        });
    }];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES]; if (!DKStudioAccountMatches(self.account)) return;
    if (path.section == 0) {
        if (path.row == 3) [self editGlassStyle:path];
        else if (path.row == 4) [self editImage:@"wallpaper" source:path];
    } else if (path.section == 1) {
        if (path.row < 2) [self editText:path.row == 0 ? @"selfName" : @"peerName" title:path.row == 0 ? @"我的名称" : @"对方名称" limit:20];
        else [self editImage:path.row == 2 ? @"selfAvatar" : @"peerAvatar" source:path];
    } else if (path.section == 2) {
        if (path.row == 1) [self editText:@"title" title:@"纪念日标题" limit:30];
        else if (path.row == 2) [self editDate:@"anniversaryDate"];
    } else if (path.section == 3 && path.row == 1) [self editDate:@"meetingDate"];
}
@end

UIViewController *DKMessageStudioSettingsController(void) {
    DKMessageStudioSettingsPage *page = [DKMessageStudioSettingsPage new]; page.account = DY778CurrentAccountID(); return page;
}

__attribute__((constructor)) static void DKMessageStudioRegisterSettings(void) {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    DKSettingsRegister(DKKeyMessageStudioSettings, ^AWESettingItemModel *{
        return DKSettingsWithoutBackup(DKMakeAction(DKKeyMessageStudioSettings, @"消息页装扮", @"液态玻璃、自定义壁纸与纪念日卡片",
            ^(__unused AWESettingItemModel *item, UIViewController *presenter) {
                if (!presenter) return;
                UIViewController *page = DKMessageStudioSettingsController();
                if (presenter.navigationController) [presenter.navigationController pushViewController:page animated:YES];
                else {
                    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
                    page.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleDone target:page action:@selector(dismissSettings)];
                    [presenter presentViewController:navigation animated:YES completion:nil];
                }
            }));
    });
}

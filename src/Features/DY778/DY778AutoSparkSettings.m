#import "DY778AutoSpark.h"
#import "DY778AutoSparkPolicy.h"
#import "DY778AutoSparkTemplate.h"
#import "DY778RadarApi.h"
#import "DY778RadarModel.h"

static UITableViewCell *DY778AutoSparkCell(NSString *title, NSString *detail, BOOL arrow) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.text = title; cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.text = detail; cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.backgroundColor = DY778CardBackground();
    cell.accessoryType = arrow ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    return cell;
}
static BOOL DY778AutoSparkCheckAccount(NSString *account) {
    if (account.length && [account isEqual:DY778CurrentAccountID()]) return YES;
    DY778Toast(@"账号已切换，请重新打开自动续火花"); return NO;
}

@interface DY778AutoSparkTextEditor : UIViewController <UITextViewDelegate>
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) NSString *initialText;
@property(nonatomic, copy) NSDictionary *recipient;
@property(nonatomic) BOOL templates;
@property(nonatomic, copy) NSString *previewContext;
@property(nonatomic, copy) void (^saveText)(NSString *);
@property(nonatomic, strong) UITextView *editor;
@property(nonatomic, strong) UILabel *preview;
@end
@implementation DY778AutoSparkTextEditor
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"续火消息"; DY778StyleController(self);
    self.view.backgroundColor = DY778Background();
    self.editor = [UITextView new]; self.editor.delegate = self;
    self.editor.text = self.initialText; self.editor.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.editor.backgroundColor = DY778CardBackground(); self.editor.layer.cornerRadius = 12;
    self.editor.textContainerInset = UIEdgeInsetsMake(14, 12, 14, 12); self.editor.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.editor];
    [NSLayoutConstraint activateConstraints:@[
        [self.editor.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:16],
        [self.editor.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16],
        [self.editor.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16],
        [self.editor.heightAnchor constraintEqualToConstant:220]]];
    self.preview = [UILabel new]; self.preview.numberOfLines = 0; self.preview.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.preview.textColor = UIColor.secondaryLabelColor; self.preview.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.preview];
    [NSLayoutConstraint activateConstraints:@[
        [self.preview.leadingAnchor constraintEqualToAnchor:self.editor.leadingAnchor constant:4],
        [self.preview.trailingAnchor constraintEqualToAnchor:self.editor.trailingAnchor constant:-4],
        [self.preview.topAnchor constraintEqualToAnchor:self.editor.bottomAnchor constant:16]]];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    [self textViewDidChange:self.editor];
}
- (void)textViewDidChange:(UITextView *)textView {
    self.navigationItem.prompt = [NSString stringWithFormat:@"%lu / 500 字，可使用换行和表情", (unsigned long)textView.text.length];
    NSString *preview = self.templates ? DY778AutoSparkExpandTemplate(textView.text, self.recipient, 1, NSDate.date) : textView.text;
    self.preview.text = [NSString stringWithFormat:@"%@\n%@", self.templates ? [NSString stringWithFormat:@"%@ · 示例序号 1（不发送）", self.previewContext ?: @"以“好友”为示例"] : @"消息模板已关闭，按原文发送", preview ?: @"展开结果为空或超过 500 字，请缩短内容。"];
}
- (void)save {
    if (!DY778AutoSparkCheckAccount(self.account)) return;
    NSString *text = self.editor.text ?: @"";
    if (![[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] length] || text.length > 500) {
        DY778Toast(@"请输入 1–500 字的消息内容"); return;
    }
    if (self.templates && !DY778AutoSparkExpandTemplate(text, self.recipient, 1, NSDate.date)) {
        DY778Toast(@"模板展开结果为空或超过 500 字，请缩短消息"); return;
    }
    self.saveText(text); [self.navigationController popViewControllerAnimated:YES];
}
@end

@interface DY778AutoSparkTimeEditor : UIViewController
@property(nonatomic, copy) NSString *account;
@property(nonatomic) NSInteger minute;
@property(nonatomic, copy) void (^saveTime)(NSNumber *);
@property(nonatomic, strong) UIDatePicker *picker;
@end
@implementation DY778AutoSparkTimeEditor
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"每日发送时间"; DY778StyleController(self);
    self.view.backgroundColor = DY778Background(); self.navigationItem.prompt = @"使用手机当前时区，每天发送一次";
    self.picker = [UIDatePicker new]; self.picker.datePickerMode = UIDatePickerModeTime;
    self.picker.preferredDatePickerStyle = UIDatePickerStyleWheels; self.picker.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    self.picker.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    self.picker.timeZone = NSTimeZone.localTimeZone; self.picker.translatesAutoresizingMaskIntoConstraints = NO;
    NSDateComponents *parts = [self.picker.calendar components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:NSDate.date];
    parts.hour = self.minute / 60; parts.minute = self.minute % 60;
    self.picker.date = [self.picker.calendar dateFromComponents:parts] ?: NSDate.date;
    [self.view addSubview:self.picker];
    [NSLayoutConstraint activateConstraints:@[
        [self.picker.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:16],
        [self.picker.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16],
        [self.picker.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:20]]];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone target:self action:@selector(save)];
}
- (void)save {
    if (!DY778AutoSparkCheckAccount(self.account)) return;
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = NSTimeZone.localTimeZone;
    NSDateComponents *parts = [calendar components:NSCalendarUnitHour | NSCalendarUnitMinute fromDate:self.picker.date];
    self.saveTime(@(parts.hour * 60 + parts.minute)); [self.navigationController popViewControllerAnimated:YES];
}
@end

@interface DY778AutoSparkPicker : UITableViewController <UISearchResultsUpdating>
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) NSString *owner;
@property(nonatomic, strong) NSMutableDictionary *selected;
@property(nonatomic, copy) NSArray *friends;
@property(nonatomic, strong) UISearchController *search;
@property(nonatomic, copy) NSString *failure;
@property(nonatomic) BOOL loading;
@property(nonatomic) NSUInteger generation;
@end
@implementation DY778AutoSparkPicker
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"选择续火好友"; DY778StyleController(self);
    self.owner = [@"DY778AutoSpark.Picker." stringByAppendingString:NSUUID.UUID.UUIDString];
    self.selected = [DY778AutoSparkRecipients(DY778AutoSparkConfig(self.account)) mutableCopy];
    self.friends = @[];
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 64;
    self.search = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.search.obscuresBackgroundDuringPresentation = NO; self.search.searchResultsUpdater = self;
    self.search.searchBar.placeholder = @"搜索备注、昵称、抖音号"; self.definesPresentationContext = YES;
    self.navigationItem.searchController = self.search; self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"保存选择" style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(interrupted) name:UIApplicationWillResignActiveNotification object:nil];
    [self loadFriends];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController || self.navigationController.isBeingDismissed) [self interrupted];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)interrupted {
    self.generation++; self.loading = NO; self.failure = @"读取已暂停，点此重新加载";
    [DY778RadarNetwork.shared cancelOwner:self.owner]; [self.tableView reloadData];
}
- (void)loadFriends {
    if (self.loading || !DY778AutoSparkCheckAccount(self.account)) return;
    self.loading = YES; self.failure = nil; [self.tableView reloadData];
    NSUInteger generation = ++self.generation; __weak typeof(self) weakSelf = self;
    [DY778RadarApi friendsForOwner:self.owner completion:^(id value, NSError *error) {
        typeof(self) self = weakSelf; if (!self || self.generation != generation) return;
        self.loading = NO;
        if (![self.account isEqual:DY778CurrentAccountID()]) { self.failure = @"账号已切换，请返回重新打开"; [self.tableView reloadData]; return; }
        self.friends = [value isKindOfClass:NSArray.class] ? value : @[];
        self.failure = error.localizedDescription;
        [self.tableView reloadData];
    }];
}
- (NSArray *)visibleFriends {
    // Keep selected recipients visible even if a refreshed contact list is incomplete.
    NSMutableDictionary *profiles = [self.selected mutableCopy];
    for (NSDictionary *profile in self.friends) if (DY778AutoSparkUserID([profile[@"uid"] UTF8String], NULL)) profiles[profile[@"uid"]] = profile;
    NSArray *all = [profiles.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [DY778RadarDisplayName(a) localizedStandardCompare:DY778RadarDisplayName(b)];
    }];
    NSString *query = [self.search.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!query.length) return all;
    return [all filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *profile, NSDictionary *bindings) {
        return [DY778RadarPersonSearchText(profile) localizedCaseInsensitiveContainsString:query];
    }]];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)searchController { [self.tableView reloadData]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section ? 1 : self.visibleFriends.count; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section ? @"联系人" : [NSString stringWithFormat:@"已选 %lu 位好友", (unsigned long)self.selected.count];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section ? @"读取本机互关好友，可搜索并多选。未看到好友时，先打开抖音消息页再刷新。点击“保存选择”后生效；返回则放弃本次选择。" : nil;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section) return DY778AutoSparkCell(self.loading ? @"正在读取好友…" : @"刷新好友列表", self.failure, NO);
    NSDictionary *profile = self.visibleFriends[path.row]; NSString *uid = profile[@"uid"];
    UITableViewCell *cell = DY778AutoSparkCell(DY778RadarDisplayName(profile),
        [profile[@"handle"] length] ? [@"抖音号：" stringByAppendingString:profile[@"handle"]] : profile[@"name"], NO);
    BOOL selected = self.selected[uid] != nil; cell.tintColor = DY778Accent();
    cell.accessoryType = selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0); return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES]; if (!DY778AutoSparkCheckAccount(self.account)) return;
    if (path.section) { [self loadFriends]; return; }
    NSDictionary *profile = self.visibleFriends[path.row]; NSString *uid = profile[@"uid"];
    if (self.selected[uid]) [self.selected removeObjectForKey:uid];
    else if (DY778AutoSparkUserID(uid.UTF8String, NULL) && ![uid isEqual:self.account]) self.selected[uid] = profile;
    [self.tableView reloadData];
}
- (void)save {
    if (!DY778AutoSparkCheckAccount(self.account)) return;
    NSMutableDictionary *config = [DY778AutoSparkConfig(self.account) mutableCopy];
    NSDictionary *previous = DY778AutoSparkRecipients(config); NSMutableDictionary *recipients = [NSMutableDictionary dictionary];
    for (NSString *uid in self.selected) {
        NSMutableDictionary *recipient = [previous[uid] isKindOfClass:NSDictionary.class] ? [previous[uid] mutableCopy] : [NSMutableDictionary dictionary];
        NSDictionary *profile = self.selected[uid]; recipient[@"uid"] = uid;
        for (NSString *key in @[@"name", @"remark", @"handle"]) if ([profile[key] isKindOfClass:NSString.class]) recipient[key] = profile[key];
        recipients[uid] = recipient;
    }
    config[@"recipients"] = recipients;
    if (DY778AutoSparkSaveConfig(self.account, config)) [self.navigationController popViewControllerAnimated:YES];
}
@end

@interface DY778AutoSparkController : UITableViewController
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) NSString *uid;
@end
@implementation DY778AutoSparkController
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = self.uid.length ? @"好友续火设置" : @"自动续火花";
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 72;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:DY778PreferencesChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:DY778AutoSparkChangedNotification object:nil];
    [self refresh];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self refresh]; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)refresh { DY778StyleController(self); [self.tableView reloadData]; }
- (NSDictionary *)config { return DY778AutoSparkConfig(self.account); }
- (NSDictionary *)recipient { return self.uid.length ? DY778AutoSparkRecipients(self.config)[self.uid] ?: @{} : @{}; }
- (BOOL)valid {
    if (!DY778AutoSparkCheckAccount(self.account)) return NO;
    if (self.uid.length && !self.recipient.count) { DY778Toast(@"此好友已移除，请返回重新选择"); return NO; }
    return YES;
}
- (NSArray *)recipients {
    return [DY778AutoSparkRecipients(self.config).allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [DY778RadarDisplayName(a) localizedStandardCompare:DY778RadarDisplayName(b)];
    }];
}
- (BOOL)write:(id)value key:(NSString *)key {
    if (![self valid]) return NO;
    NSMutableDictionary *config = [self.config mutableCopy];
    if (self.uid.length) {
        NSMutableDictionary *recipients = [DY778AutoSparkRecipients(config) mutableCopy], *recipient = [self.recipient mutableCopy];
        if (value) recipient[key] = value; else [recipient removeObjectForKey:key];
        recipients[self.uid] = recipient; config[@"recipients"] = recipients;
    } else { if (value) config[key] = value; else [config removeObjectForKey:key]; }
    return DY778AutoSparkSaveConfig(self.account, config);
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.uid.length ? 2 : 5; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!section) return self.uid.length ? 4 : 3;
    if (!self.uid.length && section == 3) return 2;
    if (!self.uid.length && section == 4) return 3;
    return self.uid.length ? 2 : section == 1 ? 1 : MAX((NSInteger)self.recipients.count, 1);
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (!section) return self.uid.length ? DY778RadarDisplayName(self.recipient) : @"默认发送设置";
    if (self.uid.length) return @"管理此好友";
    if (section == 3) return @"后台运行";
    if (section == 4) return @"消息模板";
    return section == 1 ? @"选择对象" : @"好友与今日发送状态";
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"按手机当前时区每天发送一次真实私信，需对方回复才能保持真实火花。默认在前台执行，当天返回前台后补发，跨天不补发旧消息。";
    if (!self.uid.length && section == 1) return @"每位好友可单独设置消息和时间；未单独设置时使用上方默认值。";
    if (!self.uid.length && section == 3) return @"开启后，退到后台时尝试完成已经到点的任务，并等待发送回执。本轮最多运行 25 秒，系统可能更早结束。无法在被挂起、强制关闭或重启后定时唤醒；未提交的任务当天返回前台后继续。";
    if (!self.uid.length && section == 4) return @"默认关闭。开启后，默认消息和每位好友的单独消息均按模板展开；关闭时完整保留花括号原文。未知、嵌套或未闭合的占位符也按原文保留。预览只作示例，不发送消息。";
    return @"发送成功以抖音回执为准。发送失败或结果待确认时当天不自动重发；移除后重新添加、修改内容或时间也不会重复发送。首次使用请正常发送一条文字消息，完成当前抖音版本的文字格式适配。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    NSDictionary *config = self.config, *recipient = self.recipient;
    if (!self.uid.length && path.section == 4) {
        if (!path.row) {
            UITableViewCell *cell = DY778AutoSparkCell(@"使用消息模板", @"自动填写好友名称、日期时间与发送序号", NO);
            UISwitch *toggle = [UISwitch new]; toggle.onTintColor = DY778Accent(); toggle.on = [config[@"templates"] boolValue];
            [toggle addTarget:self action:@selector(toggleTemplates:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle; cell.selectionStyle = UITableViewCellSelectionStyleNone; return cell;
        }
        if (path.row == 1) return DY778AutoSparkCell(@"占位符用法", @"名称、日期、序号与自定义时间格式", YES);
        NSDictionary *person = self.recipients.firstObject ?: @{@"name":@"好友"};
        NSString *text = DY778AutoSparkText(config, person);
        NSString *expanded = [config[@"templates"] boolValue] ? DY778AutoSparkExpandTemplate(text, person, 1, NSDate.date) : text;
        NSString *source = self.recipients.count ? [NSString stringWithFormat:@"以已选好友“%@”预览 · 示例序号 1（不发送）", DY778RadarDisplayName(person)] : @"以“好友”为示例 · 示例序号 1（不发送）";
        return DY778AutoSparkCell(source, expanded ?: @"展开结果为空或超过 500 字，请缩短内容。", NO);
    }
    if (!self.uid.length && path.section == 3) {
        if (path.row == 0) {
            UITableViewCell *cell = DY778AutoSparkCell(@"短时后台续发", @"仅处理退到后台时已经到点的任务", NO);
            UISwitch *toggle = [UISwitch new]; toggle.onTintColor = DY778Accent(); toggle.on = [config[@"background"] boolValue];
            [toggle addTarget:self action:@selector(toggleBackground:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle; cell.selectionStyle = UITableViewCellSelectionStyleNone; return cell;
        }
        UITableViewCell *cell = DY778AutoSparkCell(@"运行状态", DY778AutoSparkRuntimeStatus(), NO);
        cell.selectionStyle = UITableViewCellSelectionStyleNone; return cell;
    }
    if (!path.section) {
        if (path.row == 0) {
            UITableViewCell *cell = DY778AutoSparkCell(self.uid.length ? @"为此好友自动续火" : @"启用自动续火花",
                self.uid.length ? (DY778AutoSparkEnabled() ? @"每天最多发送一次" : @"总开关关闭，开启后生效") : @"只向你选择的好友发送", NO);
            UISwitch *toggle = [UISwitch new]; toggle.onTintColor = DY778Accent();
            toggle.on = self.uid.length ? ![recipient[@"paused"] boolValue] : [config[@"enabled"] boolValue];
            [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle; cell.selectionStyle = UITableViewCellSelectionStyleNone; return cell;
        }
        if (path.row == 1) return DY778AutoSparkCell(self.uid.length ? @"消息内容" : @"默认消息内容", DY778AutoSparkText(config, recipient), YES);
        if (path.row == 2) return DY778AutoSparkCell(self.uid.length ? @"每日发送时间" : @"默认发送时间", DY778AutoSparkTimeText(DY778AutoSparkTime(config, recipient)), YES);
        UITableViewCell *cell = DY778AutoSparkCell(@"今日发送状态", DY778AutoSparkStatus(self.account, self.uid), NO);
        cell.selectionStyle = UITableViewCellSelectionStyleNone; return cell;
    }
    if (self.uid.length) {
        UITableViewCell *cell = DY778AutoSparkCell(path.row ? @"移除此好友" : @"使用默认消息与时间",
            path.row ? @"从自动续火名单中移除" : @"清除此好友单独设置的内容和时间", NO);
        cell.textLabel.textColor = path.row ? UIColor.systemRedColor : DY778Accent(); return cell;
    }
    if (path.section == 1) return DY778AutoSparkCell(@"选择好友", [NSString stringWithFormat:@"已选 %lu 人 · 支持搜索和多选", (unsigned long)self.recipients.count], YES);
    if (!self.recipients.count) return DY778AutoSparkCell(@"尚未选择好友", @"点击上方“选择好友”添加", NO);
    NSDictionary *person = self.recipients[path.row];
    NSString *detail = [NSString stringWithFormat:@"每天 %@ · %@\n%@",
        DY778AutoSparkTimeText(DY778AutoSparkTime(config, person)), [person[@"paused"] boolValue] ? @"已暂停" : @"已启用",
        DY778AutoSparkStatus(self.account, person[@"uid"])];
    return DY778AutoSparkCell(DY778RadarDisplayName(person), detail, YES);
}
- (void)toggle:(UISwitch *)toggle {
    if (![self valid]) { [self refresh]; return; }
    if (!self.uid.length && toggle.on && !DY778AutoSparkRecipients(self.config).count) {
        toggle.on = NO; DY778Toast(@"请先选择至少一位续火好友"); return;
    }
    [self write:self.uid.length ? @(!toggle.on) : @(toggle.on) key:self.uid.length ? @"paused" : @"enabled"];
}
- (void)toggleBackground:(UISwitch *)toggle {
    if (![self write:@(toggle.on) key:@"background"]) [self refresh];
}
- (void)toggleTemplates:(UISwitch *)toggle { if (![self write:@(toggle.on) key:@"templates"]) [self refresh]; }
- (void)showTemplateHelp {
    DY778ShowNotice(self, @"消息模板占位符", @"名称：{name}、{nickname}、{username}、{备注}，依次使用备注、昵称、UID。\n\n日期：{date}、{日期}；完整时间：{datetime}；星期：{weekday}、{星期}（中文）。\n\n分项：{yyyy}/{yy} 年，{MM}/{M} 月，{dd}/{day}/{D} 日，{HH}/{H} 时，{mm}/{min} 分，{ss}/{sec} 秒；也可用 {年}{月}{日}{时}{分}{秒}。\n\n序号：{n}、{N}、{c}、{序号}、{次数}。\n\n格式：{format:yyyy-MM-dd} 或 {time:HH:mm}，格式最多 64 字，使用手机当前时区和公历。\n\n未知、嵌套或未闭合占位符保留原文，不会再次展开名称中的花括号。{d} 尚未提供起算日期，保持原文。展开结果为空或超过 500 字时不发送。");
}
- (void)editText {
    DY778AutoSparkTextEditor *editor = [DY778AutoSparkTextEditor new]; editor.account = self.account;
    editor.initialText = DY778AutoSparkText(self.config, self.recipient);
    editor.templates = [self.config[@"templates"] boolValue];
    editor.recipient = self.uid.length ? self.recipient : self.recipients.firstObject ?: @{@"name":@"好友"};
    editor.previewContext = self.uid.length || self.recipients.count ? [NSString stringWithFormat:@"以已选好友“%@”预览", DY778RadarDisplayName(editor.recipient)] : @"以“好友”为示例";
    __weak typeof(self) weakSelf = self;
    editor.saveText = ^(NSString *text) { [weakSelf write:text key:@"text"]; };
    [self.navigationController pushViewController:editor animated:YES];
}
- (void)editTime {
    DY778AutoSparkTimeEditor *editor = [DY778AutoSparkTimeEditor new]; editor.account = self.account;
    NSInteger minute = DY778AutoSparkTime(self.config, self.recipient); editor.minute = minute >= 0 ? minute : 540;
    __weak typeof(self) weakSelf = self;
    editor.saveTime = ^(NSNumber *minute) { [weakSelf write:minute key:@"minute"]; };
    [self.navigationController pushViewController:editor animated:YES];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES]; if (![self valid]) return;
    if (!path.section) {
        if (path.row == 1) [self editText]; else if (path.row == 2) [self editTime]; return;
    }
    if (!self.uid.length && path.section == 3) return;
    if (!self.uid.length && path.section == 4) { if (path.row == 1) [self showTemplateHelp]; return; }
    if (self.uid.length) {
        if (!path.row) {
            [self write:nil key:@"text"]; [self write:nil key:@"minute"]; [self refresh]; return;
        }
        NSMutableDictionary *config = [self.config mutableCopy], *recipients = [DY778AutoSparkRecipients(config) mutableCopy];
        [recipients removeObjectForKey:self.uid]; config[@"recipients"] = recipients;
        if (DY778AutoSparkSaveConfig(self.account, config)) [self.navigationController popViewControllerAnimated:YES]; return;
    }
    if (path.section == 1) {
        DY778AutoSparkPicker *picker = [DY778AutoSparkPicker new]; picker.account = self.account;
        [self.navigationController pushViewController:picker animated:YES]; return;
    }
    if (!self.recipients.count) return;
    DY778AutoSparkController *controller = [DY778AutoSparkController new]; controller.account = self.account;
    controller.uid = self.recipients[path.row][@"uid"];
    [self.navigationController pushViewController:controller animated:YES];
}
@end

UIViewController *DY778AutoSparkSettingsController(void) {
    DY778AutoSparkController *controller = [DY778AutoSparkController new]; controller.account = DY778CurrentAccountID(); return controller;
}

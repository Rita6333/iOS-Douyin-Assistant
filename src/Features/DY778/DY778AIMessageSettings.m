#import "DY778AIMessage.h"
#import "DY778Core.h"
#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"

@interface DY778AIMessageSettingsPage : UITableViewController
@property(nonatomic, copy) NSString *account;
@end
@implementation DY778AIMessageSettingsPage
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"AI 私信自动回复"; DY778StyleController(self);
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 70;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:DY778PreferencesChangedNotification object:nil];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)refresh { DY778StyleController(self); [self.tableView reloadData]; }
- (NSDictionary *)config { return DY778AIMessageConfig(self.account); }
- (BOOL)validAccount {
    if ([self.account isEqual:DY778CurrentAccountID()] && DKLicenseIsAuthorized()) return YES;
    DY778Toast(@"账号已切换或功能未授权，请重新打开 AI 私信设置"); return NO;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return 5; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"仅在抖音前台打开聊天时处理刚收到的单聊文字；不会读取或发送聊天历史，也不处理群聊、图片和语音。当前这条私信文字会通过 HTTPS 发给你填写的 AI 服务，AI 回复会直接以你的账号发出。每个聊天最多每天 20 条、间隔至少 30 秒；验证码、密码、转账等内容会跳过。默认关闭。首次使用前，请在聊天里手动发送一条文字消息以识别抖音原生格式。API Key 只保存在本机钥匙串。";
}
- (UITableViewCell *)cell:(NSString *)title detail:(NSString *)detail {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.text = title; cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.text = detail; cell.detailTextLabel.numberOfLines = 0; cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.backgroundColor = DY778CardBackground(); cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    NSDictionary *config = self.config;
    if (path.row == 0) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        cell.textLabel.text = @"启用 AI 自动回复"; cell.detailTextLabel.text = @"仅回复符合条件的新单聊文字";
        cell.backgroundColor = DY778CardBackground(); cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UISwitch *toggle = [UISwitch new]; toggle.onTintColor = DY778Accent(); toggle.on = [config[@"enabled"] boolValue];
        toggle.enabled = self.account.length && [self.account isEqual:DY778CurrentAccountID()] && DKLicenseIsAuthorized();
        [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged]; cell.accessoryView = toggle;
        return cell;
    }
    if (path.row == 1) return [self cell:@"AI API Key" detail:DY778AIMessageAPIKey(self.account).length ? @"已配置 · 安全保存在钥匙串 · 点按更换或删除" : @"未配置 · 点按填写"];
    if (path.row == 2) return [self cell:@"OpenAI 兼容接口" detail:config[@"endpoint"] ?: @""];
    if (path.row == 3) return [self cell:@"模型名称" detail:[config[@"model"] length] ? config[@"model"] : @"尚未设置"];
    return [self cell:@"回复风格" detail:config[@"style"] ?: @""];
}
- (void)toggle:(UISwitch *)toggle {
    if (![self validAccount]) { [self refresh]; return; }
    if (toggle.on && (!DY778AIMessageAPIKey(self.account).length || ![self.config[@"model"] length])) {
        toggle.on = NO; DY778Toast(@"请先填写 API Key 和模型名称"); return;
    }
    NSMutableDictionary *config = [self.config mutableCopy]; config[@"enabled"] = @(toggle.on);
    if (!DY778AIMessageSaveConfig(self.account, config)) { toggle.on = !toggle.on; DY778Toast(@"设置保存失败"); }
    [self refresh];
}
- (void)editField:(NSString *)title key:(NSString *)key secure:(BOOL)secure limit:(NSUInteger)limit {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = secure ? @"" : self.config[key]; field.placeholder = secure ? @"输入后保存到系统钥匙串" : nil;
        field.clearButtonMode = UITextFieldViewModeWhileEditing; field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.secureTextEntry = secure; field.returnKeyType = UIReturnKeyDone;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        __strong typeof(weakSelf) self = weakSelf; if (!self || ![self validAccount]) return;
        NSString *value = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!value.length || value.length > limit) { DY778Toast([NSString stringWithFormat:@"请输入 1–%lu 个字符", (unsigned long)limit]); return; }
        if (secure) {
            NSError *error = nil;
            if (!DY778AIMessageSaveAPIKey(self.account,value,&error)) DY778Toast(@"钥匙串保存失败");
        } else {
            NSMutableDictionary *config = [self.config mutableCopy]; config[key] = value;
            if (!DY778AIMessageSaveConfig(self.account,config)) DY778Toast(@"接口地址需为 HTTPS，模型或说明过长");
        }
        [self refresh];
    }]];
    if (secure && DY778AIMessageAPIKey(self.account).length) {
        [alert addAction:[UIAlertAction actionWithTitle:@"删除已保存的 Key" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
            if (![weakSelf validAccount]) return;
            if (DY778AIMessageSaveAPIKey(weakSelf.account,@"",NULL)) [weakSelf refresh];
            else DY778Toast(@"删除 API Key 失败");
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES]; if (![self validAccount]) return;
    if (path.row == 1) [self editField:@"API Key" key:@"" secure:YES limit:4096];
    else if (path.row == 2) [self editField:@"OpenAI 兼容接口地址" key:@"endpoint" secure:NO limit:512];
    else if (path.row == 3) [self editField:@"模型名称" key:@"model" secure:NO limit:128];
    else if (path.row == 4) [self editField:@"回复风格" key:@"style" secure:NO limit:1000];
}
@end

UIViewController *DY778AIMessageSettingsController(void) {
    DY778AIMessageSettingsPage *page = [DY778AIMessageSettingsPage new]; page.account = DY778CurrentAccountID(); return page;
}

__attribute__((constructor)) static void DY778AIMessageRegisterSettings(void) {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    DKSettingsRegister(DKKeyAIMessageSettings, ^AWESettingItemModel *{
        return DKSettingsWithoutBackup(DKMakeAction(DKKeyAIMessageSettings, @"AI 私信自动回复", @"配置 AI 服务并管理自动回复",
            ^(__unused AWESettingItemModel *item, UIViewController *presenter) {
                if (!presenter) return;
                UIViewController *page = DY778AIMessageSettingsController();
                if (presenter.navigationController) [presenter.navigationController pushViewController:page animated:YES];
                else {
                    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
                    page.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleDone target:page action:@selector(dismissSettings)];
                    [presenter presentViewController:navigation animated:YES completion:nil];
                }
            }));
    });
}

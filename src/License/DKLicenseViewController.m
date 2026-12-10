#import "DKLicense.h"
#import "DKLicenseConfig.h"
#import <UIKit/UIKit.h>

@interface DKLicenseViewController : UITableViewController
@property(nonatomic, strong) UITextView *cardInput;
@property(nonatomic, strong) UIButton *activateButton;
@property(nonatomic, copy) NSString *feedback;
@property(nonatomic) BOOL pending;
@end
@implementation DKLicenseViewController
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"卡密激活";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleDone target:self action:@selector(close)];
    self.cardInput = [UITextView new]; self.cardInput.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
    self.cardInput.autocorrectionType = UITextAutocorrectionTypeNo; self.cardInput.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.cardInput.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor; self.cardInput.textContainerInset = UIEdgeInsetsMake(12, 12, 12, 12);
    self.cardInput.accessibilityLabel = @"输入卡密";
    self.activateButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.activateButton setTitle:@"验证并激活" forState:UIControlStateNormal];
    self.activateButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [self.activateButton addTarget:self action:@selector(activate) forControlEvents:UIControlEventTouchUpInside];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:DKLicenseChangedNotification object:nil];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)reload { [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 4 : section == 1 ? 2 : 1; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return @[@"Douyin Assistant", @"输入卡密", @"设备信息"][section]; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"激活或更换卡密后，请完全退出并重新打开抖音。授权将每 5 分钟在线复验，断网缓存最长 15 分钟。";
    if (section == 1) return self.feedback ?: @"卡密首次激活后开始计时。设备绑定数量由卡密套餐决定。";
    return [NSString stringWithFormat:@"设备码仅用于当前安装的授权绑定，不读取手机号或抖音账号。\n验证服务：%@", DK_LICENSE_SERVER_URL];
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)path { return path.section == 1 && path.row == 0 ? 100 : 54; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    if (path.section == 0) {
        NSDictionary *payload = DKLicenseCurrentPayload();
        if (path.row == 0) { cell.textLabel.text = @"授权状态"; cell.detailTextLabel.text = DKLicenseStatusText(); cell.detailTextLabel.textColor = DKLicenseIsAuthorized() ? UIColor.systemGreenColor : UIColor.secondaryLabelColor; }
        if (path.row == 1) { cell.textLabel.text = @"授权套餐"; cell.detailTextLabel.text = payload[@"plan"] ?: @"—"; }
        if (path.row == 2) {
            cell.textLabel.text = @"到期时间";
            if (![payload[@"status"] isEqual:@"active"]) cell.detailTextLabel.text = @"—";
            else if (![payload[@"expires_at"] doubleValue]) cell.detailTextLabel.text = @"永久有效";
            else { NSDateFormatter *format = [NSDateFormatter new]; format.dateFormat = @"yyyy-MM-dd HH:mm"; cell.detailTextLabel.text = [format stringFromDate:[NSDate dateWithTimeIntervalSince1970:[payload[@"expires_at"] doubleValue]]]; }
        }
        if (path.row == 3) { cell.textLabel.text = @"立即联网验证"; cell.textLabel.textColor = UIColor.systemBlueColor; cell.selectionStyle = UITableViewCellSelectionStyleDefault; }
    } else if (path.section == 1) {
        UIView *view = path.row == 0 ? self.cardInput : self.activateButton;
        view.frame = cell.contentView.bounds; view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [cell.contentView addSubview:view];
    } else {
        cell.textLabel.text = @"复制设备码"; cell.detailTextLabel.text = [DKLicenseDeviceCode() substringToIndex:MIN((NSUInteger)12, DKLicenseDeviceCode().length)];
        cell.selectionStyle = UITableViewCellSelectionStyleDefault; cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 2) { UIPasteboard.generalPasteboard.string = DKLicenseDeviceCode(); self.feedback = @"设备码已复制"; [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:1] withRowAnimation:0]; }
    if (path.section == 0 && path.row == 3) {
        __weak typeof(self) weakSelf = self;
        DKLicenseRefresh(^(BOOL success, NSString *message) { weakSelf.feedback = message; [weakSelf.tableView reloadData]; });
    }
}
- (void)activate {
    if (self.pending) return;
    NSString *card = [self.cardInput.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!card.length) { self.feedback = @"请先输入卡密"; [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:1] withRowAnimation:0]; return; }
    self.pending = YES; self.activateButton.enabled = NO; [self.cardInput resignFirstResponder];
    __weak typeof(self) weakSelf = self;
    DKLicenseActivate(card, ^(BOOL success, NSString *message) {
        __strong typeof(weakSelf) strongSelf = weakSelf; if (!strongSelf) return;
        strongSelf.pending = NO; strongSelf.activateButton.enabled = YES; strongSelf.feedback = message;
        if (success) strongSelf.cardInput.text = @"";
        [strongSelf.tableView reloadData];
    });
}
@end
void DKLicenseOpen(UIViewController *presenter) {
    if (!presenter || [presenter isKindOfClass:DKLicenseViewController.class]) return;
    if ([presenter isKindOfClass:UINavigationController.class] && [((UINavigationController *)presenter).topViewController isKindOfClass:DKLicenseViewController.class]) return;
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:[DKLicenseViewController new]];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    [presenter presentViewController:navigation animated:YES completion:nil];
}

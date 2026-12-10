#import "DKLicense.h"
#import <UIKit/UIKit.h>

static UIViewController *DKLicensePromptTopController(UIViewController *controller) {
    UIViewController *current = controller;
    while (current) {
        if (current.presentedViewController) current = current.presentedViewController;
        else if ([current isKindOfClass:UINavigationController.class]) current = ((UINavigationController *)current).visibleViewController;
        else if ([current isKindOfClass:UITabBarController.class]) current = ((UITabBarController *)current).selectedViewController;
        else break;
    }
    return current;
}

static void DKLicenseShowActivationResult(UIViewController *presenter, NSString *message, BOOL retry) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIViewController *host = DKLicensePromptTopController(presenter);
        if (!host || !host.viewIfLoaded.window) return;
        UIAlertController *result = [UIAlertController alertControllerWithTitle:retry ? @"验证失败" : @"授权状态" message:message preferredStyle:UIAlertControllerStyleAlert];
        if (retry) {
            [result addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
            [result addAction:[UIAlertAction actionWithTitle:@"重试" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    DKLicensePresentActivationPrompt(host);
                });
            }]];
        } else {
            [result addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        }
        [host presentViewController:result animated:YES completion:nil];
    });
}

void DKLicensePresentActivationPrompt(UIViewController *presenter) {
    if (!presenter || DKLicenseIsAuthorized()) return;
    UIViewController *host = DKLicensePromptTopController(presenter);
    if (!host || [host isKindOfClass:UIAlertController.class] || host.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"卡密验证" message:@"请输入卡密" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"请输入卡密";
        field.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.spellCheckingType = UITextSpellCheckingTypeNo;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.returnKeyType = UIReturnKeyDone;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"验证" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *card = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!card.length) {
            DKLicenseShowActivationResult(host, @"请输入卡密后再验证。", YES);
            return;
        }
        DKLicenseActivate(card, ^(BOOL success, NSString *message) {
            DKLicenseShowActivationResult(host, message ?: (success ? @"授权成功" : @"验证失败，请重试。"), !success);
        });
    }]];
    [host presentViewController:alert animated:YES completion:^{ [alert.textFields.firstObject becomeFirstResponder]; }];
}

@interface DKLicenseViewController : UITableViewController
@property(nonatomic, strong) UITextField *cardInput;
@property(nonatomic, strong) UIButton *activateButton;
@property(nonatomic, copy) NSString *feedback;
@property(nonatomic) BOOL pending;
@end
@implementation DKLicenseViewController
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"卡密与授权";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleDone target:self action:@selector(close)];
    self.tableView.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.cardInput = [UITextField new]; self.cardInput.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
    self.cardInput.borderStyle = UITextBorderStyleRoundedRect;
    self.cardInput.placeholder = @"输入卡密";
    self.cardInput.autocorrectionType = UITextAutocorrectionTypeNo; self.cardInput.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.cardInput.spellCheckingType = UITextSpellCheckingTypeNo;
    self.cardInput.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.cardInput.returnKeyType = UIReturnKeyDone;
    self.cardInput.accessibilityLabel = @"输入卡密";
    self.activateButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.activateButton setTitle:@"验证并激活" forState:UIControlStateNormal];
    self.activateButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [self.activateButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [self.activateButton setImage:[UIImage systemImageNamed:@"checkmark.shield.fill"] forState:UIControlStateNormal];
    self.activateButton.tintColor = UIColor.whiteColor;
    self.activateButton.backgroundColor = UIColor.systemBlueColor;
    self.activateButton.layer.cornerRadius = 10;
    [self.activateButton addTarget:self action:@selector(activate) forControlEvents:UIControlEventTouchUpInside];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:DKLicenseChangedNotification object:nil];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)reload { [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 4; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 4 : section == 1 ? 2 : 1; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return @[@"授权信息", @"卡密激活", @"设备信息", @"关于"][section]; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return nil;
    if (section == 1) return self.feedback ?: @"卡密首次激活后开始计时。设备绑定数量由卡密套餐决定。";
    if (section == 2) return self.feedback ?: @"机器码仅用于当前安装的授权绑定，不读取手机号或抖音账号。";
    return @"感谢使用";
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 1) return path.row == 0 ? 58 : 54;
    return 54;
}
- (void)setIcon:(NSString *)symbol color:(UIColor *)color forCell:(UITableViewCell *)cell {
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold];
    cell.imageView.image = [[UIImage systemImageNamed:symbol withConfiguration:configuration] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    cell.imageView.tintColor = color;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
    if (path.section == 0) {
        NSDictionary *payload = DKLicenseCurrentPayload();
        if (path.row == 0) { cell.textLabel.text = @"授权状态"; cell.detailTextLabel.text = DKLicenseStatusText(); cell.detailTextLabel.textColor = DKLicenseIsAuthorized() ? UIColor.systemGreenColor : UIColor.secondaryLabelColor; [self setIcon:DKLicenseIsAuthorized() ? @"checkmark.seal.fill" : @"exclamationmark.shield.fill" color:DKLicenseIsAuthorized() ? UIColor.systemGreenColor : UIColor.systemOrangeColor forCell:cell]; }
        if (path.row == 1) { cell.textLabel.text = @"授权套餐"; cell.detailTextLabel.text = payload[@"plan"] ?: @"—"; [self setIcon:@"ticket.fill" color:UIColor.systemPurpleColor forCell:cell]; }
        if (path.row == 2) {
            cell.textLabel.text = @"到期时间";
            if (![payload[@"status"] isEqual:@"active"]) cell.detailTextLabel.text = @"—";
            else if (![payload[@"expires_at"] doubleValue]) cell.detailTextLabel.text = @"永久有效";
            else { NSDateFormatter *format = [NSDateFormatter new]; format.dateFormat = @"yyyy-MM-dd HH:mm"; cell.detailTextLabel.text = [format stringFromDate:[NSDate dateWithTimeIntervalSince1970:[payload[@"expires_at"] doubleValue]]]; }
            [self setIcon:@"calendar" color:UIColor.systemOrangeColor forCell:cell];
        }
        if (path.row == 3) { cell.textLabel.text = @"立即联网验证"; cell.textLabel.textColor = UIColor.systemBlueColor; cell.selectionStyle = UITableViewCellSelectionStyleDefault; [self setIcon:@"arrow.clockwise.circle.fill" color:UIColor.systemBlueColor forCell:cell]; }
    } else if (path.section == 1) {
        UIView *view = path.row == 0 ? self.cardInput : self.activateButton;
        view.frame = CGRectInset(cell.contentView.bounds, 12, 6);
        view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [cell.contentView addSubview:view];
    } else {
        if (path.section == 2) {
            cell.textLabel.text = @"复制机器码"; cell.detailTextLabel.text = [DKLicenseDeviceCode() substringToIndex:MIN((NSUInteger)12, DKLicenseDeviceCode().length)];
            [self setIcon:@"doc.on.doc.fill" color:UIColor.systemTealColor forCell:cell];
            cell.selectionStyle = UITableViewCellSelectionStyleDefault; cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            cell.textLabel.text = @"作者"; cell.detailTextLabel.text = @"RITA";
            [self setIcon:@"person.crop.circle.fill" color:UIColor.systemIndigoColor forCell:cell];
        }
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 2) { UIPasteboard.generalPasteboard.string = DKLicenseDeviceCode(); self.feedback = @"机器码已复制"; [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:2] withRowAnimation:0]; }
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
    if (!DKLicenseIsAuthorized()) { DKLicensePresentActivationPrompt(presenter); return; }
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:[DKLicenseViewController new]];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    [presenter presentViewController:navigation animated:YES completion:nil];
}

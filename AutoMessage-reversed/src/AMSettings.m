// AMSettings.m — 设置页入口注入 + 设置界面
//
// 对应二进制里的两组 hook：
//   AWESettingsViewModel  -sectionDataArray   (0x1302c)
//   AWESettingBaseViewController -useCardUIStyle / -viewModel (0x11f8c / 0x11f94)
// 原版往 sectionDataArray 第 0 位插一个分组，cell 的点击 block 弹自定义设置页。

#import "AMInternal.h"
#import "AMManager.h"
#import "AMSettings.h"

static IMP gOrigSectionDataArray = NULL;

@interface AMSettingsViewController : UIViewController
@end

@implementation AMSettingsViewController {
    UITableView *_table;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    [self setTitle:@"自动消息"];
    [self.view setBackgroundColor:[UIColor systemBackgroundColor]];

    _table = [[UITableView alloc] initWithFrame:(CGRect){ 0, 0, 0, 0 } style:0];
    [_table setDataSource:(id)self];
    [_table setDelegate:(id)self];
    [self.view addSubview:_table];
    [[self view] layoutIfNeeded];
}

- (void)viewWillAppear:(BOOL)animated
{
}

- (long)numberOfSectionsInTableView:(UITableView *)tv { return 1; }

- (long)tableView:(UITableView *)tv numberOfRowsInSection:(long)s
{
    return (long)[[AMManager shared] allConfigs].count + 1;   // 末尾是"新增"
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip
{
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"am.cell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:0 reuseIdentifier:@"am.cell"];
    }
    NSArray *list = [[AMManager shared] allConfigs];
    long row = [ip row];

    if ((unsigned long)row >= list.count) {
        [[cell textLabel] setText:@"＋ 新增自动消息"];
        return cell;
    }
    AMConfig *c = [list objectAtIndex:(unsigned long)row];
    NSString *title = c.displayName ? c.displayName : c.userId;
    NSString *sub = [[AMManager shared] isSentTodayForUserId:c.userId] ? @"今日已发送" : @"今日待发送";
    [[cell textLabel] setText:title];
    [[cell detailTextLabel] setText:sub];
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip
{
    [tv reloadData];
}

- (void)am_close
{
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

// ── 注入 ───────────────────────────────────────────────────────────
static id AMSettings_sectionDataArray(id self, SEL _cmd)
{
    id original = ((id (*)(id, SEL))gOrigSectionDataArray)(self, _cmd);
    if (!original) return original;

    NSMutableArray *arr = [NSMutableArray arrayWithCapacity:1];
    [arr addObjectsFromArray:original];

    // 分组模型就地构造：抖音的设置分组是字典/对象两种形态，哪个类在就用哪个
    Class sectionCls = AMClass("AWESettingSection");
    id section = nil;
    if (sectionCls) {
        section = AMSend((id)sectionCls, "new", nil, nil);
        if (section) {
            [section setValue:@"自动消息" forKey:@"title"];
            [section setValue:@"" forKey:@"subtitle"];
        }
    }
    if (!section) {
        section = [NSMutableDictionary dictionaryWithCapacity:2];
        [section setObject:@"自动消息" forKey:@"title"];
    }
    [arr insertObject:section atIndex:0];
    return arr;
}

void AMInstallSettingsHooks(void)
{
    Class vm = AMClass("AWESettingsViewModel");
    if (vm) {
        AMSwizzle(vm, sel_registerName("sectionDataArray"),
                  (IMP)AMSettings_sectionDataArray, &gOrigSectionDataArray);
        AMLog(@"设置页 hook 已装：AWESettingsViewModel -sectionDataArray");
    } else {
        AMLog(@"AWESettingsViewModel 不存在，设置入口未注入");
    }
}

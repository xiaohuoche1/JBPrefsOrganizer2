#import "JBOSettingsController.h"
#import "JBOControls.h"
#import "JBOCore.h"

@interface JBOSettingsController () <UITableViewDataSource,UITableViewDelegate>
@property(nonatomic,strong) UITableView *jboTable;
@property(nonatomic) BOOL jboReloadScheduled;
@end
@implementation JBOSettingsController
- (void)loadView {
    self.jboTable=[[UITableView alloc] initWithFrame:UIScreen.mainScreen.bounds style:UITableViewStyleInsetGrouped];
    self.jboTable.dataSource=self; self.jboTable.delegate=self;
    self.jboTable.rowHeight=UITableViewAutomaticDimension;
    self.jboTable.estimatedRowHeight=56;
    self.jboTable.backgroundColor=UIColor.systemGroupedBackgroundColor;
    self.jboTable.tintColor=UIColor.systemIndigoColor;
    self.view=self.jboTable;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"季伯归类";
    self.navigationItem.largeTitleDisplayMode=UINavigationItemLargeTitleDisplayModeNever;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(jboControlsChanged:)
        name:JBOControlsDidChangeNotification object:JBOControls.sharedControls];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self jboRequestReload]; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)jboControlsChanged:(NSNotification *)note { [self jboRequestReload]; }
- (void)jboRequestReload {
    if (self.jboReloadScheduled) return;
    self.jboReloadScheduled=YES; __weak typeof(self) weakSelf=self;
    dispatch_async(dispatch_get_main_queue(),^{
        JBOSettingsController *host=weakSelf;
        if (!host) return;
        host.jboReloadScheduled=NO;
        [host.jboTable reloadData];
    });
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 4; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section==2 ? 2 : 1; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (section==1) return @"总开关";
    if (section==2) return @"分开关";
    return nil;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section==1) return @"关闭后恢复插件和应用的原生设置入口。分开关的选择会保留，此设置页始终可用。";
    if (section==2) return @"只归类已开启的项目；关闭某项后恢复该类原生入口。不删除收藏、排序、自定义名称或图标。返回设置首页后自动刷新。";
    if (section==3) return @"iOS 15.0–17.3.1 · 季伯腾";
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=[table dequeueReusableCellWithIdentifier:@"JBOControls"];
    if (!cell) cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"JBOControls"];
    cell.selectionStyle=UITableViewCellSelectionStyleNone;
    cell.accessoryView=nil; cell.accessoryType=UITableViewCellAccessoryNone;
    cell.textLabel.textColor=UIColor.labelColor;
    cell.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.adjustsFontForContentSizeCategory=YES; cell.textLabel.numberOfLines=0;
    cell.detailTextLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    cell.detailTextLabel.adjustsFontForContentSizeCategory=YES; cell.detailTextLabel.numberOfLines=0;
    cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;
    cell.imageView.image=nil; cell.textLabel.text=nil; cell.detailTextLabel.text=nil;
    cell.accessibilityLabel=nil; cell.accessibilityValue=nil;
    if (path.section==0) {
        cell.textLabel.text=@"季伯归类"; cell.detailTextLabel.text=@"让设置井然有序 · 2.0.6";
        UIImage *icon=[UIImage imageWithContentsOfFile:JBOJBPath(@"/Library/Application Support/JBOOrganizer/PackageIcon@3x.png")];
        if (icon) {
            UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(44,44)];
            icon=[renderer imageWithActions:^(UIGraphicsImageRendererContext *context) { [icon drawInRect:CGRectMake(0,0,44,44)]; }];
        }
        cell.imageView.image=icon ?: [UIImage systemImageNamed:@"square.grid.2x2.fill"];
        cell.imageView.layer.cornerRadius=10; cell.imageView.layer.cornerCurve=kCACornerCurveContinuous;
        cell.imageView.clipsToBounds=YES; return cell;
    }
    if (path.section==3) {
        cell.textLabel.text=@"版本"; cell.detailTextLabel.text=@"2.0.6"; return cell;
    }
    JBOControlKind kind=path.section==1 ? JBOControlMaster : (path.row==0 ? JBOControlPlugins : JBOControlApplications);
    NSString *label=kind==JBOControlMaster ? @"启用归类" : (kind==JBOControlPlugins ? @"插件归类" : @"应用归类");
    JBOControls *controls=JBOControls.sharedControls;
    cell.textLabel.text=label;
    if (kind!=JBOControlMaster && !controls.masterEnabled) {
        cell.detailTextLabel.text=@"总开关已关闭，保留此项选择";
        cell.textLabel.textColor=UIColor.secondaryLabelColor;
    }
    UISwitch *toggle=[UISwitch new]; toggle.tag=kind; toggle.on=[controls enabledForControl:kind];
    toggle.enabled=kind==JBOControlMaster || controls.masterEnabled;
    toggle.accessibilityLabel=label;
    toggle.accessibilityHint=kind==JBOControlMaster ? @"控制所有归类，不删除已有数据" : @"关闭后恢复此类原生设置入口";
    [toggle addTarget:self action:@selector(jboSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView=toggle; return cell;
}
- (void)jboSwitchChanged:(UISwitch *)toggle {
    JBOControls *controls=JBOControls.sharedControls;
    if (![controls setEnabled:toggle.isOn forControl:(JBOControlKind)toggle.tag]) {
        [toggle setOn:[controls enabledForControl:(JBOControlKind)toggle.tag] animated:YES];
        UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"未能保存"
            message:@"开关未改变，请检查存储空间或目录权限后重试。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
    [self jboRequestReload];
}
@end

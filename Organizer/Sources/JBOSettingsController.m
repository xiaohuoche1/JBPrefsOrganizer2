#import "JBOSettingsController.h"
#import "JBOControls.h"
#import "JBOCore.h"

// Corner radii are clamped to half of the short edge before reaching CoreGraphics;
// an oversized or negative radius asserts inside _CGHandleAssert on device.
static CGFloat JBOClampedRadius(CGFloat radius, CGSize size) {
    if (!isfinite(radius) || !isfinite(size.width) || !isfinite(size.height)) return 0;
    if (size.width <= 0 || size.height <= 0) return 0;
    CGFloat limit=MIN(size.width, size.height)/2.0;
    return MAX(0, MIN(radius, limit));
}

static UIColor *JBOGlassFill(BOOL dark) {
    return dark ? [UIColor colorWithWhite:1 alpha:0.07] : [UIColor colorWithWhite:1 alpha:0.62];
}

#pragma mark - backdrop

@interface JBOGlassBackdropView : UIView
@end

@implementation JBOGlassBackdropView {
    CAGradientLayer *_base;
    CAGradientLayer *_glow;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.userInteractionEnabled=NO;
        self.clipsToBounds=YES;
        _base=[CAGradientLayer layer];
        _base.startPoint=CGPointMake(0,0);
        _base.endPoint=CGPointMake(1,1);
        [self.layer addSublayer:_base];
        _glow=[CAGradientLayer layer];
        _glow.type=kCAGradientLayerRadial;
        _glow.startPoint=CGPointMake(0.5,0.5);
        _glow.endPoint=CGPointMake(1,1);
        [self.layer addSublayer:_glow];
        [self jboApplyColors];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _base.frame=self.bounds;
    CGFloat w=self.bounds.size.width, h=self.bounds.size.height;
    _glow.frame=CGRectMake(-w*0.35, -h*0.3, w*1.5, h*1.1);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (previous.userInterfaceStyle!=self.traitCollection.userInterfaceStyle) [self jboApplyColors];
}
- (void)jboApplyColors {
    BOOL dark=self.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark;
    _base.colors=dark
        ? @[(id)[UIColor colorWithRed:0.04 green:0.04 blue:0.09 alpha:1].CGColor,
            (id)[UIColor colorWithRed:0.09 green:0.07 blue:0.17 alpha:1].CGColor,
            (id)[UIColor colorWithRed:0.03 green:0.06 blue:0.11 alpha:1].CGColor]
        : @[(id)[UIColor colorWithRed:0.95 green:0.93 blue:1 alpha:1].CGColor,
            (id)[UIColor colorWithRed:0.91 green:0.95 blue:1 alpha:1].CGColor,
            (id)[UIColor colorWithRed:0.97 green:0.975 blue:1 alpha:1].CGColor];
    _base.locations=@[@0,@0.55,@1];
    _glow.colors=dark
        ? @[(id)[UIColor colorWithRed:0.45 green:0.30 blue:1 alpha:0.32].CGColor,(id)[UIColor clearColor].CGColor]
        : @[(id)[UIColor colorWithRed:0.55 green:0.45 blue:1 alpha:0.22].CGColor,(id)[UIColor clearColor].CGColor];
    _glow.locations=@[@0,@1];
}
@end

#pragma mark - glass card

typedef NS_ENUM(NSInteger, JBOGlassEdge) {
    JBOGlassEdgeSingle=0,
    JBOGlassEdgeTop,
    JBOGlassEdgeMiddle,
    JBOGlassEdgeBottom
};

@interface JBOGlassCardView : UIView
@property(nonatomic) JBOGlassEdge edge;
@end

@implementation JBOGlassCardView {
    CAGradientLayer *_sheen;
    CAShapeLayer *_stroke;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.layer.cornerCurve=kCACornerCurveContinuous;
        self.layer.masksToBounds=YES;
        _sheen=[CAGradientLayer layer];
        _sheen.startPoint=CGPointMake(0,0);
        _sheen.endPoint=CGPointMake(0.25,1);
        [self.layer addSublayer:_sheen];
        _stroke=[CAShapeLayer layer];
        _stroke.fillColor=UIColor.clearColor.CGColor;
        _stroke.lineWidth=1;
        [self.layer addSublayer:_stroke];
        [self jboApplyColors];
    }
    return self;
}
- (void)setEdge:(JBOGlassEdge)edge {
    _edge=edge;
    [self setNeedsLayout];
}
- (UIRectCorner)jboCorners {
    switch (self.edge) {
        case JBOGlassEdgeTop: return UIRectCornerTopLeft|UIRectCornerTopRight;
        case JBOGlassEdgeBottom: return UIRectCornerBottomLeft|UIRectCornerBottomRight;
        case JBOGlassEdgeMiddle: return 0;
        case JBOGlassEdgeSingle:
        default: return UIRectCornerAllCorners;
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat radius=JBOClampedRadius(22, self.bounds.size);
    self.layer.cornerRadius=radius;
    switch (self.edge) {
        case JBOGlassEdgeTop: self.layer.maskedCorners=kCALayerMinXMinYCorner|kCALayerMaxXMinYCorner; break;
        case JBOGlassEdgeBottom: self.layer.maskedCorners=kCALayerMinXMaxYCorner|kCALayerMaxXMaxYCorner; break;
        case JBOGlassEdgeMiddle: self.layer.maskedCorners=0; break;
        case JBOGlassEdgeSingle:
        default: self.layer.maskedCorners=kCALayerMinXMinYCorner|kCALayerMaxXMinYCorner|kCALayerMinXMaxYCorner|kCALayerMaxXMaxYCorner; break;
    }
    _sheen.frame=CGRectMake(0,0,self.bounds.size.width, MAX(0, self.bounds.size.height*0.6));
    CGRect strokeRect=CGRectInset(self.bounds, 0.5, 0.5);
    UIRectCorner corners=[self jboCorners];
    if (corners==0) {
        _stroke.path=[UIBezierPath bezierPathWithRect:strokeRect].CGPath;
    } else {
        _stroke.path=[UIBezierPath bezierPathWithRoundedRect:strokeRect byRoundingCorners:corners cornerRadii:CGSizeMake(radius, radius)].CGPath;
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (previous.userInterfaceStyle!=self.traitCollection.userInterfaceStyle) [self jboApplyColors];
}
- (void)jboApplyColors {
    BOOL dark=self.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark;
    self.backgroundColor=JBOGlassFill(dark);
    _sheen.colors=dark
        ? @[(id)[UIColor colorWithWhite:1 alpha:0.13].CGColor,(id)[UIColor clearColor].CGColor]
        : @[(id)[UIColor colorWithWhite:1 alpha:0.62].CGColor,(id)[UIColor clearColor].CGColor];
    _sheen.locations=@[@0,@1];
    _stroke.strokeColor=(dark ? [UIColor colorWithWhite:1 alpha:0.16] : [UIColor colorWithWhite:1 alpha:0.78]).CGColor;
}
@end

#pragma mark - cells

@interface JBOGlassCell : UITableViewCell
@property(nonatomic,strong) JBOGlassCardView *card;
@property(nonatomic,strong) UIImageView *iconView;
@property(nonatomic,strong) UILabel *titleLabel;
@property(nonatomic,strong) UILabel *subtitleLabel;
@property(nonatomic,strong) UILabel *pillLabel;
@property(nonatomic,strong) UIImageView *chevronView;
@property(nonatomic,strong) UIView *divider;
@end

@implementation JBOGlassCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self=[super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier])) {
        self.backgroundColor=UIColor.clearColor;
        self.contentView.backgroundColor=UIColor.clearColor;
        self.selectionStyle=UITableViewCellSelectionStyleNone;
        self.clipsToBounds=NO;
        _card=[[JBOGlassCardView alloc] initWithFrame:CGRectZero];
        [self.contentView addSubview:_card];
        _iconView=[[UIImageView alloc] initWithFrame:CGRectZero];
        _iconView.contentMode=UIViewContentModeScaleAspectFit;
        _iconView.layer.cornerCurve=kCACornerCurveContinuous;
        _iconView.clipsToBounds=YES;
        [_card addSubview:_iconView];
        _titleLabel=[[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        _titleLabel.adjustsFontForContentSizeCategory=YES;
        _titleLabel.textColor=UIColor.labelColor;
        _titleLabel.numberOfLines=1;
        [_card addSubview:_titleLabel];
        _subtitleLabel=[[UILabel alloc] initWithFrame:CGRectZero];
        _subtitleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        _subtitleLabel.adjustsFontForContentSizeCategory=YES;
        _subtitleLabel.textColor=UIColor.secondaryLabelColor;
        _subtitleLabel.numberOfLines=1;
        [_card addSubview:_subtitleLabel];
        _pillLabel=[[UILabel alloc] initWithFrame:CGRectZero];
        _pillLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
        _pillLabel.adjustsFontForContentSizeCategory=YES;
        _pillLabel.textColor=UIColor.secondaryLabelColor;
        _pillLabel.textAlignment=NSTextAlignmentCenter;
        _pillLabel.clipsToBounds=YES;
        _pillLabel.layer.cornerCurve=kCACornerCurveContinuous;
        _pillLabel.layer.borderWidth=1;
        [_card addSubview:_pillLabel];
        _chevronView=[[UIImageView alloc] initWithImage:nil];
        _chevronView.tintColor=UIColor.tertiaryLabelColor;
        _chevronView.contentMode=UIViewContentModeCenter;
        [_card addSubview:_chevronView];
        _divider=[[UIView alloc] initWithFrame:CGRectZero];
        _divider.backgroundColor=UIColor.separatorColor;
        [_card addSubview:_divider];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w=self.contentView.bounds.size.width;
    CGFloat h=self.contentView.bounds.size.height;
    _card.frame=CGRectMake(16, 0, MAX(0, w-32), h);
    CGFloat pad=16;
    CGFloat iconSide=MIN(38, MAX(0, h-26));
    _iconView.frame=CGRectMake(pad, (h-iconSide)/2.0, iconSide, iconSide);
    _iconView.layer.cornerRadius=JBOClampedRadius(iconSide*0.28, _iconView.bounds.size);
    CGFloat textX=pad;
    if (_iconView.image) {
        textX=CGRectGetMaxX(_iconView.frame)+12;
    } else {
        _iconView.frame=CGRectZero;
    }
    CGFloat right=pad;
    if (_chevronView.image) {
        _chevronView.frame=CGRectMake(CGRectGetMaxX(_card.bounds)-pad-8, (h-16)/2.0, 8, 16);
        right=40;
    } else {
        _chevronView.frame=CGRectZero;
    }
    if (_pillLabel.text.length) {
        CGSize pill=[_pillLabel sizeThatFits:CGSizeMake(180, h)];
        CGFloat pillH=MIN(24, MAX(0, h-20));
        _pillLabel.frame=CGRectMake(CGRectGetMaxX(_card.bounds)-pad-pill.width-16, (h-pillH)/2.0, pill.width+16, pillH);
        _pillLabel.layer.cornerRadius=JBOClampedRadius(pillH/2.0, _pillLabel.bounds.size);
        _pillLabel.layer.borderColor=[UIColor.separatorColor colorWithAlphaComponent:0.55].CGColor;
        right=MAX(right, 40);
    } else {
        _pillLabel.frame=CGRectZero;
    }
    CGFloat textW=MAX(0, CGRectGetMaxX(_card.bounds)-textX-pad-right);
    if (_subtitleLabel.text.length) {
        _titleLabel.frame=CGRectMake(textX, h/2.0-20, textW, 22);
        _subtitleLabel.frame=CGRectMake(textX, h/2.0+3, textW, 17);
    } else {
        _titleLabel.frame=CGRectMake(textX, 0, textW, h);
        _subtitleLabel.frame=CGRectZero;
    }
    _divider.frame=_divider.hidden ? CGRectZero : CGRectMake(textX, h-0.5, MAX(0, CGRectGetMaxX(_card.bounds)-textX-pad), 0.5);
}
@end

#pragma mark - controller

@interface JBOSettingsController () <UITableViewDataSource,UITableViewDelegate>
@property(nonatomic,strong) UITableView *jboTable;
@property(nonatomic) BOOL jboReloadScheduled;
- (void)jboShowSponsor;
- (void)jboCloseSponsor;
- (void)jboJoinQQGroup;
- (void)jboOpenAuthorRepo;
- (void)jboCopyLog;
@end

@implementation JBOSettingsController
- (void)loadView {
    self.jboTable=[[UITableView alloc] initWithFrame:UIScreen.mainScreen.bounds style:UITableViewStyleGrouped];
    self.jboTable.dataSource=self; self.jboTable.delegate=self;
    self.jboTable.rowHeight=UITableViewAutomaticDimension;
    self.jboTable.estimatedRowHeight=64;
    self.jboTable.backgroundColor=UIColor.clearColor;
    self.jboTable.separatorStyle=UITableViewCellSeparatorStyleNone;
    self.jboTable.tintColor=UIColor.systemIndigoColor;
    self.jboTable.showsVerticalScrollIndicator=NO;
    self.jboTable.contentInset=UIEdgeInsetsMake(4, 0, 24, 0);
    self.jboTable.backgroundView=[[JBOGlassBackdropView alloc] initWithFrame:UIScreen.mainScreen.bounds];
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
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 3; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section==1 ? 3 : (section==2 ? 6 : 1); }
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section==0) return 122;
    if (path.section==1) return 68;
    return 58;
}
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section { return section==0 ? 8 : 16; }
- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section { return [[UIView alloc] initWithFrame:CGRectZero]; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section==2) return @"iOS 15.0–17.3.1 · 季伯腾";
    return nil;
}
- (void)tableView:(UITableView *)table willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    UITableViewHeaderFooterView *footer=(UITableViewHeaderFooterView *)view;
    footer.textLabel.textColor=UIColor.secondaryLabelColor;
    footer.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
}
- (JBOGlassCell *)jboCellForTable:(UITableView *)table edge:(JBOGlassEdge)edge {
    NSString *identifier=[NSString stringWithFormat:@"JBOGlass%ld",(long)edge];
    JBOGlassCell *cell=[table dequeueReusableCellWithIdentifier:identifier];
    if (!cell) cell=[[JBOGlassCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    cell.card.edge=edge;
    cell.iconView.image=nil; cell.iconView.hidden=NO;
    cell.titleLabel.text=nil; cell.subtitleLabel.text=nil; cell.pillLabel.text=nil;
    cell.titleLabel.textColor=UIColor.labelColor;
    cell.chevronView.image=nil; cell.accessoryView=nil;
    cell.divider.hidden=YES;
    return cell;
}
- (UIImage *)jboAsset:(NSString *)name side:(CGFloat)side {
    NSString *file=[NSString stringWithFormat:@"/Library/Application Support/JBOOrganizer/%@",name];
    UIImage *image=[UIImage imageWithContentsOfFile:JBOJBPath(file)];
    if (!image) return nil;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side,side)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [image drawInRect:CGRectMake(0,0,side,side)];
    }];
}
- (BOOL)jboMasterOn { return [JBOControls.sharedControls enabledForControl:JBOControlMaster]; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section==0) {
        JBOGlassCell *cell=[self jboCellForTable:table edge:JBOGlassEdgeSingle];
        cell.titleLabel.text=@"季伯归类";
        cell.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleTitle2];
        cell.subtitleLabel.text=@"让设置井然有序 · 2.0.22";
        cell.iconView.image=[self jboAsset:@"PackageIcon@3x.png" side:52];
        cell.iconView.layer.cornerRadius=JBOClampedRadius(14, CGSizeMake(52,52));
        cell.pillLabel.text=[self jboMasterOn] ? @"运行中" : @"已关闭";
        cell.pillLabel.textColor=[self jboMasterOn] ? UIColor.systemGreenColor : UIColor.secondaryLabelColor;
        return cell;
    }
    if (path.section==2) {
        // 版本 / 赞助一下 / 加入 QQ 群 / 作者源 / 诊断
        JBOGlassEdge edge=path.row==0 ? JBOGlassEdgeTop : (path.row==5 ? JBOGlassEdgeBottom : JBOGlassEdgeMiddle);
        JBOGlassCell *cell=[self jboCellForTable:table edge:edge];
        cell.divider.hidden=path.row==5;
        cell.selectionStyle=UITableViewCellSelectionStyleDefault;
        if (path.row==0) {
            cell.titleLabel.text=@"版本";
            cell.subtitleLabel.text=nil;
            cell.pillLabel.text=@"2.0.22";
            cell.pillLabel.textColor=UIColor.secondaryLabelColor;
            cell.selectionStyle=UITableViewCellSelectionStyleNone;
            return cell;
        }
        if (path.row==5) {
            cell.titleLabel.text=@"复制诊断日志";
            cell.subtitleLabel.text=@"出问题时点这里，把日志发给我";
            cell.chevronView.image=[UIImage systemImageNamed:@"chevron.right"];
            return cell;
        }
        if (path.row==4) {
            NSDictionary *diag=JBODiagValues();
            cell.titleLabel.text=@"诊断";
            cell.subtitleLabel.text=[NSString stringWithFormat:@"设置进程启动 %ld 次 · 回前台 %ld 次 · 栈 %ld",
                (long)[diag[@"boots"] integerValue],(long)[diag[@"actives"] integerValue],(long)[diag[@"lastDepth"] integerValue]];
            cell.pillLabel.text=nil;
            cell.selectionStyle=UITableViewCellSelectionStyleNone;
            return cell;
        }
        cell.chevronView.image=[UIImage systemImageNamed:@"chevron.right"];
        if (path.row==1) {
            cell.titleLabel.text=@"赞助一下";
            cell.subtitleLabel.text=@"微信扫一扫，请我喝杯饮料";
        } else if (path.row==2) {
            cell.titleLabel.text=@"加入 QQ 群";
            cell.subtitleLabel.text=@"赞助与使用反馈都在群里";
        } else {
            cell.titleLabel.text=@"作者源";
            cell.subtitleLabel.text=@"xiaohuoche1.github.io/jibo-repo";
        }
        return cell;
    }
    JBOGlassEdge edge=path.row==0 ? JBOGlassEdgeTop : (path.row==2 ? JBOGlassEdgeBottom : JBOGlassEdgeMiddle);
    JBOGlassCell *cell=[self jboCellForTable:table edge:edge];
    JBOControlKind kind=path.row==0 ? JBOControlMaster : (path.row==1 ? JBOControlPlugins : JBOControlApplications);
    NSString *label=kind==JBOControlMaster ? @"启用归类" : (kind==JBOControlPlugins ? @"插件归类" : @"应用归类");
    JBOControls *controls=JBOControls.sharedControls;
    cell.titleLabel.text=label;
    cell.divider.hidden=path.row==2;
    if (kind==JBOControlMaster) {
        cell.iconView.image=[self jboAsset:@"PackageIcon@3x.png" side:36];
        cell.subtitleLabel.text=controls.masterEnabled ? @"关闭后恢复原生设置入口" : @"已关闭，分项状态保留";
    } else if (kind==JBOControlPlugins) {
        cell.iconView.image=[self jboAsset:@"Plugins@3x.png" side:36];
        cell.subtitleLabel.text=controls.masterEnabled ? @"插件设置入口的归类" : @"总开关已关闭，保留此项选择";
    } else {
        cell.iconView.image=[self jboAsset:@"Apps@3x.png" side:36];
        cell.subtitleLabel.text=controls.masterEnabled ? @"用户应用设置入口的归类" : @"总开关已关闭，保留此项选择";
    }
    if (kind!=JBOControlMaster && !controls.masterEnabled) cell.titleLabel.textColor=UIColor.secondaryLabelColor;
    UISwitch *toggle=[UISwitch new]; toggle.tag=kind; toggle.on=[controls enabledForControl:kind];
    toggle.enabled=kind==JBOControlMaster || controls.masterEnabled;
    toggle.accessibilityLabel=label;
    toggle.accessibilityHint=kind==JBOControlMaster ? @"控制所有归类，不删除已有数据" : @"关闭后恢复此类原生设置入口";
    [toggle addTarget:self action:@selector(jboSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView=toggle; return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section!=2) return;
    if (path.row==1) [self jboShowSponsor];
    else if (path.row==2) [self jboJoinQQGroup];
    else if (path.row==3) [self jboOpenAuthorRepo];
    else if (path.row==5) [self jboCopyLog];
}
- (void)jboCopyLog {
    UIPasteboard.generalPasteboard.string=JBOLogText();
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"日志已复制"
        message:@"粘贴到聊天里发我即可。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
#pragma mark - support
- (void)jboOpenURLString:(NSString *)string fallback:(NSString *)fallback {
    NSURL *url=[NSURL URLWithString:string];
    if (!url) return;
    [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL opened) {
        if (opened) return;
        NSURL *other=fallback.length ? [NSURL URLWithString:fallback] : nil;
        if (other) [UIApplication.sharedApplication openURL:other options:@{} completionHandler:nil];
    }];
}
- (void)jboJoinQQGroup {
    // Group card deep link first; the web page is only a fallback.
    [self jboOpenURLString:@"mqqapi://card/show_pslcard?src_type=internal&version=1&uin=934601686&card_type=group&source=qrcode"
                  fallback:@"https://qun.qq.com/"];
}
- (void)jboOpenAuthorRepo {
    [self jboOpenURLString:@"sileo://source/https://xiaohuoche1.github.io/jibo-repo/"
                  fallback:@"https://xiaohuoche1.github.io/jibo-repo/"];
}
- (void)jboShowSponsor {
    UIViewController *host=[UIViewController new];
    host.modalPresentationStyle=UIModalPresentationOverFullScreen;
    host.modalTransitionStyle=UIModalTransitionStyleCrossDissolve;
    host.view.backgroundColor=[UIColor colorWithWhite:0 alpha:0.55];
    UIControl *backdrop=[[UIControl alloc] initWithFrame:host.view.bounds];
    backdrop.backgroundColor=UIColor.clearColor;
    backdrop.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [backdrop addTarget:self action:@selector(jboCloseSponsor) forControlEvents:UIControlEventTouchUpInside];
    [host.view addSubview:backdrop];
    UIView *card=[UIView new];
    card.backgroundColor=UIColor.secondarySystemBackgroundColor;
    card.layer.cornerRadius=JBOClampedRadius(18,CGSizeMake(300,320));
    card.layer.masksToBounds=YES;
    card.translatesAutoresizingMaskIntoConstraints=NO;
    [host.view addSubview:card];
    UILabel *title=[UILabel new];
    title.text=@"赞助一下（喝杯饮料）";
    title.font=[UIFont boldSystemFontOfSize:17];
    title.textAlignment=NSTextAlignmentCenter;
    title.translatesAutoresizingMaskIntoConstraints=NO;
    [card addSubview:title];
    UIImage *code=[UIImage imageWithContentsOfFile:JBOJBPath(@"/Library/Application Support/JBOOrganizer/SponsorQR.png")];
    UIImageView *qr=[[UIImageView alloc] initWithImage:code];
    qr.contentMode=UIViewContentModeScaleAspectFit;
    qr.layer.cornerRadius=JBOClampedRadius(8,CGSizeMake(200,213));
    qr.layer.masksToBounds=YES;
    qr.translatesAutoresizingMaskIntoConstraints=NO;
    [card addSubview:qr];
    UILabel *hint=[UILabel new];
    hint.text=code ? @"微信扫一扫上面的二维码即可赞助，也可以截图后从相册选图付款"
                   : @"收款码未安装，请重装插件后再试";
    hint.font=[UIFont systemFontOfSize:13];
    hint.textColor=UIColor.secondaryLabelColor;
    hint.textAlignment=NSTextAlignmentCenter;
    hint.numberOfLines=0;
    hint.translatesAutoresizingMaskIntoConstraints=NO;
    [card addSubview:hint];
    UIButton *close=[UIButton buttonWithType:UIButtonTypeSystem];
    [close setTitle:@"关闭" forState:UIControlStateNormal];
    close.titleLabel.font=[UIFont systemFontOfSize:15];
    [close addTarget:self action:@selector(jboCloseSponsor) forControlEvents:UIControlEventTouchUpInside];
    close.translatesAutoresizingMaskIntoConstraints=NO;
    [card addSubview:close];
    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:host.view.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:host.view.centerYAnchor],
        [card.widthAnchor constraintEqualToConstant:300.0],
        [title.topAnchor constraintEqualToAnchor:card.topAnchor constant:16.0],
        [title.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16.0],
        [title.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16.0],
        [qr.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:12.0],
        [qr.centerXAnchor constraintEqualToAnchor:card.centerXAnchor],
        [qr.widthAnchor constraintEqualToConstant:200.0],
        [qr.heightAnchor constraintEqualToConstant:213.0],
        [hint.topAnchor constraintEqualToAnchor:qr.bottomAnchor constant:10.0],
        [hint.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20.0],
        [hint.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20.0],
        [close.topAnchor constraintEqualToAnchor:hint.bottomAnchor constant:6.0],
        [close.centerXAnchor constraintEqualToAnchor:card.centerXAnchor],
        [close.heightAnchor constraintEqualToConstant:40.0],
        [close.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-10.0],
    ]];
    [self presentViewController:host animated:YES completion:nil];
}
- (void)jboCloseSponsor {
    [self dismissViewControllerAnimated:YES completion:nil];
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

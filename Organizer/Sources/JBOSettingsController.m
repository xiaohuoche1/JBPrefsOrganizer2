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
@property(nonatomic) CGFloat iconSide;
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
    CGFloat preferred=self.iconSide > 0 ? self.iconSide : 38;
    CGFloat iconSide=MIN(preferred, MAX(0, h-24));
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
    CGFloat titleH=ceil(_titleLabel.font.lineHeight);
    CGFloat subH=ceil(_subtitleLabel.font.lineHeight);
    if (_subtitleLabel.text.length) {
        CGFloat block=titleH+2+subH;
        CGFloat top=MAX(0, (h-block)/2.0);
        _titleLabel.frame=CGRectMake(textX, top, textW, titleH);
        _subtitleLabel.frame=CGRectMake(textX, top+titleH+2, textW, subH);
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
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section==1 ? 3 : 1; }
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    UIFont *body=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    UIFont *foot=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    if (path.section==0) {
        UIFont *title=[UIFont preferredFontForTextStyle:UIFontTextStyleTitle2];
        CGFloat text=ceil(title.lineHeight)+2+ceil(foot.lineHeight)+32;
        return MAX(122, MAX(text, 52+40));
    }
    if (path.section==1) return MAX(68, ceil(body.lineHeight)+ceil(foot.lineHeight)+26);
    return MAX(58, ceil(body.lineHeight)+30);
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
    cell.iconSide=0;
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
        cell.subtitleLabel.text=@"让设置井然有序 · 2.0.15";
        cell.iconView.image=[self jboAsset:@"PackageIcon@3x.png" side:52];
        cell.iconView.layer.cornerRadius=JBOClampedRadius(14, CGSizeMake(52,52));
        cell.iconSide=52;
        cell.pillLabel.text=[self jboMasterOn] ? @"运行中" : @"已关闭";
        cell.pillLabel.textColor=[self jboMasterOn] ? UIColor.systemGreenColor : UIColor.secondaryLabelColor;
        return cell;
    }
    if (path.section==2) {
        JBOGlassCell *cell=[self jboCellForTable:table edge:JBOGlassEdgeSingle];
        cell.titleLabel.text=@"版本";
        cell.subtitleLabel.text=nil;
        cell.pillLabel.text=@"2.0.15";
        cell.pillLabel.textColor=UIColor.secondaryLabelColor;
        cell.chevronView.image=[UIImage systemImageNamed:@"chevron.right"];
        cell.selectionStyle=UITableViewCellSelectionStyleDefault;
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
        cell.iconSide=36;
        cell.subtitleLabel.text=controls.masterEnabled ? @"关闭后恢复原生设置入口" : @"已关闭，分项状态保留";
    } else if (kind==JBOControlPlugins) {
        cell.iconView.image=[self jboAsset:@"Plugins@3x.png" side:36];
        cell.iconSide=36;
        cell.subtitleLabel.text=controls.masterEnabled ? @"插件设置入口的归类" : @"总开关已关闭，保留此项选择";
    } else {
        cell.iconView.image=[self jboAsset:@"Apps@3x.png" side:36];
        cell.iconSide=36;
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
    NSURL *url=[NSURL URLWithString:@"https://github.com/xiaohuoche1/JBPrefsOrganizer2/releases"];
    if (url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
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

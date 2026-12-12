#import "JBOCore.h"
#import "JBOListController.h"
#import <objc/runtime.h>

// A real tableHeaderView, NOT an injected specifier/section. Settings' asynchronous
// providers retain every original row, index and count (including batch updates).
@interface JBOHeader : UIView
@property(nonatomic, strong) UIView *originalHeader;
@property(nonatomic, strong) UIControl *button;
@property(nonatomic, strong) UILabel *titleLabel;
@property(nonatomic, strong) UILabel *subtitleLabel;
@property(nonatomic, strong) UIImageView *iconView;
@property(nonatomic, strong) UIImageView *chevron;
@property(nonatomic) BOOL layingOut;
- (instancetype)initWithOriginal:(UIView *)original target:(id)target;
- (CGFloat)desiredHeight;
@end
@implementation JBOHeader
- (instancetype)initWithOriginal:(UIView *)original target:(id)target {
    if ((self=[super initWithFrame:CGRectMake(0,0,390,96)])) {
        self.backgroundColor=UIColor.clearColor; self.originalHeader=original;
        self.button=[UIControl new]; self.button.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;
        self.button.layer.cornerRadius=12; self.button.clipsToBounds=YES;
        [self.button addTarget:target action:NSSelectorFromString(@"jboOpenOrganizer") forControlEvents:UIControlEventTouchUpInside];
        self.button.isAccessibilityElement=YES; self.button.accessibilityLabel=@"插件归类";
        self.button.accessibilityHint=@"打开常用收藏、插件排序及名称图标编辑"; self.button.accessibilityTraits=UIAccessibilityTraitButton;
        self.titleLabel=[UILabel new]; self.titleLabel.text=@"插件归类"; self.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; self.titleLabel.adjustsFontForContentSizeCategory=YES;
        self.subtitleLabel=[UILabel new]; self.subtitleLabel.text=@"常用收藏 · 拖动排序 · 名称与图标"; self.subtitleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]; self.subtitleLabel.textColor=UIColor.secondaryLabelColor;
        self.iconView=[[UIImageView alloc] initWithImage:[UIImage imageWithContentsOfFile:JBOJBPath(@"/Library/Application Support/JBOOrganizer/icon@3x.png")]];
        if (!self.iconView.image) self.iconView.image=[UIImage systemImageNamed:@"square.grid.2x2.fill"];
        self.iconView.contentMode=UIViewContentModeScaleAspectFit; self.iconView.layer.cornerRadius=7; self.iconView.clipsToBounds=YES;
        self.chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.forward"]]; self.chevron.tintColor=UIColor.tertiaryLabelColor; self.chevron.contentMode=UIViewContentModeScaleAspectFit;
        for (UIView *v in @[self.iconView,self.titleLabel,self.subtitleLabel,self.chevron]) { v.userInteractionEnabled=NO; [self.button addSubview:v]; }
        [self addSubview:self.button]; if (original) [self addSubview:original];
    }
    return self;
}
- (CGFloat)desiredHeight { return MAX(76,self.titleLabel.font.lineHeight+49)+16+(self.originalHeader ? self.originalHeader.frame.size.height : 0); }
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat w=self.bounds.size.width,cardH=MAX(76,self.titleLabel.font.lineHeight+49);
    self.button.frame=CGRectMake(16,8,MAX(0,w-32),cardH);
    CGFloat bw=self.button.bounds.size.width;
    self.iconView.frame=CGRectMake(14,(cardH-32)/2,32,32);
    self.titleLabel.frame=CGRectMake(59,14,MAX(0,bw-94),self.titleLabel.font.lineHeight+3);
    self.subtitleLabel.frame=CGRectMake(59,19+self.titleLabel.font.lineHeight,MAX(0,bw-94),22);
    self.chevron.frame=CGRectMake(bw-28,(cardH-16)/2,9,16);
    if (self.originalHeader) { CGRect f=self.originalHeader.frame; f.origin=CGPointMake(0,cardH+16); f.size.width=w; self.originalHeader.frame=f; }
}
@end

static UITableView *JBORootTable(PSListController *root) {
    if ([root respondsToSelector:@selector(table)]) { id t=root.table; if ([t isKindOfClass:UITableView.class]) return t; }
    if ([root respondsToSelector:@selector(tableView)]) { id t=root.tableView; if ([t isKindOfClass:UITableView.class]) return t; }
    if ([root.view isKindOfClass:UITableView.class]) return (UITableView *)root.view;
    return nil;
}
static void JBOInstallHeader(PSListController *root) {
    if (!NSThread.isMainThread || !root.isViewLoaded) return;
    UITableView *table=JBORootTable(root); if (!table) return;
    JBOHeader *header=[table.tableHeaderView isKindOfClass:JBOHeader.class] ? (JBOHeader *)table.tableHeaderView : nil;
    if (!header) header=[[JBOHeader alloc] initWithOriginal:table.tableHeaderView target:root];
    if (header.layingOut) return; header.layingOut=YES;
    CGFloat height=[header desiredHeight];
    if (table.tableHeaderView!=header || fabs(header.frame.size.height-height)>0.5 || fabs(header.frame.size.width-table.bounds.size.width)>0.5) {
        header.frame=CGRectMake(0,0,table.bounds.size.width,height); table.tableHeaderView=header;
    }
    [header setNeedsLayout]; header.layingOut=NO;
}

static BOOL JBOConcealsRootRow(PSListController *root, NSIndexPath *path) {
    if (!path) return NO;
    return [[JBOCatalog sharedCatalog] isConcealedSpecifier:[root specifierAtIndexPath:path]];
}
static BOOL JBOConcealsRootSection(PSListController *root, UITableView *table, NSInteger section) {
    NSInteger rows=[table numberOfRowsInSection:section];
    if (rows<1) return NO;
    for (NSInteger row=0; row<rows; row++)
        if (!JBOConcealsRootRow(root,[NSIndexPath indexPathForRow:row inSection:section])) return NO;
    return YES;
}

%group JBONativeIdentity
%hook PSListController
- (NSArray *)specifiersFromEntry:(NSDictionary *)entry sourcePreferenceLoaderBundlePath:(NSString *)source title:(NSString *)title {
    NSArray *native=%orig;
    Class rootClass=NSClassFromString(@"PSUIPrefsListController");
    if (rootClass && [self isKindOfClass:rootClass] && NSThread.isMainThread)
        return [[JBOCatalog sharedCatalog] captureNativeSpecifiers:native entry:entry sourcePath:source title:title owner:(PSListController *)self];
    return native;
}
%end
%end

%group JBOSettingsRoot
%hook PSUIPrefsListController
- (NSMutableArray *)specifiers {
    NSMutableArray *specs=%orig;
    // No removal, insertion, sorting, setter or reload of the root specifiers here.
    if (NSThread.isMainThread) [[JBOCatalog sharedCatalog] receiveRootSpecifiers:specs owner:(PSListController *)self];
    return specs;
}
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    if (JBOConcealsRootRow((PSListController *)self,path)) return 0;
    return %orig;
}
- (CGFloat)tableView:(UITableView *)table estimatedHeightForRowAtIndexPath:(NSIndexPath *)path {
    if (JBOConcealsRootRow((PSListController *)self,path)) return 0;
    return %orig;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=%orig;
    BOOL concealed=JBOConcealsRootRow((PSListController *)self,path);
    cell.hidden=concealed; cell.accessibilityElementsHidden=concealed;
    return cell;
}
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    if (JBOConcealsRootSection((PSListController *)self,table,section)) return CGFLOAT_MIN;
    return %orig;
}
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    if (JBOConcealsRootSection((PSListController *)self,table,section)) return CGFLOAT_MIN;
    return %orig;
}
- (void)viewDidLoad { %orig; JBOInstallHeader((PSListController *)self); }
- (void)viewWillAppear:(BOOL)animated { %orig; JBOInstallHeader((PSListController *)self); }
- (void)viewDidAppear:(BOOL)animated { %orig; [[JBOCatalog sharedCatalog] receiveRootSpecifiers:[(PSListController *)self specifiers] owner:(PSListController *)self]; JBOInstallHeader((PSListController *)self); }
- (void)viewDidLayoutSubviews { %orig; JBOInstallHeader((PSListController *)self); }
%new
- (void)jboOpenOrganizer {
    PSListController *root=(PSListController *)self;
    [[JBOCatalog sharedCatalog] receiveRootSpecifiers:[root specifiers] owner:root];
    JBOListController *controller=[JBOListController new];
    controller.parentController=root; controller.rootController=root.rootController;
    [root showController:controller];
}
%end
%end
%ctor {
    @autoreleasepool {
        NSOperatingSystemVersion v=NSProcessInfo.processInfo.operatingSystemVersion;
        BOOL supported=(v.majorVersion==15 || v.majorVersion==16 || (v.majorVersion==17 && (v.minorVersion<3 || (v.minorVersion==3 && v.patchVersion<=1))));
        Class root=NSClassFromString(@"PSUIPrefsListController");
        if (supported && root && [root isSubclassOfClass:PSListController.class]) {
            if (class_getInstanceMethod(PSListController.class,NSSelectorFromString(@"specifiersFromEntry:sourcePreferenceLoaderBundlePath:title:"))) { %init(JBONativeIdentity); }
            %init(JBOSettingsRoot);
        }
    }
}

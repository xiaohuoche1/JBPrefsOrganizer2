#import "JBOCore.h"
#import "JBOListController.h"
#import <objc/runtime.h>
#import "JBOLayout.h"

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
- (CGFloat)desiredHeightForWidth:(CGFloat)width;
- (JBOEntryLayout)entryLayoutForWidth:(CGFloat)width;
- (void)refreshFonts;
- (void)refreshAppearance;
@end
@implementation JBOHeader
- (instancetype)initWithOriginal:(UIView *)original target:(id)target {
    if ((self=[super initWithFrame:CGRectMake(0,0,390,104)])) {
        self.backgroundColor=UIColor.clearColor; self.originalHeader=original;
        self.button=[UIControl new]; self.button.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;
        self.button.layer.cornerRadius=18; self.button.layer.cornerCurve=kCACornerCurveContinuous;
        self.button.clipsToBounds=YES;
        [self.button addTarget:target action:NSSelectorFromString(@"jboOpenOrganizer") forControlEvents:UIControlEventTouchUpInside];
        [self.button addTarget:self action:@selector(pressBegan) forControlEvents:UIControlEventTouchDown|UIControlEventTouchDragEnter];
        [self.button addTarget:self action:@selector(pressEnded) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel|UIControlEventTouchDragExit];
        self.button.isAccessibilityElement=YES; self.button.accessibilityLabel=@"插件归类";
        self.button.accessibilityHint=@"打开常用收藏、插件排序及名称图标编辑"; self.button.accessibilityTraits=UIAccessibilityTraitButton;
        self.titleLabel=[UILabel new]; self.titleLabel.text=@"插件归类";
        self.titleLabel.adjustsFontForContentSizeCategory=YES; self.titleLabel.numberOfLines=0;
        self.titleLabel.textColor=UIColor.labelColor; self.titleLabel.textAlignment=NSTextAlignmentNatural;
        self.subtitleLabel=[UILabel new]; self.subtitleLabel.text=@"收藏、排序，让设置井然有序";
        self.subtitleLabel.adjustsFontForContentSizeCategory=YES; self.subtitleLabel.numberOfLines=0;
        self.subtitleLabel.textColor=UIColor.secondaryLabelColor; self.subtitleLabel.textAlignment=NSTextAlignmentNatural;
        self.iconView=[[UIImageView alloc] initWithImage:[UIImage imageWithContentsOfFile:JBOJBPath(@"/Library/Application Support/JBOOrganizer/icon@3x.png")]];
        if (!self.iconView.image) self.iconView.image=[UIImage systemImageNamed:@"square.grid.2x2.fill"];
        self.iconView.tintColor=UIColor.systemIndigoColor;
        self.iconView.contentMode=UIViewContentModeScaleAspectFit; self.iconView.layer.cornerRadius=10;
        self.iconView.layer.cornerCurve=kCACornerCurveContinuous; self.iconView.clipsToBounds=YES;
        self.chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.forward"]]; self.chevron.tintColor=UIColor.tertiaryLabelColor; self.chevron.contentMode=UIViewContentModeScaleAspectFit;
        for (UIView *v in @[self.iconView,self.titleLabel,self.subtitleLabel,self.chevron]) { v.userInteractionEnabled=NO; v.isAccessibilityElement=NO; [self.button addSubview:v]; }
        [self refreshFonts]; [self refreshAppearance];
        [self addSubview:self.button]; if (original) [self addSubview:original];
    }
    return self;
}
- (void)refreshAppearance {
    JBOStore *store=[JBOStore sharedStore];
    NSString *name=store.entryDisplayName;
    if (![self.titleLabel.text isEqualToString:name]) self.titleLabel.text=name;
    self.button.accessibilityLabel=name;
    UIImage *image=store.entryIcon;
    if (self.iconView.image!=image) self.iconView.image=image;
    self.iconView.hidden=store.entryIconHidden;
}
- (void)refreshFonts {
    self.titleLabel.font=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline]
        scaledFontForFont:[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]
        compatibleWithTraitCollection:self.traitCollection];
    self.subtitleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline compatibleWithTraitCollection:self.traitCollection];
}
- (void)pressBegan { self.button.backgroundColor=UIColor.tertiarySystemGroupedBackgroundColor; }
- (void)pressEnded { self.button.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor; }
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (![previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) [self refreshFonts];
    [self setNeedsLayout];
}
- (JBOEntryLayout)entryLayoutForWidth:(CGFloat)width {
    JBOEntryLayout layout=JBOEntryLayoutMake(width,self.safeAreaInsets.left,self.safeAreaInsets.right,1,1,
        self.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft,self.iconView.hidden);
    CGFloat titleHeight=[self.titleLabel sizeThatFits:CGSizeMake(layout.textWidth,CGFLOAT_MAX)].height;
    CGFloat subtitleHeight=[self.subtitleLabel sizeThatFits:CGSizeMake(layout.textWidth,CGFLOAT_MAX)].height;
    return JBOEntryLayoutMake(width,self.safeAreaInsets.left,self.safeAreaInsets.right,titleHeight,subtitleHeight,
        self.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft,self.iconView.hidden);
}
- (CGFloat)desiredHeightForWidth:(CGFloat)width {
    JBOEntryLayout layout=[self entryLayoutForWidth:width];
    return layout.height+24+(self.originalHeader ? self.originalHeader.frame.size.height : 0);
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat w=self.bounds.size.width;
    JBOEntryLayout layout=[self entryLayoutForWidth:w];
    self.button.frame=CGRectMake(layout.x,8,layout.width,layout.height);
    self.iconView.frame=CGRectMake(layout.iconX,layout.iconY,40,40);
    self.titleLabel.frame=CGRectMake(layout.textX,layout.textY,layout.textWidth,layout.titleHeight);
    self.subtitleLabel.frame=CGRectMake(layout.textX,layout.subtitleY,layout.textWidth,layout.subtitleHeight);
    self.chevron.frame=CGRectMake(layout.chevronX,layout.chevronY,9,16);
    if (self.originalHeader) { CGRect f=self.originalHeader.frame; f.origin=CGPointMake(0,layout.height+24); f.size.width=w; self.originalHeader.frame=f; }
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
    UITableView *table=JBORootTable(root); if (!table || table.bounds.size.width<1) return;
    JBOHeader *header=[table.tableHeaderView isKindOfClass:JBOHeader.class] ? (JBOHeader *)table.tableHeaderView : nil;
    if (!header) header=[[JBOHeader alloc] initWithOriginal:table.tableHeaderView target:root];
    if (header.layingOut) return; header.layingOut=YES;
    [header refreshAppearance];
    CGFloat height=[header desiredHeightForWidth:table.bounds.size.width];
    if (table.tableHeaderView!=header || fabs(header.frame.size.height-height)>0.5 || fabs(header.frame.size.width-table.bounds.size.width)>0.5) {
        header.frame=CGRectMake(0,0,table.bounds.size.width,height); table.tableHeaderView=header;
    }
    [header setNeedsLayout]; header.layingOut=NO;
}

static BOOL JBOConcealsRootRow(PSListController *root, NSIndexPath *path) {
    if (!path) return NO;
    return [[JBOCatalog sharedCatalog] isConcealedSpecifier:[root specifierAtIndexPath:path]];
}
// Never query UITableView row counts or section geometry from layout delegates.
// test2 did so while computing header heights and re-entered UIKit indefinitely.
// Keep native section spacing; only individual captured plugin rows are hidden.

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

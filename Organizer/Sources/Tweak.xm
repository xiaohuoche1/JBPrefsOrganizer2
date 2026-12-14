#import "JBOCore.h"
#import "JBOListController.h"
#import <objc/runtime.h>
#import "JBOLayout.h"
#import "JBOPlacement.h"

// A custom view returned as the native account/profile section footer; it does not add rows.
@interface JBOHeader : UIView
@property(nonatomic, strong) UIControl *button;
@property(nonatomic, strong) UILabel *titleLabel;
@property(nonatomic) UIEdgeInsets entryInsets;
@property(nonatomic) CGFloat tableWidth;
@property(nonatomic, strong) UIImageView *iconView;
@property(nonatomic, strong) UIImageView *chevron;
- (instancetype)initWithTarget:(id)target;
- (CGFloat)desiredHeightForWidth:(CGFloat)width;
- (JBOEntryLayout)entryLayoutForWidth:(CGFloat)width;
- (void)refreshFonts;
- (void)refreshAppearance;
@end
@implementation JBOHeader
- (instancetype)initWithTarget:(id)target {
    if ((self=[super initWithFrame:CGRectMake(0,0,390,80)])) {
        self.backgroundColor=UIColor.clearColor;
        self.button=[UIControl new]; self.button.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;
        self.button.layer.cornerRadius=10; self.button.layer.cornerCurve=kCACornerCurveContinuous;
        self.button.clipsToBounds=YES;
        [self.button addTarget:target action:NSSelectorFromString(@"jboOpenOrganizer") forControlEvents:UIControlEventTouchUpInside];
        [self.button addTarget:self action:@selector(pressBegan) forControlEvents:UIControlEventTouchDown|UIControlEventTouchDragEnter];
        [self.button addTarget:self action:@selector(pressEnded) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel|UIControlEventTouchDragExit];
        self.button.isAccessibilityElement=YES; self.button.accessibilityLabel=@"插件归类";
        self.button.accessibilityHint=@"打开插件收藏、排序与名称图标管理"; self.button.accessibilityTraits=UIAccessibilityTraitButton;
        self.titleLabel=[UILabel new]; self.titleLabel.text=@"插件归类";
        self.titleLabel.adjustsFontForContentSizeCategory=YES; self.titleLabel.numberOfLines=0;
        self.titleLabel.textColor=UIColor.labelColor; self.titleLabel.textAlignment=NSTextAlignmentNatural;
        self.iconView=[[UIImageView alloc] initWithImage:[UIImage imageWithContentsOfFile:JBOJBPath(@"/Library/Application Support/JBOOrganizer/icon@3x.png")]];
        if (!self.iconView.image) self.iconView.image=[UIImage systemImageNamed:@"square.grid.2x2.fill"];
        self.iconView.tintColor=UIColor.systemIndigoColor;
        self.iconView.contentMode=UIViewContentModeScaleAspectFit; self.iconView.layer.cornerRadius=6.5;
        self.iconView.layer.cornerCurve=kCACornerCurveContinuous; self.iconView.clipsToBounds=YES;
        self.chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.forward"]]; self.chevron.tintColor=UIColor.tertiaryLabelColor; self.chevron.contentMode=UIViewContentModeScaleAspectFit;
        for (UIView *v in @[self.iconView,self.titleLabel,self.chevron]) { v.userInteractionEnabled=NO; v.isAccessibilityElement=NO; [self.button addSubview:v]; }
        [self refreshFonts]; [self refreshAppearance];
        [self addSubview:self.button];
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
    self.titleLabel.font=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody]
        scaledFontForFont:[UIFont systemFontOfSize:17 weight:UIFontWeightRegular]
        compatibleWithTraitCollection:self.traitCollection];
}
- (void)pressBegan { self.button.backgroundColor=UIColor.tertiarySystemGroupedBackgroundColor; }
- (void)pressEnded { self.button.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor; }
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (![previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) [self refreshFonts];
    [self setNeedsLayout];
}
- (JBOEntryLayout)entryLayoutForWidth:(CGFloat)width {
    CGFloat left=JBORowInset(self.tableWidth,width,self.entryInsets.left);
    CGFloat right=JBORowInset(self.tableWidth,width,self.entryInsets.right);
    JBOEntryLayout layout=JBOEntryLayoutMake(width,left,right,1,
        self.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft,self.iconView.hidden);
    CGFloat titleHeight=[self.titleLabel sizeThatFits:CGSizeMake(layout.textWidth,CGFLOAT_MAX)].height;
    return JBOEntryLayoutMake(width,left,right,titleHeight,
        self.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft,self.iconView.hidden);
}
- (CGFloat)desiredHeightForWidth:(CGFloat)width {
    JBOEntryLayout layout=[self entryLayoutForWidth:width];
    return layout.height+20;
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat w=self.bounds.size.width;
    JBOEntryLayout layout=[self entryLayoutForWidth:w];
    self.button.frame=CGRectMake(layout.x,12,layout.width,layout.height);
    self.iconView.frame=CGRectMake(layout.iconX,layout.iconY,JBOIconSide,JBOIconSide);
    self.titleLabel.frame=CGRectMake(layout.textX,layout.textY,layout.textWidth,layout.titleHeight);
    self.chevron.frame=CGRectMake(layout.chevronX,layout.chevronY,9,16);
}
@end

@interface JBOSectionFooter : UIView
@property(nonatomic, strong) UIView *nativeFooter;
@property(nonatomic, strong) JBOHeader *entryCard;
@property(nonatomic) CGFloat nativeHeight;
@end
@implementation JBOSectionFooter
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat width=self.bounds.size.width;
    CGFloat nativeHeight=MAX(0,self.nativeHeight);
    if (self.nativeFooter) self.nativeFooter.frame=CGRectMake(0,0,width,nativeHeight);
    CGFloat cardY=nativeHeight;
    self.entryCard.frame=CGRectMake(0,cardY,width,MAX(0,self.bounds.size.height-cardY));
}
@end

static UITableView *JBORootTable(PSListController *root) {
    if ([root respondsToSelector:@selector(table)]) { id t=root.table; if ([t isKindOfClass:UITableView.class]) return t; }
    if ([root respondsToSelector:@selector(tableView)]) { id t=root.tableView; if ([t isKindOfClass:UITableView.class]) return t; }
    if ([root.view isKindOfClass:UITableView.class]) return (UITableView *)root.view;
    return nil;
}
@interface JBOPlacementState : NSObject
@property(nonatomic, copy) NSArray *snapshot;
@property(nonatomic) NSInteger section;
@property(nonatomic) CGFloat nativeHeight;
@property(nonatomic) CGFloat lastHeight;
@property(nonatomic, strong) JBOHeader *card;
@property(nonatomic) BOOL updating;
@end
@implementation JBOPlacementState
@end
static char JBOPlacementKey;
static JBOPlacementState *JBOState(id owner) {
    JBOPlacementState *state=objc_getAssociatedObject(owner,&JBOPlacementKey);
    if (!state) {
        state=[JBOPlacementState new];
        objc_setAssociatedObject(owner,&JBOPlacementKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}
static JBORole JBOReadRole(id value) {
    if (object_isClass(value)) value=NSStringFromClass((Class)value);
    if (![value isKindOfClass:NSString.class]) return JBOUnknown;
    return JBORoleForToken([(NSString *)value UTF8String]);
}
static void JBORecordPlacement(id owner,NSArray *specs) {
    if (![specs isKindOfClass:NSArray.class] || !specs.count) return;
    JBOPlacementState *state=JBOState(owner);
    if ([state.snapshot isEqualToArray:specs]) return;
    state.snapshot=specs;
    JBOPlacement p=JBOPlacementStart(); int network=0;
    for (id obj in state.snapshot) {
        if (![obj isKindOfClass:PSSpecifier.class]) continue;
        PSSpecifier *spec=obj;
        JBORole role=JBOReadRole(spec.identifier);
        if (role==JBOUnknown) role=JBOReadRole([spec propertyForKey:@"cellClass"]);
        if (role==JBOUnknown) role=JBOReadRole([spec propertyForKey:@"detail"]);
        if (role==JBOUnknown) role=JBOReadRole([spec propertyForKey:@"bundle"]);
        if (JBOPlacementStep(&p,spec.cellType==PSGroupCell,role)) {
            network=role==JBONetwork; break;
        }
    }
    NSInteger section=JBOPlacementSection(p,network);
    if (state.section!=section) { state.nativeHeight=0; state.lastHeight=0; }
    state.section=section;
}
static JBOHeader *JBOEntryCardForTable(UITableView *table,id target,JBOPlacementState *state) {
    if (!state.card) state.card=[[JBOHeader alloc] initWithTarget:target];
    JBOHeader *card=state.card;
    CGFloat width=table.bounds.size.width;
    UIEdgeInsets safe=table.safeAreaInsets;
    if (card.tableWidth!=width || !UIEdgeInsetsEqualToEdgeInsets(card.entryInsets,safe)) {
        card.tableWidth=width; card.entryInsets=safe; [card setNeedsLayout];
    }
    return card;
}
// Only update an actual table header if the network group is first: the native
// account is then outside the row groups. Never touch the header in delegates.
static void JBOInstallEntryFooter(PSListController *root, BOOL returning) {
    if (!NSThread.isMainThread || !root.isViewLoaded) return;
    JBOPlacementState *state=JBOState(root);
    if (state.updating || !state.snapshot) return;
    UITableView *table=JBORootTable(root); if (!table || table.bounds.size.width<1) return;
    state.updating=YES;
    @try {
        UIView *top=table.tableHeaderView;
        JBOSectionFooter *wrap=[top isKindOfClass:JBOSectionFooter.class] ? (JBOSectionFooter *)top : nil;
        JBOHeader *card=JBOEntryCardForTable(table,root,state);
        if (returning) { [card refreshFonts]; [card refreshAppearance]; [card setNeedsLayout]; }
        CGFloat width=table.bounds.size.width;
        CGFloat h=[card desiredHeightForWidth:width];
        if (state.section>=0) {
            if (wrap) table.tableHeaderView=wrap.nativeFooter;
            // Remeasure a changed custom name only after returning from the editor.
            if (returning && state.lastHeight>0 && fabs(state.lastHeight-h)>0.5 && !table.hasUncommittedUpdates) {
                state.lastHeight=h; [table reloadData];
            }
            return;
        }
        BOOL fresh=wrap==nil;
        if (fresh) {
            wrap=[JBOSectionFooter new]; wrap.nativeFooter=top; wrap.entryCard=card;
            if (top) [wrap addSubview:top];
            [wrap addSubview:card];
        }
        wrap.nativeHeight=MAX(0,wrap.nativeFooter.bounds.size.height);
        CGFloat height=h+wrap.nativeHeight;
        if (fresh || fabs(wrap.bounds.size.height-height)>0.5 || fabs(wrap.bounds.size.width-width)>0.5) {
            wrap.frame=CGRectMake(0,0,width,height);
            table.tableHeaderView=wrap;
        }
    } @finally { state.updating=NO; }
}

static BOOL JBOConcealsRootRow(PSListController *root, NSIndexPath *path) {
    if (!path) return NO;
    return [[JBOCatalog sharedCatalog] isConcealedSpecifier:[root specifierAtIndexPath:path]];
}
// Never query UITableView row counts or section geometry from layout delegates.
// Use the recorded section; never search native rows inside a sizing delegate.
// it never changes the Settings specifier array or row indices.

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
    if (NSThread.isMainThread) {
        JBORecordPlacement(self,specs);
        [[JBOCatalog sharedCatalog] receiveRootSpecifiers:specs owner:(PSListController *)self];
    }
    return specs;
}
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    if (JBOConcealsRootRow((PSListController *)self,path)) return 0;
    return %orig;
}
- (CGFloat)tableView:(UITableView *)table estimatedHeightForRowAtIndexPath:(NSIndexPath *)path {
    if (JBOConcealsRootRow((PSListController *)self,path)) return 0;
    return (&%orig) ? %orig : UITableViewAutomaticDimension;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=%orig;
    BOOL concealed=JBOConcealsRootRow((PSListController *)self,path);
    cell.hidden=concealed; cell.accessibilityElementsHidden=concealed;
    return cell;
}
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    CGFloat original=(&%orig) ? %orig : UITableViewAutomaticDimension;
    JBOPlacementState *state=JBOState(self);
    if (!state.snapshot || section!=state.section) return original;
    state.nativeHeight=isfinite(original) && original>0 ? original : 0;
    JBOHeader *card=JBOEntryCardForTable(table,self,state);
    state.lastHeight=[card desiredHeightForWidth:table.bounds.size.width];
    return state.nativeHeight+state.lastHeight;
}
- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section {
    UIView *native=(&%orig) ? %orig : nil;
    JBOPlacementState *state=JBOState(self);
    if (!state.snapshot || section!=state.section) return native;
    JBOHeader *card=JBOEntryCardForTable(table,self,state);
    JBOSectionFooter *footer=[JBOSectionFooter new];
    footer.backgroundColor=UIColor.clearColor; footer.nativeFooter=native; footer.entryCard=card;
    footer.nativeHeight=state.nativeHeight;
    if (native) [footer addSubview:native];
    [footer addSubview:card];
    CGFloat width=table.bounds.size.width;
    footer.frame=CGRectMake(0,0,width,footer.nativeHeight+[card desiredHeightForWidth:width]);
    return footer;
}
- (void)viewWillAppear:(BOOL)animated { %orig; JBOInstallEntryFooter((PSListController *)self,YES); }
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [[JBOCatalog sharedCatalog] receiveRootSpecifiers:[(PSListController *)self specifiers] owner:(PSListController *)self];
    JBOInstallEntryFooter((PSListController *)self,NO);
}
- (void)viewDidLayoutSubviews { %orig; JBOInstallEntryFooter((PSListController *)self,NO); }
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

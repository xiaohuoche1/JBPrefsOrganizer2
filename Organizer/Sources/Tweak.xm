#import "JBOCore.h"
#import "JBOListController.h"
#import <objc/runtime.h>
#import "JBOLayout.h"
#import "JBOPlacement.h"
#import "JBOAnchor.h"
#import "JBOControls.h"
#import "JBOSettingsController.h"

static NSInteger JBOVisualDepth(NSString **topClass);
static BOOL JBOHasActiveCategories(void) {
    JBOControls *controls=JBOControls.sharedControls;
    return controls.effectivePluginsEnabled || controls.effectiveApplicationsEnabled;
}

// Network header, with the account footer retained as fallback. No new rows.
@interface JBOEntryRow : UIView
@property(nonatomic, strong) UIControl *button;
@property(nonatomic, strong) UILabel *titleLabel;
@property(nonatomic) UIEdgeInsets entryInsets;
@property(nonatomic) JBOFit fit;
@property(nonatomic,weak) UITableView *sourceTable;
@property(nonatomic) CGFloat tableWidth;
@property(nonatomic, strong) UIImageView *iconView;
@property(nonatomic, strong) UITableViewCell *accessoryRow;
@property(nonatomic, strong) UIView *divider;
@property(nonatomic, strong) UIView *joinFill;
@property(nonatomic, strong) UIView *rightFill;
@property(nonatomic) BOOL joined;
@property(nonatomic) BOOL applications;
@property(nonatomic) BOOL firstRow;
@property(nonatomic) BOOL lastRow;
@property(nonatomic) BOOL flush;
- (instancetype)initWithTarget:(id)target applications:(BOOL)apps;
- (CGFloat)desiredHeightForWidth:(CGFloat)width;
- (JBOEntryLayout)entryLayoutForWidth:(CGFloat)width;
- (void)refreshFonts;
- (void)refreshAppearance;
@end
@implementation JBOEntryRow
- (instancetype)initWithTarget:(id)target applications:(BOOL)apps {
    if ((self=[super initWithFrame:CGRectMake(0,0,390,80)])) {
        self.applications=apps;
        self.backgroundColor=UIColor.clearColor;
        self.button=[UIControl new]; self.button.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;
        self.button.layer.cornerRadius=10; self.button.layer.cornerCurve=kCACornerCurveContinuous;
        self.button.clipsToBounds=YES;
        [self.button addTarget:target action:NSSelectorFromString(apps ? @"jboOpenApplications" : @"jboOpenOrganizer") forControlEvents:UIControlEventTouchUpInside];
        [self.button addTarget:self action:@selector(pressBegan) forControlEvents:UIControlEventTouchDown|UIControlEventTouchDragEnter];
        [self.button addTarget:self action:@selector(pressEnded) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel|UIControlEventTouchDragExit];
        self.button.isAccessibilityElement=YES; self.button.accessibilityLabel=@"插件归类";
        self.button.accessibilityHint=apps ? @"打开应用收藏、排序与名称图标管理" : @"打开插件收藏、排序与名称图标管理"; self.button.accessibilityTraits=UIAccessibilityTraitButton;
        self.titleLabel=[UILabel new]; self.titleLabel.text=@"插件归类";
        self.titleLabel.adjustsFontForContentSizeCategory=YES; self.titleLabel.numberOfLines=0;
        self.titleLabel.textColor=UIColor.labelColor; self.titleLabel.textAlignment=NSTextAlignmentNatural;
        self.iconView=[UIImageView new];
        self.iconView.tintColor=UIColor.systemIndigoColor;
        self.iconView.contentMode=UIViewContentModeScaleAspectFit; self.iconView.layer.cornerRadius=6.5;
        self.iconView.layer.cornerCurve=kCACornerCurveContinuous; self.iconView.clipsToBounds=YES;
        // Use UIKit's disclosure accessory, not a fitted SF Symbol.
        self.accessoryRow=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        self.accessoryRow.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
        self.accessoryRow.backgroundConfiguration=[UIBackgroundConfiguration clearConfiguration];
        self.accessoryRow.backgroundColor=UIColor.clearColor;
        self.accessoryRow.insetsLayoutMarginsFromSafeArea=NO;
        self.accessoryRow.preservesSuperviewLayoutMargins=NO;
        self.accessoryRow.directionalLayoutMargins=NSDirectionalEdgeInsetsMake(0,20,0,20);
        self.accessoryRow.accessibilityElementsHidden=YES;
        self.divider=[UIView new]; self.divider.backgroundColor=UIColor.separatorColor;
        self.joinFill=[UIView new]; self.joinFill.userInteractionEnabled=NO; self.joinFill.hidden=YES;
        self.joinFill.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;
        [self addSubview:self.joinFill];
        self.rightFill=[UIView new]; self.rightFill.userInteractionEnabled=NO; self.rightFill.hidden=YES;
        self.rightFill.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;
        [self addSubview:self.rightFill];
        for (UIView *v in @[self.accessoryRow,self.iconView,self.titleLabel,self.divider]) { v.userInteractionEnabled=NO; v.isAccessibilityElement=NO; [self.button addSubview:v]; }
        [self refreshFonts]; [self refreshAppearance];
        [self addSubview:self.button];
    }
    return self;
}
- (void)refreshAppearance {
    JBOStore *store=self.applications ? [JBOStore applicationStore] : [JBOStore sharedStore];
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
    if (self.joined && self.fit.row>0) {
        JBOFit m=self.fit;
        BOOL rtl=self.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft;
        CGFloat dx=(self.tableWidth-width)/2;
        UITableView *table=self.sourceTable;
        if (table && [self isDescendantOfView:table] && fabs(width-self.bounds.size.width)<0.01)
            dx=[self convertPoint:CGPointZero toView:table].x-table.bounds.origin.x;
        CGFloat l=m.left-dx,r=m.right-(self.tableWidth-width-dx);
        JBOEntryLayout g=JBOFitMake(width,l,r,m,1,rtl,self.iconView.hidden);
        CGFloat h=[self.titleLabel sizeThatFits:CGSizeMake(g.textWidth,CGFLOAT_MAX)].height;
        return JBOFitMake(width,l,r,m,h,rtl,self.iconView.hidden);
    }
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
    return layout.height;
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat w=self.bounds.size.width;
    JBOEntryLayout layout=[self entryLayoutForWidth:w];
    self.button.layer.maskedCorners=(self.firstRow ? (kCALayerMinXMinYCorner|kCALayerMaxXMinYCorner) : 0) |
        (self.lastRow && !(self.joined && self.flush) ? (kCALayerMinXMaxYCorner|kCALayerMaxXMaxYCorner) : 0);
    self.button.frame=CGRectMake(layout.x,0,layout.width,layout.height);
    self.iconView.frame=CGRectMake(layout.iconX,layout.iconY,JBOIconSide,JBOIconSide);
    self.titleLabel.frame=CGRectMake(layout.textX,layout.textY,layout.textWidth,layout.titleHeight);
    self.accessoryRow.frame=self.button.bounds;
    BOOL rtl=self.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat pixel=1.0/MAX(1.0,self.traitCollection.displayScale);
    CGFloat lead=rtl ? layout.width-layout.textX-layout.textWidth : layout.textX;
    CGFloat margin=self.joined && self.fit.row>0 ? self.fit.pad : 20;
    self.accessoryRow.directionalLayoutMargins=NSDirectionalEdgeInsetsMake(0,margin,0,margin);
    self.divider.backgroundColor=self.sourceTable.separatorColor ?: UIColor.separatorColor;
    self.divider.hidden=self.lastRow && !(self.joined && self.flush);
    self.joinFill.hidden=!self.lastRow || !self.joined || !self.flush;
    self.divider.frame=CGRectMake(rtl ? 0 : lead,layout.height-pixel,MAX(0,layout.width-lead),pixel);
    // Back the two rounded shoulders, never cover an icon or intercept a tap.
    self.rightFill.hidden=self.joinFill.hidden;
    self.joinFill.frame=CGRectMake(layout.x,layout.height,15,15);
    self.rightFill.frame=CGRectMake(layout.x+layout.width-15,layout.height,15,15);
}
@end

@interface JBOHeader : UIView
@property(nonatomic,strong) JBOEntryRow *plugins;
@property(nonatomic,strong) JBOEntryRow *apps;
@property(nonatomic) UIEdgeInsets entryInsets;
@property(nonatomic) JBOFit fit;
@property(nonatomic,weak) UITableView *sourceTable;
@property(nonatomic) CGFloat tableWidth;
@property(nonatomic) BOOL joined;
@end
@implementation JBOHeader
- (instancetype)initWithTarget:(id)target {
    if ((self=[super initWithFrame:CGRectZero])) {
        self.plugins=[[JBOEntryRow alloc] initWithTarget:target applications:NO];
        self.apps=[[JBOEntryRow alloc] initWithTarget:target applications:YES];
        [self addSubview:self.plugins]; [self addSubview:self.apps];
    }
    return self;
}
- (void)refreshFonts { [self.plugins refreshFonts]; [self.apps refreshFonts]; }
- (void)refreshAppearance { [self.plugins refreshAppearance]; [self.apps refreshAppearance]; }
- (void)syncRows {
    JBOControls *controls=JBOControls.sharedControls;
    self.plugins.hidden=!controls.effectivePluginsEnabled;
    self.apps.hidden=!controls.effectiveApplicationsEnabled;
    self.plugins.firstRow=YES; self.plugins.lastRow=self.apps.hidden;
    self.apps.firstRow=self.plugins.hidden; self.apps.lastRow=YES;
    self.plugins.fit=self.apps.fit=self.fit;
    self.plugins.sourceTable=self.apps.sourceTable=self.sourceTable;
    self.plugins.tableWidth=self.apps.tableWidth=self.tableWidth;
    self.plugins.entryInsets=self.apps.entryInsets=self.entryInsets;
    self.plugins.joined=self.apps.joined=self.joined;
}
- (CGFloat)desiredHeightForWidth:(CGFloat)width {
    [self syncRows];
    CGFloat plugins=self.plugins.hidden ? 0 : [self.plugins desiredHeightForWidth:width];
    CGFloat apps=self.apps.hidden ? 0 : [self.apps desiredHeightForWidth:width];
    if (self.plugins.hidden && self.apps.hidden) return 0;
    return plugins+apps+(self.joined ? 0 : 20);
}
- (void)layoutSubviews {
    [super layoutSubviews]; [self syncRows];
    CGFloat w=self.bounds.size.width, y=self.joined ? 0 : 12;
    CGFloat first=self.plugins.hidden ? 0 : [self.plugins desiredHeightForWidth:w];
    self.plugins.frame=CGRectMake(0,y,w,first);
    self.apps.frame=CGRectMake(0,y+first,w,self.apps.hidden ? 0 : [self.apps desiredHeightForWidth:w]);
    [self.plugins setNeedsLayout]; [self.apps setNeedsLayout];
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
    CGFloat actual=[self.entryCard desiredHeightForWidth:width];
    if (self.entryCard.joined) cardY=self.bounds.size.height-actual;
    self.entryCard.frame=CGRectMake(0,cardY,width,actual);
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
@property(nonatomic) BOOL joined;
@property(nonatomic) CGFloat nativeHeight;
@property(nonatomic) CGFloat lastHeight;
@property(nonatomic, strong) JBOHeader *card;
@property(nonatomic) BOOL updating;
@property(nonatomic,weak) UITableViewCell *sample;
@property(nonatomic) BOOL pending;
@property(nonatomic,strong) PSSpecifier *anchor;
@property(nonatomic) int anchorRank;
@property(nonatomic) NSUInteger revision;
@property(nonatomic) NSInteger confirmedSection;
@property(nonatomic) BOOL dirty;
@property(nonatomic) BOOL attempted;
@property(nonatomic) NSUInteger retries;
@property(nonatomic) BOOL retryScheduled;
@property(nonatomic) NSUInteger controlsRevision;
@property(nonatomic) BOOL controlsReloadScheduled;
@property(nonatomic) NSUInteger pluginsRevision;
@property(nonatomic) NSUInteger applicationsRevision;
@property(nonatomic) NSUInteger concealedSignature;
@end
@implementation JBOPlacementState
@end
static char JBOPlacementKey;
static JBOPlacementState *JBOState(id owner) {
    JBOPlacementState *state=objc_getAssociatedObject(owner,&JBOPlacementKey);
    if (!state) {
        state=[JBOPlacementState new]; state.confirmedSection=-1;
        state.controlsRevision=JBOControls.sharedControls.revision;
        state.pluginsRevision=JBOCatalog.sharedCatalog.revision;
        state.applicationsRevision=JBOCatalog.applicationCatalog.revision;
        objc_setAssociatedObject(owner,&JBOPlacementKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}
static JBORole JBOReadRole(id value) {
    if (object_isClass(value)) value=NSStringFromClass((Class)value);
    if (![value isKindOfClass:NSString.class]) return JBOUnknown;
    return JBORoleForToken([(NSString *)value UTF8String]);
}
#import "JBOAnchorUI.h"
static void JBORecordPlacement(id owner,NSArray *specs) {
    if (![specs isKindOfClass:NSArray.class]) return;
    JBOPlacementState *state=JBOState(owner);
    BOOL had=state.snapshot!=nil;
    BOOL changed=![state.snapshot isEqualToArray:specs];
    JBOPlacement p=JBOPlacementStart(); int best=0; NSInteger hint=-1;
    PSSpecifier *winner=nil;
    for (id obj in specs) {
        if (![obj isKindOfClass:PSSpecifier.class]) continue;
        PSSpecifier *spec=obj;
        JBORole role=JBOReadRole(spec.identifier);
        (void)JBOPlacementStep(&p,spec.cellType==PSGroupCell,role);
        int rank=JBOSpecRank(spec);
        if (rank>best) { best=rank; hint=p.group; winner=spec; }
        if (best==JBOFlight) break;
    }
    changed=changed || state.anchor!=winner || state.anchorRank!=best;
    if (!changed) return;
    state.snapshot=[specs copy]; state.revision++; state.retries=0; state.confirmedSection=-1;
    state.anchor=winner; state.anchorRank=best; state.sample=nil;
    if (!had) {
        state.section=best ? hint : JBOPlacementSection(p,0);
        state.joined=best>0;
    } else if (!best) {
        state.section=JBOPlacementSection(p,0); state.joined=NO;
    }
    // Keep the last actual mapping until the async identity pass. Never
    // overwrite it with a counted group number after a dynamic update.
    state.dirty=had; state.attempted=NO;
    JBOSetContact(state.card,NO);
}
static JBOHeader *JBOEntryCardForTable(UITableView *table,id target,JBOPlacementState *state) {
    if (!state.card) state.card=[[JBOHeader alloc] initWithTarget:target];
    JBOHeader *card=state.card;
    if (card.joined!=state.joined) { card.joined=state.joined; [card setNeedsLayout]; }
    CGFloat width=table.bounds.size.width;
    UIEdgeInsets safe=table.safeAreaInsets;
    card.sourceTable=table;
    if (state.joined && (card.fit.row<1 || card.tableWidth!=width || !UIEdgeInsetsEqualToEdgeInsets(card.entryInsets,safe))) {
        CGFloat l=MAX(safe.left,table.layoutMargins.left),r=MAX(safe.right,table.layoutMargins.right);
        if (l<8 || r<8 || l+r>width-155) { l=safe.left+16; r=safe.right+16; }
        CGFloat pad=MIN(20,MAX(16,MIN(l,r)));
        JBOFit initial={l,r,pad,pad+45,table.rowHeight>=44 && table.rowHeight<=90 ? table.rowHeight : 44};
        card.fit=initial; [card setNeedsLayout];
    }
    if (card.tableWidth!=width || !UIEdgeInsetsEqualToEdgeInsets(card.entryInsets,safe)) {
        card.tableWidth=width; card.entryInsets=safe; [card setNeedsLayout];
    }
    return card;
}
// No row lookups in sizing or layout callbacks. Sample only after UIKit has
// laid out the actual network cell, then adjust the cached header once on change.
static void JBOQueueFit(PSListController *root, UITableView *table, JBOPlacementState *state) {
    if (!JBOHasActiveCategories() || !state.snapshot || state.pending) return;
    state.pending=YES;
    __weak PSListController *owner=root;
    __weak UITableView *list=table;
    dispatch_async(dispatch_get_main_queue(), ^{
        state.pending=NO;
        UITableView *t=list; PSListController *host=owner;
        if (!host || !t || !JBOHasActiveCategories()) return;
        UITableViewCell *cell=JBOReconcile(host,t,state); JBOHeader *card=state.card;
        if (!cell || !state.joined || !card) return;
        CGFloat w=t.bounds.size.width;
        if (fabs(card.tableWidth-w)>0.5 || w<180) return;
        CGRect box=[cell convertRect:cell.bounds toView:t];
        CGFloat h=box.size.height;
        if (h<38 || h>140 || box.size.width<160) return;
        CGFloat l=CGRectGetMinX(box)-t.bounds.origin.x,r=w-l-box.size.width;
        UIView *bg=cell.backgroundView;
        if (bg && [bg isDescendantOfView:cell] && bg.bounds.size.width>160 && bg.bounds.size.width<box.size.width-1) {
            CGRect b=[bg convertRect:bg.bounds toView:t];
            l=CGRectGetMinX(b)-t.bounds.origin.x; r=w-l-b.size.width;
        }
        if (l<6 || r<6) { l=t.layoutMargins.left; r=t.layoutMargins.right; }
        if (l<6 || r<6 || w-l-r<155) return;
        BOOL rtl=t.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft;
        CGFloat pad=MIN(20,MAX(16,MIN(l,r)));
        UIImageView *icon=cell.imageView;
        if (icon && icon.image && [icon isDescendantOfView:cell] && icon.bounds.size.width>15) {
            CGRect k=[icon convertRect:icon.bounds toView:t];
            CGFloat d=rtl ? CGRectGetMaxX(t.bounds)-r-CGRectGetMaxX(k) : CGRectGetMinX(k)-t.bounds.origin.x-l;
            if (d>=9 && d<=26) pad=d;
        }
        CGFloat title=pad+45;
        UILabel *label=cell.textLabel;
        if (label && [label isDescendantOfView:cell] && label.bounds.size.width>1) {
            CGRect k=[label convertRect:label.bounds toView:t];
            CGFloat d=rtl ? CGRectGetMaxX(t.bounds)-r-CGRectGetMaxX(k) : CGRectGetMinX(k)-t.bounds.origin.x-l;
            if (d>=pad+32 && d<=pad+64) title=d;
        }
        JBOFit prev=card.fit;
        if (fabs(prev.left-l)<0.2 && fabs(prev.right-r)<0.2 && fabs(prev.pad-pad)<0.2 &&
            fabs(prev.title-title)<0.2 && fabs(prev.row-h)<0.2) return;
        JBOFit m={l,r,pad,title,h}; card.fit=m; [card setNeedsLayout];
        CGFloat newHeight=[card desiredHeightForWidth:w];
        if (state.lastHeight>0 && fabs(newHeight-state.lastHeight)>0.3 && !t.isEditing) {
            state.lastHeight=newHeight;
            JBOSetContact(card,NO);
            state.updating=YES;
            @try { [UIView performWithoutAnimation:^{ [t beginUpdates]; [t endUpdates]; }]; }
            @finally { state.updating=NO; }
            JBORetryFit(host,t,state);
        }
    });
}
// Coalesce control/catalog changes outside delegate/layout stacks. Full reload
// restores both zero-height cells and UIKit's cached native row heights.
static BOOL JBOCatalogReloadNeeded(JBOPlacementState *state) {
    return state.controlsRevision!=JBOControls.sharedControls.revision ||
        state.pluginsRevision!=JBOCatalog.sharedCatalog.revision ||
        state.applicationsRevision!=JBOCatalog.applicationCatalog.revision;
}
// Settings root counts as frontmost only when nothing covers it: a child page or any
// presented controller means a refresh must stay in the data and touch no UIKit state.
static BOOL JBOCatalogRootVisible(PSListController *root) {
    if (!root.isViewLoaded || !root.view.window || root.view.window.hidden) return NO;
    UINavigationController *nav=root.navigationController;
    if (nav) return nav.topViewController==root && !nav.presentedViewController;
    return root.presentedViewController==nil;
}
// Identity of the rows the current grouping hides. Refresh paths re-render only when
// this set changes; a same-set refresh stays in the data by design.
static NSUInteger JBOCatalogConcealedSignature(void) {
    JBOControls *controls=JBOControls.sharedControls;
    NSUInteger digest=0,rows=0;
    if (controls.effectivePluginsEnabled) {
        for (JBOItem *item in JBOCatalog.sharedCatalog.items) {
            if (!item.key.length || !item.specifier || !item.nativeOwner) continue;
            digest=digest*31u+(NSUInteger)item.key.hash; rows++;
        }
    }
    if (controls.effectiveApplicationsEnabled) {
        for (JBOItem *item in JBOCatalog.applicationCatalog.items) {
            if (!item.key.length || !item.specifier || !item.nativeOwner) continue;
            digest=digest*31u+(NSUInteger)item.key.hash; rows++;
        }
    }
    return digest*31u+rows;
}
// Grouping changes what is hidden, never where the user is.
static void JBOClampScrollOffset(UITableView *t,CGPoint offset) {
    CGFloat top=-t.adjustedContentInset.top;
    CGFloat bottom=MAX(top,t.contentSize.height-t.bounds.size.height+t.adjustedContentInset.bottom);
    if (offset.y<top) offset.y=top;
    if (offset.y>bottom) offset.y=bottom;
    [t setContentOffset:offset animated:NO];
}
static void JBOInstallEntryFooter(PSListController *, BOOL);
static void JBOQueueControlsReload(PSListController *root,UITableView *table,JBOPlacementState *state) {
    if (state.controlsReloadScheduled) return;
    state.controlsReloadScheduled=YES;
    __weak PSListController *owner=root;
    __weak UITableView *list=table;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        state.controlsReloadScheduled=NO;
        PSListController *host=owner; UITableView *t=list;
        if (!host || !t || !JBOCatalogRootVisible(host) || JBORootTable(host)!=t) return;
        if (!JBOCatalogReloadNeeded(state)) return;
        if (state.updating || t.hasUncommittedUpdates || t.isTracking || t.isDragging || t.isDecelerating) {
            JBOQueueControlsReload(host,t,state); return;
        }
        state.controlsRevision=JBOControls.sharedControls.revision;
        state.pluginsRevision=JBOCatalog.sharedCatalog.revision;
        state.applicationsRevision=JBOCatalog.applicationCatalog.revision;
        NSUInteger signature=JBOCatalogConcealedSignature();
        BOOL membership=signature!=state.concealedSignature;
        state.concealedSignature=signature;
        JBOSetContact(state.card,NO);
        [state.card removeFromSuperview];
        if ([t.tableHeaderView isKindOfClass:JBOSectionFooter.class])
            t.tableHeaderView=((JBOSectionFooter *)t.tableHeaderView).nativeFooter;
        state.lastHeight=0; state.nativeHeight=0;
        state.dirty=JBOHasActiveCategories(); state.attempted=NO; state.retries=0;
        state.updating=YES;
        @try {
            if (membership) {
                // Rows to hide actually changed: rebuild the rows, then restore the scroll
                // position so the page never jumps back to its first screen.
                CGPoint offset=t.contentOffset;
                [UIView performWithoutAnimation:^{ [t reloadData]; }];
                JBOClampScrollOffset(t,offset);
            } else {
                // Same hidden set: a metrics refresh is enough, the rows stay put.
                [UIView performWithoutAnimation:^{ [t beginUpdates]; [t endUpdates]; }];
            }
        } @finally { state.updating=NO; }
        JBOInstallEntryFooter(host,YES);
    });
}
// Refresh only outside table delegates.
static void JBOInstallEntryFooter(PSListController *root, BOOL returning) {
    if (!NSThread.isMainThread || !root.isViewLoaded) return;
    JBOPlacementState *state=JBOState(root);
    if (state.updating || !state.snapshot) return;
    UITableView *table=JBORootTable(root); if (!table || table.bounds.size.width<1) return;
    if (JBOCatalogReloadNeeded(state)) {
        JBOQueueControlsReload(root,table,state); return;
    }
    if (!JBOHasActiveCategories()) {
        JBOSetContact(state.card,NO); state.card.hidden=YES;
        if ([table.tableHeaderView isKindOfClass:JBOSectionFooter.class])
            table.tableHeaderView=((JBOSectionFooter *)table.tableHeaderView).nativeFooter;
        return;
    }
    state.card.hidden=NO;
    state.updating=YES;
    @try {
        UIView *top=table.tableHeaderView;
        JBOSectionFooter *wrap=[top isKindOfClass:JBOSectionFooter.class] ? (JBOSectionFooter *)top : nil;
        JBOHeader *card=JBOEntryCardForTable(table,root,state);
        JBOQueueFit(root,table,state);
        if (returning) { [card refreshFonts]; [card refreshAppearance]; [card setNeedsLayout]; }
        CGFloat width=table.bounds.size.width;
        CGFloat h=[card desiredHeightForWidth:width];
        if (state.section>=0) {
            if (wrap) table.tableHeaderView=wrap.nativeFooter;
            // Remeasure a changed custom name only after returning from the editor.
            if (returning && state.lastHeight>0 && fabs(state.lastHeight-h)>0.5 && !table.hasUncommittedUpdates) {
                state.lastHeight=h; state.dirty=YES;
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

#import "JBOCatalogUI.h"

static BOOL JBOConcealsRootRow(PSListController *root, NSIndexPath *path) {
    if (!path) return NO;
    PSSpecifier *spec=[root specifierAtIndexPath:path];
    JBOControls *controls=JBOControls.sharedControls;
    return (controls.effectivePluginsEnabled && [[JBOCatalog sharedCatalog] isConcealedSpecifier:spec]) ||
        (controls.effectiveApplicationsEnabled && [[JBOCatalog applicationCatalog] isConcealedSpecifier:spec]);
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
- (PSSpecifier *)specifierAtIndexPath:(NSIndexPath *)path {
    PSSpecifier *specifier=%orig;
    // Observation is weak and asynchronous, never classify or reload here.
    [[JBOCatalog sharedCatalog] observeNativeSpecifier:specifier owner:(PSListController *)self];
    return specifier;
}
- (NSMutableArray *)specifiers {
    NSMutableArray *specs=%orig;
    // No removal, insertion, sorting, setter or reload of the root specifiers here.
    // The first build runs before this controller has a window, so it is always allowed;
    // after that a child page on top means another controller owns the screen and the
    // getter stays completely out of the way.
    PSListController *root=(PSListController *)self;
    JBOCatalog *catalog=JBOCatalog.sharedCatalog;
    if (NSThread.isMainThread && (JBOCatalogRootVisible(root) || !catalog.hasRootSnapshot)) {
        JBORecordPlacement(self,specs);
        [catalog receiveRootSpecifiers:specs owner:root];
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
    JBOPlacementState *placement=JBOState(self);
    if (placement.sample==cell) placement.sample=nil;
    JBOQueueFit((PSListController *)self,table,placement);
    cell.hidden=concealed; cell.accessibilityElementsHidden=concealed;
    return cell;
}
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    CGFloat original=(&%orig) ? %orig : UITableViewAutomaticDimension;
    JBOPlacementState *state=JBOState(self);
    if (!state.joined || !state.snapshot || !JBOHasActiveCategories() || section!=state.section) return original;
    state.nativeHeight=isfinite(original) && original>0 ? original : 17.5;
    JBOHeader *card=JBOEntryCardForTable(table,self,state);
    state.lastHeight=[card desiredHeightForWidth:table.bounds.size.width];
    return state.nativeHeight+state.lastHeight;
}
- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    UIView *native=(&%orig) ? %orig : nil;
    JBOPlacementState *state=JBOState(self);
    if (!state.joined || !state.snapshot || !JBOHasActiveCategories() || section!=state.section) return native;
    JBOHeader *card=JBOEntryCardForTable(table,self,state);
    JBOSetContact(card,NO);
    JBOSectionFooter *footer=[JBOSectionFooter new];
    footer.clipsToBounds=NO; footer.backgroundColor=UIColor.clearColor; footer.nativeFooter=native; footer.entryCard=card;
    footer.nativeHeight=state.nativeHeight;
    if (native) [footer addSubview:native];
    [footer addSubview:card];
    CGFloat width=table.bounds.size.width;
    footer.frame=CGRectMake(0,0,width,footer.nativeHeight+[card desiredHeightForWidth:width]);
    return footer;
}
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    CGFloat original=(&%orig) ? %orig : UITableViewAutomaticDimension;
    JBOPlacementState *state=JBOState(self);
    if (state.joined || !state.snapshot || !JBOHasActiveCategories() || section!=state.section) return original;
    state.nativeHeight=isfinite(original) && original>0 ? original : 0;
    JBOHeader *card=JBOEntryCardForTable(table,self,state);
    state.lastHeight=[card desiredHeightForWidth:table.bounds.size.width];
    return state.nativeHeight+state.lastHeight;
}
- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section {
    UIView *native=(&%orig) ? %orig : nil;
    JBOPlacementState *state=JBOState(self);
    if (state.joined || !state.snapshot || !JBOHasActiveCategories() || section!=state.section) return native;
    JBOHeader *card=JBOEntryCardForTable(table,self,state);
    JBOSetContact(card,NO);
    JBOSectionFooter *footer=[JBOSectionFooter new];
    footer.backgroundColor=UIColor.clearColor; footer.nativeFooter=native; footer.entryCard=card;
    footer.nativeHeight=state.nativeHeight;
    if (native) [footer addSubview:native];
    [footer addSubview:card];
    CGFloat width=table.bounds.size.width;
    footer.frame=CGRectMake(0,0,width,footer.nativeHeight+[card desiredHeightForWidth:width]);
    return footer;
}
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    JBOLogLine(@"ROOT willAppear depth=%ld",(long)JBOVisualDepth(NULL));
    (void)JBOGetCatalogMonitor((PSListController *)self);
    JBOInstallEntryFooter((PSListController *)self,YES);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    JBOLogLine(@"ROOT didAppear depth=%ld",(long)JBOVisualDepth(NULL));
    // Coming back from a child page or another app refreshes data only: the root table
    // is not rebuilt and the navigation stack is never touched. Placement is re-read
    // here so the entry rows exist even if the getter above stayed out of the way.
    NSArray *native=[(PSListController *)self specifiers];
    JBORecordPlacement(self,native);
    [[JBOCatalog sharedCatalog] refreshRootSpecifiersData:native owner:(PSListController *)self];
    [JBOGetCatalogMonitor((PSListController *)self) start];
    JBOInstallEntryFooter((PSListController *)self,NO);
}
- (void)viewWillDisappear:(BOOL)animated {
    [JBOGetCatalogMonitor((PSListController *)self) stop];
    JBOLogLine(@"ROOT willDisappear depth=%ld",(long)JBOVisualDepth(NULL));
    %orig;
}
- (void)viewDidLayoutSubviews { %orig; JBOInstallEntryFooter((PSListController *)self,NO); }
// PreferenceLoader's inline mode overwrites the declared detail class. Route
// only our permanent native row explicitly; leave all other native taps alone.
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    PSListController *root=(PSListController *)self;
    PSSpecifier *specifier=[root specifierAtIndexPath:path];
    if (JBOIsControlsSpecifier(specifier)) {
        [table deselectRowAtIndexPath:path animated:YES];
        JBOSettingsController *controller=[JBOSettingsController new];
        controller.parentController=root; controller.rootController=root.rootController;
        [root showController:controller]; return;
    }
    %orig;
}
%new
- (void)jboOpenOrganizer {
    if (!JBOControls.sharedControls.effectivePluginsEnabled) return;
    PSListController *root=(PSListController *)self;
    [[JBOCatalog sharedCatalog] receiveRootSpecifiers:[root specifiers] owner:root];
    JBOListController *controller=[JBOListController new];
    controller.parentController=root; controller.rootController=root.rootController;
    [root showController:controller];
}
%new
- (void)jboOpenApplications {
    if (!JBOControls.sharedControls.effectiveApplicationsEnabled) return;
    PSListController *root=(PSListController *)self;
    [[JBOCatalog sharedCatalog] receiveRootSpecifiers:[root specifiers] owner:root];
    JBOListController *controller=[JBOListController new];
    controller.applications=YES;
    controller.parentController=root; controller.rootController=root.rootController;
    [root showController:controller];
}
%end
%end

// A presented container could not host Settings' own child pages without moving
// controllers between two navigation stacks, and that hierarchy surgery was what
// crashed. Keep the ordinary push chain and simply refuse the stack reset that
// throws the reader out when the app comes back to the foreground.
static BOOL JBOStackHasListController(UINavigationController *nav) {
    Class listClass=NSClassFromString(@"JBOListController");
    if (!listClass) return NO;
    for (UIViewController *vc in nav.viewControllers) if ([vc isKindOfClass:listClass]) return YES;
    return NO;
}
static BOOL JBOListHasListController(NSArray *vcs) {
    Class listClass=NSClassFromString(@"JBOListController");
    if (!listClass) return NO;
    for (UIViewController *vc in vcs) if ([vc isKindOfClass:listClass]) return YES;
    return NO;
}
static NSInteger JBOListIndex(UINavigationController *nav) {
    Class listClass=NSClassFromString(@"JBOListController");
    if (!listClass) return -1;
    NSArray *vcs=nav.viewControllers;
    for (NSUInteger i=0;i<vcs.count;i++) if ([[vcs objectAtIndex:i] isKindOfClass:listClass]) return (NSInteger)i;
    return -1;
}

static NSString *JBOCallerSummary(void) {
    NSArray<NSString *> *stack=[NSThread callStackSymbols];
    NSMutableString *out=[NSMutableString string];
    NSUInteger limit=MIN(stack.count,(NSUInteger)9);
    for (NSUInteger i=3;i<limit;i++) {
        NSString *line=[stack objectAtIndex:i] ?: @"?";
        if (line.length>90) line=[line substringToIndex:90];
        [out appendFormat:@"%@ ; ",line];
    }
    return out;
}

%group JBOStackGuard
%hook UINavigationController
- (void)setViewControllers:(NSArray *)controllers {
    if (NSThread.isMainThread && JBOStackHasListController(self) && !JBOListHasListController(controllers)) {
        JBOLogLine(@"RESET setViewControllers %lu -> %lu caller=%@",
            (unsigned long)self.viewControllers.count,(unsigned long)controllers.count,JBOCallerSummary());
        JBOResumeSchedule();
        return;
    }
    %orig;
}
- (void)setViewControllers:(NSArray *)controllers animated:(BOOL)animated {
    if (NSThread.isMainThread && JBOStackHasListController(self) && !JBOListHasListController(controllers)) {
        JBOLogLine(@"RESET setViewControllers:animated: %lu -> %lu caller=%@",
            (unsigned long)self.viewControllers.count,(unsigned long)controllers.count,JBOCallerSummary());
        JBOResumeSchedule();
        return;
    }
    %orig;
}
- (NSArray *)popToRootViewControllerAnimated:(BOOL)animated {
    if (NSThread.isMainThread && JBOStackHasListController(self)) {
        JBOLogLine(@"RESET popToRoot depth=%lu caller=%@",
            (unsigned long)self.viewControllers.count,JBOCallerSummary());
        NSArray *popped=%orig;
        JBOResumeSchedule();
        return popped;
    }
    return %orig;
}
- (NSArray *)popToViewController:(UIViewController *)controller animated:(BOOL)animated {
    NSInteger mine=JBOListIndex(self);
    if (NSThread.isMainThread && mine>0) {
        NSUInteger target=[self.viewControllers indexOfObjectIdenticalTo:controller];
        if (target!=NSNotFound && (NSInteger)target<mine) {
            JBOLogLine(@"RESET popTo target=%lu mine=%ld caller=%@",
                (unsigned long)target,(long)mine,JBOCallerSummary());
            NSArray *popped=%orig;
            JBOResumeSchedule();
            return popped;
        }
    }
    return %orig;
}
%end
%end
// Real depth needs a walk: the key window's root is not always a navigation
// controller in Preferences, so a bare class check reports -1.
static void JBOUncaught(NSException *exception) {
    JBOLogLine(@"CRASH name=%@ reason=%@",exception.name,exception.reason);
    NSArray<NSString *> *stack=exception.callStackSymbols;
    NSUInteger limit=MIN(stack.count,(NSUInteger)14);
    for (NSUInteger i=0;i<limit;i++) {
        NSString *line=[stack objectAtIndex:i] ?: @"?";
        if (line.length>100) line=[line substringToIndex:100];
        JBOLogLine(@"CRASH_AT %02lu %@",(unsigned long)i,line);
    }
}

static NSInteger JBOVisualDepth(NSString **topClass) {
    UIViewController *vc=UIApplication.sharedApplication.keyWindow.rootViewController;
    NSInteger depth=0; NSString *cls=@"-";
    for (NSInteger guard=0; guard<8 && vc; guard++) {
        cls=NSStringFromClass(vc.class);
        if ([vc isKindOfClass:UINavigationController.class]) {
            UINavigationController *nav=(UINavigationController *)vc;
            depth=MAX(depth,(NSInteger)nav.viewControllers.count);
            vc=nav.viewControllers.lastObject;
        } else if (vc.presentedViewController) {
            vc=vc.presentedViewController;
        } else if ([vc isKindOfClass:UITabBarController.class]) {
            vc=((UITabBarController *)vc).selectedViewController;
        } else {
            break;
        }
    }
    if (topClass) *topClass=cls;
    return depth;
}
%ctor {
    @autoreleasepool {
        NSOperatingSystemVersion v=NSProcessInfo.processInfo.operatingSystemVersion;
        BOOL supported=(v.majorVersion==15 || v.majorVersion==16 || (v.majorVersion==17 && (v.minorVersion<3 || (v.minorVersion==3 && v.patchVersion<=1))));
        Class root=NSClassFromString(@"PSUIPrefsListController");
        if (supported && root && [root isSubclassOfClass:PSListController.class]) {
            // Diagnostics: a resumed Settings that was killed and relaunched looks exactly
            // like a pop to the first page, so count process starts and note the stack.
            JBODiagBumpBoot();
            JBOLogLine(@"BOOT pid=%d",(int)getpid());
            [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                    NSString *cls=nil;
                    NSInteger depth=JBOVisualDepth(&cls);
                    JBODiagNoteActive(depth);
                    JBOLogLine(@"ACTIVE depth=%ld top=%@",(long)depth,cls);
                    JBOResumeAfterForeground();
                }];
            if (class_getInstanceMethod(PSListController.class,NSSelectorFromString(@"specifiersFromEntry:sourcePreferenceLoaderBundlePath:title:"))) { %init(JBONativeIdentity); }
            NSSetUncaughtExceptionHandler(&JBOUncaught);
            %init(JBOSettingsRoot);
            %init(JBOStackGuard);
        }
    }
}

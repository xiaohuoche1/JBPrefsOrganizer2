#import "JBOListController.h"
#import "JBOItemEditor.h"
#import "JBOEntryEditor.h"
#import "JBOCore.h"
#import "JBOSettingsController.h"
#import <Preferences/PSSpecifier.h>
#import <math.h>

static NSString *JBOUITrim(NSString *value) {
    return [value isKindOfClass:NSString.class]
        ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
}

static CGFloat JBOListClampRadius(CGFloat radius, CGSize size) {
    if (!isfinite(radius) || !isfinite(size.width) || !isfinite(size.height)) return 0;
    if (size.width <= 0 || size.height <= 0) return 0;
    CGFloat limit = MIN(size.width, size.height) / 2.0;
    return MAX(0, MIN(radius, limit));
}

static UIColor *JBOListAccent(BOOL applications) {
    return applications ? UIColor.systemBlueColor : UIColor.systemPurpleColor;
}

/// Translucent accent panel used by the list header; follows light/dark automatically.
@interface JBOListGlassPanel : UIView
@property (nonatomic) BOOL applications;
@end

@implementation JBOListGlassPanel {
    CAGradientLayer *_fill;
    CAGradientLayer *_sheen;
    CAShapeLayer *_border;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _fill = [CAGradientLayer layer];
        _fill.startPoint = CGPointMake(0, 0);
        _fill.endPoint = CGPointMake(1, 1);
        [self.layer addSublayer:_fill];
        _sheen = [CAGradientLayer layer];
        _sheen.startPoint = CGPointMake(0, 0);
        _sheen.endPoint = CGPointMake(0.3, 1);
        [self.layer addSublayer:_sheen];
        _border = [CAShapeLayer layer];
        _border.fillColor = UIColor.clearColor.CGColor;
        _border.lineWidth = 1;
        [self.layer addSublayer:_border];
        [self jboApplyColors];
    }
    return self;
}
- (void)setApplications:(BOOL)applications {
    _applications = applications;
    [self jboApplyColors];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat radius = JBOListClampRadius(22, self.bounds.size);
    self.layer.cornerRadius = radius;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    _fill.frame = self.bounds;
    _sheen.frame = CGRectMake(0, 0, self.bounds.size.width, MAX(0, self.bounds.size.height * 0.6));
    CGRect rect = CGRectInset(self.bounds, 0.5, 0.5);
    _border.path = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:JBOListClampRadius(22, rect.size)].CGPath;
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (previous.userInterfaceStyle != self.traitCollection.userInterfaceStyle) [self jboApplyColors];
}
- (void)jboApplyColors {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    UIColor *accent = JBOListAccent(self.applications);
    _fill.colors = dark
        ? @[(id)[accent colorWithAlphaComponent:0.22].CGColor, (id)[UIColor colorWithWhite:1 alpha:0.05].CGColor]
        : @[(id)[UIColor colorWithWhite:1 alpha:0.96].CGColor, (id)[accent colorWithAlphaComponent:0.12].CGColor];
    _fill.locations = @[@0, @1];
    _sheen.colors = dark
        ? @[(id)[UIColor colorWithWhite:1 alpha:0.12].CGColor, (id)[UIColor clearColor].CGColor]
        : @[(id)[UIColor colorWithWhite:1 alpha:0.55].CGColor, (id)[UIColor clearColor].CGColor];
    _border.strokeColor = (dark ? [UIColor colorWithWhite:1 alpha:0.16]
                               : [[UIColor whiteColor] colorWithAlphaComponent:0.85]).CGColor;
}
@end

/// Soft gradient behind the grouped table so the translucent header panel has depth.
@interface JBOListBackdropView : UIView
@property (nonatomic) BOOL applications;
@end

@implementation JBOListBackdropView {
    CAGradientLayer *_base;
    CAGradientLayer *_glow;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.clipsToBounds = YES;
        _base = [CAGradientLayer layer];
        _base.startPoint = CGPointMake(0, 0);
        _base.endPoint = CGPointMake(1, 1);
        [self.layer addSublayer:_base];
        _glow = [CAGradientLayer layer];
        _glow.type = kCAGradientLayerRadial;
        _glow.startPoint = CGPointMake(0.5, 0.5);
        _glow.endPoint = CGPointMake(1, 1);
        [self.layer addSublayer:_glow];
        [self jboApplyColors];
    }
    return self;
}
- (void)setApplications:(BOOL)applications {
    _applications = applications;
    [self jboApplyColors];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _base.frame = self.bounds;
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    _glow.frame = CGRectMake(-w * 0.35, -h * 0.35, w * 1.5, h * 1.0);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (previous.userInterfaceStyle != self.traitCollection.userInterfaceStyle) [self jboApplyColors];
}
- (void)jboApplyColors {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    UIColor *accent = JBOListAccent(self.applications);
    _base.colors = dark
        ? @[(id)[UIColor colorWithRed:0.05 green:0.05 blue:0.09 alpha:1].CGColor,
            (id)[UIColor colorWithRed:0.03 green:0.04 blue:0.07 alpha:1].CGColor]
        : @[(id)[UIColor colorWithRed:0.96 green:0.96 blue:1 alpha:1].CGColor,
            (id)[UIColor colorWithRed:0.96 green:0.97 blue:1 alpha:1].CGColor];
    _base.locations = @[@0, @1];
    _glow.colors = @[(id)[accent colorWithAlphaComponent:(dark ? 0.26 : 0.16)].CGColor,
                     (id)[UIColor clearColor].CGColor];
    _glow.locations = @[@0, @1];
}
@end

static void JBOUIReportError(UIViewController *host, NSString *message) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"未能保存"
            message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        if ([host.presentedViewController isKindOfClass:UIAlertController.class]) {
            [host dismissViewControllerAnimated:YES completion:^{
                [host presentViewController:alert animated:YES completion:nil];
            }];
        } else {
            [host presentViewController:alert animated:YES completion:nil];
        }
    });
}

/// App artwork comes from MobileIcons and costs a full render per icon, so rows ask
/// for a cached image first and the miss is filled in on the main run loop in small
/// steps. The old code rendered every visible icon inside cellForRow, which is what
/// kept the list blank for about a second after the push animation ended.
@protocol JBOIconObserver <NSObject>
- (void)jboIconDidLoadForKey:(NSString *)key;
@end

@interface JBOIconLoader : NSObject
+ (instancetype)sharedLoader;
- (UIImage *)iconForItem:(JBOItem *)item store:(JBOStore *)store placeholder:(NSString *)symbol;
- (void)observeController:(id<JBOIconObserver>)controller;
@end

@interface JBOIconLoader ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, UIImage *> *cache;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *stamps;
@property (nonatomic, strong) NSMutableArray<JBOItem *> *queue;
@property (nonatomic) BOOL pumping;
@property (nonatomic, weak) id<JBOIconObserver> observer;
@end

@implementation JBOIconLoader
+ (instancetype)sharedLoader {
    static JBOIconLoader *loader; static dispatch_once_t once;
    dispatch_once(&once, ^{ loader=[self new]; loader.cache=[NSMutableDictionary dictionary];
        loader.queue=[NSMutableArray array]; loader.stamps=[NSMutableDictionary dictionary]; });
    return loader;
}
- (UIImage *)iconForItem:(JBOItem *)item store:(JBOStore *)store placeholder:(NSString *)symbol {
    if (!item.key.length) return [UIImage systemImageNamed:symbol];
    NSData *custom = [store customIconDataForKey:item.key];
    NSUInteger stamp = custom ? custom.hash : 0;
    UIImage *cached = self.cache[item.key];
    if (cached && self.stamps[item.key].unsignedIntegerValue == stamp) return cached;
    if (cached) { [self.cache removeObjectForKey:item.key]; [self.stamps removeObjectForKey:item.key]; }
    UIImage *ready = [store fastIconForItem:item];
    if (ready) { self.cache[item.key] = ready; self.stamps[item.key] = @(stamp); return ready; }
    if (![self.queue containsObject:item]) [self.queue addObject:item];
    [self pump];
    return [UIImage systemImageNamed:symbol];
}
- (void)observeController:(id<JBOIconObserver>)controller { if (controller) self.observer = controller; }
- (void)pump {
    if (self.pumping || !self.queue.count) return;
    self.pumping = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ [self pumpStep]; });
}
- (void)pumpStep {
    NSUInteger budget = 2;
    while (budget-- > 0 && self.queue.count) {
        JBOItem *item = self.queue.firstObject;
        [self.queue removeObjectAtIndex:0];
        UIImage *image = item.originalIcon;
        if (!image) continue;
        self.cache[item.key] = image; self.stamps[item.key] = @0;
        id<JBOIconObserver> observer = self.observer;
        [observer jboIconDidLoadForKey:item.key];
    }
    if (self.queue.count) dispatch_async(dispatch_get_main_queue(), ^{ [self pumpStep]; });
    else self.pumping = NO;
}
@end

@interface JBOFavoriteButton : UIButton
@property (nonatomic, copy) NSString *itemKey;
@end
@implementation JBOFavoriteButton
@end

/// Remember the native accessory so editing/reuse never leaves a star over the reorder grip.
@interface JBOFavoriteAccessory : UIView
@property (nonatomic, strong) UIView *originalView;
@property (nonatomic) UITableViewCellAccessoryType originalType;
@end
@implementation JBOFavoriteAccessory
@end

@interface JBOListController () <UITableViewDataSource, UITableViewDelegate, UISearchControllerDelegate,
    UISearchResultsUpdating, JBOIconObserver>
@property (nonatomic, strong) UITableView *jboTableView;
@property (nonatomic, strong) UISegmentedControl *jboModes;
@property (nonatomic, strong) UISearchController *jboSearch;
@property (nonatomic, strong) UIView *jboHeader;
@property (nonatomic, strong) UIView *jboOverview;
@property (nonatomic, strong) UILabel *jboOverviewTitle;
@property (nonatomic, strong) UILabel *jboSummary;
@property (nonatomic, strong) UIImageView *jboOverviewIcon;
@property (nonatomic) BOOL jboLayingOutHeader;
@property (nonatomic, strong) UILabel *jboHint;
@property (nonatomic, strong) UIBarButtonItem *jboEditButton;
@property (nonatomic, strong) UIBarButtonItem *jboMoreButton;
@property (nonatomic, strong) NSMutableArray<JBOItem *> *jboVisibleItems;
@property (nonatomic, copy) NSString *jboQuery;
@property (nonatomic) BOOL jboShowingAll;
@property (nonatomic) BOOL jboNeedsReload;
@property (nonatomic) BOOL jboItemsLoaded;
@property (nonatomic) NSUInteger jboBuiltRevision;
@property (nonatomic) BOOL jboReloadScheduled;
@property (nonatomic, copy) void (^jboPendingPresentation)(void);
@end

@implementation JBOListController
+ (instancetype)sharedPageForApplications:(BOOL)applications {
    if (applications) {
        static JBOListController *apps;
        if (!apps) { apps=[self new]; apps.applications=YES; }
        return apps;
    }
    static JBOListController *plugins;
    if (!plugins) plugins=[self new];
    return plugins;
}

+ (void)jboScheduleWarmUpForSize:(CGSize)size {
    if (size.width < 1 || size.height < 1) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        JBOListController *plugins=[self sharedPageForApplications:NO];
        [plugins jboWarmWithSize:size];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            JBOListController *apps=[self sharedPageForApplications:YES];
            [apps jboWarmWithSize:size];
        });
    });
}

- (void)jboWarmWithSize:(CGSize)size {
    if (size.width < 1 || size.height < 1) return;
    [self loadViewIfNeeded];
    CGRect frame=CGRectMake(0,0,size.width,size.height);
    if (!CGRectEqualToRect(self.view.frame, frame)) self.view.frame=frame;
    [self.jboTable layoutIfNeeded];
    self.jboNeedsReload=NO;
}

- (void)jboResetForPresentation {
    if (self.jboSearch.isActive) self.jboSearch.active=NO;
    self.jboQuery=nil;
    if (self.isEditing) [self setEditing:NO animated:NO];
    if (self.jboBuiltRevision != self.jboCatalog.revision || !self.jboVisibleItems.count)
        [self jboRebuildVisibleItems];
    [self jboUpdateChrome];
    CGFloat top=-self.jboTable.adjustedContentInset.top;
    if (self.jboTable.contentOffset.y < top - 1) [self.jboTable setContentOffset:CGPointMake(0, top) animated:NO];
}

- (JBOStore *)jboStore { return self.applications ? [JBOStore applicationStore] : [JBOStore sharedStore]; }
- (JBOCatalog *)jboCatalog { return self.applications ? [JBOCatalog applicationCatalog] : [JBOCatalog sharedCatalog]; }

- (UITableView *)jboTable { return self.jboTableView; }

- (void)loadView {
    self.jboTableView=[[UITableView alloc] initWithFrame:UIScreen.mainScreen.bounds style:UITableViewStyleInsetGrouped];
    self.jboTableView.dataSource=self; self.jboTableView.delegate=self;
    self.jboTableView.rowHeight=UITableViewAutomaticDimension;
    self.jboTableView.estimatedRowHeight=56;
    self.jboTableView.backgroundColor=UIColor.clearColor;
    JBOListBackdropView *backdrop=[[JBOListBackdropView alloc] initWithFrame:UIScreen.mainScreen.bounds];
    backdrop.applications=self.applications;
    self.jboTableView.backgroundView=backdrop;
    self.jboTableView.tintColor=JBOListAccent(self.applications);
    self.jboTableView.sectionHeaderTopPadding=8;
    self.view=self.jboTableView;
}

- (BOOL)jboSearching {
    return self.jboSearch.isActive || JBOUITrim(self.jboQuery).length > 0;
}

- (NSString *)jboNameForItem:(JBOItem *)item {
    NSString *name = JBOUITrim([self.jboStore displayNameForItem:item]);
    if (!name.length) name = JBOUITrim(item.originalName);
    if (!name.length) name = JBOUITrim(item.specifier.name);
    return name.length ? name : (item.key.length ? item.key : (self.applications ? @"未命名应用" : @"未命名插件"));
}

- (void)jboIconDidLoadForKey:(NSString *)key {
    if (!self.jboItemsLoaded || !key.length || !self.isViewLoaded || !self.view.window) return;
    NSUInteger row=[self.jboVisibleItems indexOfObjectPassingTest:^BOOL(JBOItem *item, NSUInteger idx, BOOL *stop) {
        return [item.key isEqual:key];
    }];
    if (row==NSNotFound) return;
    NSIndexPath *path=[NSIndexPath indexPathForRow:(NSInteger)row inSection:0];
    if ([[self jboTable].indexPathsForVisibleRows containsObject:path])
        [[self jboTable] reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone];
}

- (void)jboRebuildVisibleItems {
    JBOStore *store=self.jboStore;
    NSArray<JBOItem *> *items=[store orderedItems:self.jboCatalog.items favoritesOnly:!self.jboShowingAll];
    self.jboBuiltRevision=self.jboCatalog.revision;
    self.jboVisibleItems=[NSMutableArray array];
    NSString *query=JBOUITrim(self.jboQuery);
    for (JBOItem *item in items) {
        if (!item.key.length || !item.specifier || !item.nativeOwner) continue;
        NSString *name=[self jboNameForItem:item];
        if (query.length && ![name localizedCaseInsensitiveContainsString:query] &&
            ![item.originalName localizedCaseInsensitiveContainsString:query] &&
            ![item.key localizedCaseInsensitiveContainsString:query]) continue;
        [self.jboVisibleItems addObject:item];
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section==0 ? self.jboVisibleItems.count : 0;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.jboStore.entryDisplayName;
    self.jboShowingAll = !self.jboStore.favoriteKeys.count;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.navigationItem.backButtonTitle = @"归类";
    self.view.tintColor = JBOListAccent(self.applications);
    self.definesPresentationContext = YES;
    self.jboSearch = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.jboSearch.searchResultsUpdater = self;
    self.jboSearch.delegate = self;
    self.jboSearch.obscuresBackgroundDuringPresentation = NO;
    self.jboSearch.hidesNavigationBarDuringPresentation = NO;
    self.jboSearch.searchBar.placeholder = (self.applications ? @"搜索应用名称、原名" : @"搜索插件名称、原名");
    self.navigationItem.searchController = self.jboSearch;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.jboEditButton = [[UIBarButtonItem alloc] initWithTitle:@"编辑" style:UIBarButtonItemStylePlain
        target:self action:@selector(jboToggleEditing)];
    __weak typeof(self) weakSelf = self;
    UIAction *controls=[UIAction actionWithTitle:@"归类开关…" image:[UIImage systemImageNamed:@"switch.2"] identifier:nil handler:^(__kindof UIAction *action) {
        [weakSelf jboPerformWithoutSearch:^{ [weakSelf.navigationController pushViewController:[JBOSettingsController new] animated:YES]; }];
    }];
    UIAction *appearance = [UIAction actionWithTitle:@"入口名称与图标…" image:[UIImage systemImageNamed:@"paintbrush.pointed"]
        identifier:nil handler:^(__kindof UIAction *action) { [weakSelf jboPresentEntryEditor]; }];
    UIAction *sponsor=[UIAction actionWithTitle:@"赞助一下（喝杯饮料）" image:[UIImage systemImageNamed:@"cup.and.saucer"] identifier:nil handler:^(__kindof UIAction *action) {
        [weakSelf jboPerformWithoutSearch:^{ [weakSelf showSponsor]; }];
    }];
    UIAction *qq=[UIAction actionWithTitle:@"加入 QQ 群" image:[UIImage systemImageNamed:@"person.2"] identifier:nil handler:^(__kindof UIAction *action) {
        [weakSelf joinQQGroup];
    }];
    UIMenu *support=[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[sponsor,qq]];
    UIAction *reset = [UIAction actionWithTitle:@"恢复全部默认…" image:[UIImage systemImageNamed:@"arrow.counterclockwise"]
        identifier:nil handler:^(__kindof UIAction *action) { [weakSelf jboConfirmResetAll]; }];
    reset.attributes = UIMenuElementAttributesDestructive;
    self.jboMoreButton = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"]
        menu:[UIMenu menuWithTitle:@"" children:@[controls, appearance, support, reset]]];
    self.jboMoreButton.accessibilityLabel = @"更多操作";
    self.navigationItem.rightBarButtonItems = @[self.jboEditButton, self.jboMoreButton];
    [self jboConfigureHeader];
    // Rows are built up front again: with icon rendering moved off the row path the
    // rebuild is a cheap sort, and deferring it only made the list look empty.
    self.jboItemsLoaded = YES;
    [self jboRebuildVisibleItems];
    self.jboNeedsReload = YES;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(jboModelChanged:) name:JBOCatalogDidChangeNotification object:self.jboCatalog];
    [center addObserver:self selector:@selector(jboModelChanged:) name:JBOStoreDidChangeNotification object:self.jboStore];
    [self jboUpdateChrome];
    [self jboUpdateEmptyState];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // A warmed page already holds live rows; only a cold page needs the deferred fill.
    if (!self.jboItemsLoaded) self.jboNeedsReload = YES;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

#pragma mark - Header, coalesced reloads, empty states

- (void)jboConfigureHeader {
    self.jboModes = [[UISegmentedControl alloc] initWithItems:@[@"常用", @"全部"]];
    self.jboModes.selectedSegmentIndex = self.jboShowingAll ? 1 : 0;
    [self.jboModes setTitleTextAttributes:@{NSFontAttributeName:[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]} forState:UIControlStateNormal];
    self.jboModes.accessibilityLabel = (self.applications ? @"应用列表范围" : @"插件列表范围");
    [self.jboModes addTarget:self action:@selector(jboModeChanged:) forControlEvents:UIControlEventValueChanged];
    self.jboHint = [[UILabel alloc] init];
    self.jboHint.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.jboHint.adjustsFontForContentSizeCategory = YES;
    self.jboHint.textColor = UIColor.secondaryLabelColor;
    self.jboHint.numberOfLines = 0;
    self.jboHint.textAlignment = NSTextAlignmentNatural;
    self.jboHeader = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 208)];
    JBOListGlassPanel *panel = [JBOListGlassPanel new];
    panel.applications = self.applications;
    self.jboOverview = panel;
    self.jboOverview.clipsToBounds = YES;
    self.jboOverviewTitle = [UILabel new];
    self.jboOverviewTitle.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle3];
    self.jboOverviewTitle.adjustsFontForContentSizeCategory = YES;
    self.jboOverviewTitle.numberOfLines = 0;
    self.jboOverviewTitle.textAlignment = NSTextAlignmentNatural;
    self.jboOverviewTitle.accessibilityTraits |= UIAccessibilityTraitHeader;
    self.jboSummary = [UILabel new];
    self.jboSummary.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.jboSummary.adjustsFontForContentSizeCategory = YES;
    self.jboSummary.textColor = UIColor.secondaryLabelColor;
    self.jboSummary.numberOfLines = 0;
    self.jboSummary.textAlignment = NSTextAlignmentNatural;
    UIImage *panelIcon=[UIImage imageWithContentsOfFile:JBOJBPath(self.applications
        ? @"/Library/Application Support/JBOOrganizer/Apps@3x.png"
        : @"/Library/Application Support/JBOOrganizer/Plugins@3x.png")];
    self.jboOverviewIcon = [[UIImageView alloc] initWithImage:panelIcon];
    if (!self.jboOverviewIcon.image) self.jboOverviewIcon.image = [UIImage systemImageNamed:@"square.grid.2x2.fill"];
    self.jboOverviewIcon.contentMode = UIViewContentModeScaleAspectFit;
    self.jboOverviewIcon.tintColor = JBOListAccent(self.applications);
    self.jboOverviewIcon.layer.cornerRadius = 10;
    self.jboOverviewIcon.layer.cornerCurve = kCACornerCurveContinuous;
    self.jboOverviewIcon.clipsToBounds = YES;
    for (UIView *child in @[self.jboOverviewIcon,self.jboOverviewTitle,self.jboSummary]) [self.jboOverview addSubview:child];
    self.jboOverview.accessibilityElements = @[self.jboOverviewTitle,self.jboSummary];
    [self.jboHeader addSubview:self.jboOverview];
    [self.jboOverview addSubview:self.jboModes];
    [self.jboHeader addSubview:self.jboHint];
    UITableView *table = [self jboTable];
    table.tableHeaderView = self.jboHeader;
    table.allowsSelectionDuringEditing = NO;
    table.allowsMultipleSelectionDuringEditing = NO;
    table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.jboItemsLoaded) {
        self.jboItemsLoaded = YES;
        [self jboRebuildVisibleItems];
    }
    if (self.jboNeedsReload) [self jboRequestReload];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UITableView *table = [self jboTable];
    if (!self.jboHeader || table.bounds.size.width < 1 || self.jboLayingOutHeader) return;
    self.jboLayingOutHeader = YES;
    CGFloat width = table.bounds.size.width;
    CGFloat left = MAX(20.0, table.safeAreaInsets.left + 16.0);
    CGFloat right = MAX(20.0, table.safeAreaInsets.right + 16.0);
    CGFloat available = MAX(1, width - left - right);
    BOOL rtl = self.view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL iconHidden = self.jboOverviewIcon.hidden;
    CGFloat textWidth = MAX(1, available - (iconHidden ? 32 : 88));
    CGFloat titleHeight = ceil([self.jboOverviewTitle sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height);
    CGFloat summaryHeight = ceil([self.jboSummary sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height);
    CGFloat bodyHeight = titleHeight + 5 + summaryHeight;
    UIFont *segmentFont = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    CGFloat segmentHeight = MAX(36, ceil(segmentFont.lineHeight + 12));
    CGFloat cardHeight = MAX(120, 22 + bodyHeight + 14 + segmentHeight + 14);
    self.jboOverview.frame = CGRectMake(left, 8, available, cardHeight);
    self.jboOverviewIcon.frame = CGRectMake(rtl ? available - 52 : 16, 22, 40, 40);
    CGFloat textX = (rtl || iconHidden) ? 16 : 72;
    CGFloat textY = 22;
    self.jboOverviewTitle.frame = CGRectMake(textX, textY, textWidth, titleHeight);
    self.jboSummary.frame = CGRectMake(textX, textY + titleHeight + 5, textWidth, summaryHeight);
    self.jboModes.frame = CGRectMake(16, cardHeight - segmentHeight - 14,
        MAX(1, available - 32), segmentHeight);
    CGFloat hintWidth = MAX(1, available - 4);
    CGFloat hintHeight = ceil([self.jboHint sizeThatFits:CGSizeMake(hintWidth, CGFLOAT_MAX)].height);
    CGFloat hintY = 8 + cardHeight + 14;
    self.jboHint.frame = CGRectMake(left + 2, hintY, hintWidth, hintHeight);
    CGFloat height = hintY + hintHeight + 10;
    if (fabs(self.jboHeader.bounds.size.height - height) > 0.5 ||
        fabs(self.jboHeader.bounds.size.width - width) > 0.5) {
        self.jboHeader.frame = CGRectMake(0, 0, width, height);
        table.tableHeaderView = self.jboHeader;
    }
    self.jboLayingOutHeader = NO;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (![previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) {
        self.jboHint.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        self.jboOverviewTitle.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
        self.jboSummary.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        [self.jboModes setTitleTextAttributes:@{NSFontAttributeName:[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]} forState:UIControlStateNormal];
        if (self.isViewLoaded) [self.view setNeedsLayout];
    }
}

- (void)jboModelChanged:(NSNotification *)notification {
    // Store commits and catalog refresh post synchronously. Never reload UIKit in that stack.
    [self jboRequestReload];
}

- (void)jboRequestReload {
    if (!NSThread.isMainThread) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf jboRequestReload]; });
        return;
    }
    self.jboNeedsReload = YES;
    if (self.jboReloadScheduled) return;
    self.jboReloadScheduled = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf jboFlushReload]; });
}

- (void)jboFlushReload {
    self.jboReloadScheduled = NO;
    if (!self.jboNeedsReload || !self.isViewLoaded || !self.view.window) return;
    UITableView *table = [self jboTable];
    if (table.hasUncommittedUpdates || table.isTracking || table.isDragging || table.isDecelerating) {
        self.jboReloadScheduled = YES;
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)),
            dispatch_get_main_queue(), ^{ [weakSelf jboFlushReload]; });
        return;
    }
    self.jboNeedsReload = NO;
    [self jboRebuildVisibleItems];
    [table reloadData];
    [self jboUpdateChrome];
    [self jboUpdateEmptyState];
}

- (void)jboUpdateChrome {
    BOOL searching = [self jboSearching];
    self.jboEditButton.title = self.isEditing ? @"完成" : @"编辑";
    self.jboEditButton.style = self.isEditing ? UIBarButtonItemStyleDone : UIBarButtonItemStylePlain;
    self.jboEditButton.enabled = !searching && self.jboVisibleItems.count > 0;
    self.jboModes.enabled = !self.isEditing;
    self.jboMoreButton.enabled = !self.isEditing;
    NSUInteger total = 0, favorites = 0;
    JBOStore *store = self.jboStore;
    self.title = store.entryDisplayName;
    self.jboOverviewIcon.image = store.entryIcon;
    self.jboOverviewIcon.hidden = store.entryIconHidden;
    for (JBOItem *item in self.jboCatalog.items) {
        if (!item.key.length || !item.specifier || !item.nativeOwner) continue;
        total++; if ([store isFavorite:item.key]) favorites++;
    }
    self.jboOverviewTitle.text = [NSString stringWithFormat:(self.applications ? @"%lu 个应用" : @"%lu 个插件"), (unsigned long)total];
    self.jboSummary.text = [NSString stringWithFormat:@"%lu 个常用 · 让设置井然有序", (unsigned long)favorites];
    self.jboHint.text = searching ? [NSString stringWithFormat:@"找到 %lu 个结果；支持原名与自定义名称。", (unsigned long)self.jboVisibleItems.count] :
        (self.isEditing ? @"拖动右侧手柄调整顺序，调整会自动保存。" :
        @"点星标收藏 · 左滑编辑名称与图标");
    [self.view setNeedsLayout];
}

- (void)jboUpdateEmptyState {
    if (!self.jboItemsLoaded) return;
    UITableView *table = [self jboTable];
    if (self.jboVisibleItems.count) { table.backgroundView = nil; return; }
    NSString *title;
    NSString *message;
    if (JBOUITrim(self.jboQuery).length) {
        title = (self.applications ? @"没有匹配的应用" : @"没有匹配的插件");
        message = @"试试其他名称，或清除搜索条件。";
    } else if (!self.jboShowingAll && self.jboCatalog.items.count) {
        title = (self.applications ? @"还没有常用应用" : @"还没有常用插件");
        message = (self.applications ? @"切换到「全部」，点应用右侧星标即可加入常用。" : @"切换到「全部」，点插件右侧星标即可加入常用。");
    } else {
        title = (self.applications ? @"暂未发现应用入口" : @"暂未发现插件入口");
        message = (self.applications ? @"这里只显示设置首页中可确认已安装的第三方应用。请返回首页等待应用载入后重试。" : @"这里只显示已注册的插件设置。");
    }
    UIView *empty = [[UIView alloc] init];
    UIImageView *image = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:
        (JBOUITrim(self.jboQuery).length ? @"magnifyingglass" : @"star")]];
    image.tintColor = UIColor.systemIndigoColor;
    image.contentMode = UIViewContentModeScaleAspectFit;
    [image.heightAnchor constraintEqualToConstant:32].active = YES;
    UILabel *heading = [[UILabel alloc] init];
    heading.text = title;
    heading.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    heading.adjustsFontForContentSizeCategory = YES;
    heading.textAlignment = NSTextAlignmentCenter;
    heading.numberOfLines = 0;
    UILabel *body = [[UILabel alloc] init];
    body.text = message;
    body.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    body.adjustsFontForContentSizeCategory = YES;
    body.textColor = UIColor.secondaryLabelColor;
    body.textAlignment = NSTextAlignmentCenter;
    body.numberOfLines = 0;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[image, heading, body]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [empty addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:empty.layoutMarginsGuide.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:empty.layoutMarginsGuide.trailingAnchor constant:-20],
        [stack.centerYAnchor constraintEqualToAnchor:empty.centerYAnchor constant:35]
    ]];
    table.backgroundView = empty;
}

- (void)jboModeChanged:(UISegmentedControl *)sender {
    self.jboShowingAll = sender.selectedSegmentIndex == 1;
    [self jboRequestReload];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    if (self.isEditing) [self setEditing:NO animated:NO];
    self.jboQuery = searchController.searchBar.text ?: @"";
    [self jboUpdateChrome];
    [self jboRequestReload];
}

- (void)willPresentSearchController:(UISearchController *)searchController {
    if (self.isEditing) [self setEditing:NO animated:NO];
    [self jboUpdateChrome];
}

- (void)didDismissSearchController:(UISearchController *)searchController {
    self.jboQuery = @"";
    [self jboUpdateChrome];
    [self jboRequestReload];
    void (^pending)(void) = self.jboPendingPresentation;
    self.jboPendingPresentation = nil;
    if (pending) pending();
}

- (void)jboPerformWithoutSearch:(void (^)(void))action {
    if (self.jboSearch.isActive) {
        self.jboPendingPresentation = action;
        self.jboSearch.active = NO;
    } else {
        action();
    }
}

#pragma mark - Native cells, favorite accessory, reorder

- (JBOItem *)jboItemAtIndexPath:(NSIndexPath *)path {
    if (path.section != 0 || path.row < 0 || path.row >= (NSInteger)self.jboVisibleItems.count) return nil;
    return self.jboVisibleItems[(NSUInteger)path.row];
}

- (void)jboDecorateCell:(UITableViewCell *)cell item:(JBOItem *)item {
    if ([cell.accessoryView isKindOfClass:JBOFavoriteAccessory.class]) {
        JBOFavoriteAccessory *old = (id)cell.accessoryView;
        cell.accessoryView = old.originalView;
        cell.accessoryType = old.originalType;
    }
    cell.editingAccessoryView = nil;
    cell.editingAccessoryType = UITableViewCellAccessoryNone;
    cell.showsReorderControl = ![self jboSearching];
    if (self.isEditing || !item) return;
    UIView *nativeView = cell.accessoryView;
    UITableViewCellAccessoryType nativeType = cell.accessoryType;
    CGFloat nativeWidth = nativeView ? MAX(20, nativeView.bounds.size.width) :
        (nativeType == UITableViewCellAccessoryNone ? 0 : 12);
    JBOFavoriteAccessory *accessory = [[JBOFavoriteAccessory alloc] initWithFrame:
        CGRectMake(0, 0, 44 + (nativeWidth ? nativeWidth + 8 : 0), 44)];
    accessory.originalView = nativeView;
    accessory.originalType = nativeType;
    JBOFavoriteButton *star = [JBOFavoriteButton buttonWithType:UIButtonTypeSystem];
    star.frame = CGRectMake(0, 0, 44, 44);
    star.itemKey = item.key;
    BOOL favorite = [self.jboStore isFavorite:item.key];
    [star setImage:[UIImage systemImageNamed:favorite ? @"star.fill" : @"star"] forState:UIControlStateNormal];
    [star setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19
        weight:UIImageSymbolWeightSemibold] forImageInState:UIControlStateNormal];
    star.tintColor = favorite ? JBOListAccent(self.applications) : UIColor.secondaryLabelColor;
    star.accessibilityLabel = [NSString stringWithFormat:@"%@，%@", [self jboNameForItem:item], favorite ? @"取消常用" : @"加入常用"];
    [star addTarget:self action:@selector(jboFavoriteTapped:) forControlEvents:UIControlEventTouchUpInside];
    [accessory addSubview:star];
    if (nativeView) {
        nativeView.frame = CGRectMake(52, (44 - nativeView.bounds.size.height) / 2,
                                      nativeWidth, nativeView.bounds.size.height);
        [accessory addSubview:nativeView];
    } else if (nativeWidth) {
        NSString *symbol = nativeType == UITableViewCellAccessoryCheckmark ? @"checkmark" : @"chevron.right";
        UIImage *image = [[UIImage systemImageNamed:symbol] imageFlippedForRightToLeftLayoutDirection];
        UIImageView *chevron = [[UIImageView alloc] initWithImage:image];
        chevron.frame = CGRectMake(52, 14, nativeWidth, 16);
        chevron.contentMode = UIViewContentModeScaleAspectFit;
        chevron.tintColor = UIColor.tertiaryLabelColor;
        [accessory addSubview:chevron];
    }
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.accessoryView = accessory;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=[tableView dequeueReusableCellWithIdentifier:@"JBOPlugin"];
    if (!cell) cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"JBOPlugin"];
    JBOItem *item=[self jboItemAtIndexPath:path];
    UIListContentConfiguration *content=[UIListContentConfiguration cellConfiguration];
    content.text=[self jboNameForItem:item];
    content.textProperties.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    content.textProperties.numberOfLines=0;
    content.directionalLayoutMargins=NSDirectionalEdgeInsetsMake(12,16,12,8);
    content.imageToTextPadding=14;
    JBOIconLoader *icons=[JBOIconLoader sharedLoader];
    [icons observeController:self];
    content.image=[icons iconForItem:item store:self.jboStore
        placeholder:(self.applications ? @"app.fill" : @"puzzlepiece.extension.fill")];
    content.imageProperties.maximumSize=CGSizeMake(34,34);
    content.imageProperties.reservedLayoutSize=CGSizeMake(34,34);
    content.imageProperties.cornerRadius=9;
    NSString *shownName=[self jboNameForItem:item];
    NSString *originalName=item.originalName ?: @"";
    NSString *secondaryText=(originalName.length && ![shownName isEqualToString:originalName])
        ? [@"原名 " stringByAppendingString:originalName] : nil;
    if (secondaryText.length) {
        content.secondaryText=secondaryText;
        content.secondaryTextProperties.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        content.secondaryTextProperties.color=UIColor.secondaryLabelColor;
        content.secondaryTextProperties.numberOfLines=1;
    }
    cell.contentConfiguration=content;
    cell.accessoryView=nil; cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
    [self jboDecorateCell:cell item:item];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    JBOItem *item=[self jboItemAtIndexPath:path];
    if (self.isEditing || !item) return;
    [tableView deselectRowAtIndexPath:path animated:YES];
    __weak typeof(self) weakSelf=self;
    [self jboPerformWithoutSearch:^{
        JBOListController *host=weakSelf; PSListController *owner=item.nativeOwner;
        if (!host || !owner || host.presentedViewController) return;
        // Real owner + real retained native row: Apple/PreferenceLoader decide every
        // lazy load, target/action, loadAction, detail controller, and push exactly once.
        (void)owner.specifiers;
        NSIndexPath *nativePath=[owner indexPathForSpecifier:item.specifier];
        UITableView *nativeTable=[owner respondsToSelector:@selector(table)] ? owner.table : nil;
        if (![nativeTable isKindOfClass:UITableView.class] && [owner respondsToSelector:@selector(tableView)]) nativeTable=owner.tableView;
        if (!nativePath || ![nativeTable isKindOfClass:UITableView.class]) {
            JBOUIReportError(host,@"原设置入口已更新，请返回设置首页后重新进入归类。"); return;
        }
        [owner tableView:nativeTable didSelectRowAtIndexPath:nativePath];
    }];
}

- (void)jboSetFavorite:(BOOL)favorite key:(NSString *)key {
    if (![self.jboStore setFavorite:favorite forKey:key]) {
        JBOUIReportError(self, @"收藏状态未能写入。请检查偏好目录权限后重试；原收藏状态保留。");
    }
    [self jboRequestReload];
}

- (void)jboFavoriteTapped:(JBOFavoriteButton *)sender {
    if (self.isEditing || !sender.itemKey.length) return;
    [self jboSetFavorite:![self.jboStore isFavorite:sender.itemKey] key:sender.itemKey];
}

- (void)jboToggleEditing {
    [self setEditing:!self.isEditing animated:YES];
}

- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
    if (editing && ([self jboSearching] || self.jboVisibleItems.count < 1)) return;
    [super setEditing:editing animated:animated];
    UITableView *table = [self jboTable];
    if (table.isEditing != editing) [table setEditing:editing animated:animated];
    for (NSIndexPath *path in table.indexPathsForVisibleRows) {
        [self jboDecorateCell:[table cellForRowAtIndexPath:path] item:[self jboItemAtIndexPath:path]];
    }
    [self jboUpdateChrome];
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)path {
    return [self jboItemAtIndexPath:path] != nil;
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)path {
    return UITableViewCellEditingStyleNone;
}

- (BOOL)tableView:(UITableView *)tableView shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)path {
    return NO;
}

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)path {
    return self.isEditing && ![self jboSearching] && [self jboItemAtIndexPath:path] != nil;
}

- (NSIndexPath *)tableView:(UITableView *)tableView targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)source
      toProposedIndexPath:(NSIndexPath *)proposed {
    if (![self tableView:tableView canMoveRowAtIndexPath:source] || proposed.section != source.section ||
        ![self jboItemAtIndexPath:proposed]) return source;
    return proposed;
}

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)source toIndexPath:(NSIndexPath *)destination {
    if (source.section != 0 || destination.section != 0 || [self jboSearching] ||
        ![self jboItemAtIndexPath:source] || ![self jboItemAtIndexPath:destination] ||
        source.row == destination.row) { [self jboRequestReload]; return; }
    JBOItem *item = self.jboVisibleItems[(NSUInteger)source.row];
    [self.jboVisibleItems removeObjectAtIndex:(NSUInteger)source.row];
    [self.jboVisibleItems insertObject:item atIndex:(NSUInteger)destination.row];
    // UIKit already moved the presentation row. Never mutate native Preferences rows.
    NSMutableArray<NSString *> *keys = [NSMutableArray arrayWithCapacity:self.jboVisibleItems.count];
    for (JBOItem *visible in self.jboVisibleItems) [keys addObject:visible.key];
    if (![self.jboStore saveOrder:keys favoritesOnly:!self.jboShowingAll]) {
        JBOUIReportError(self, @"排序未能写入，列表将恢复已保存的顺序。请检查偏好目录权限后重试。");
    }
    // Synchronous model notifications only enqueue the same safe, coalesced refresh.
    [self jboRequestReload];
}

#pragma mark - Per-item menus and resets

- (void)showSponsor {
    if (self.presentedViewController || !self.view.window) return;
    UIImage *image=[UIImage imageWithContentsOfFile:JBOJBPath(@"/Library/Application Support/JBOOrganizer/SponsorQR.png")];
    if (!image) { JBOUIReportError(self,@"未找到收款码，请重新安装完整安装包。"); return; }
    UIViewController *vc=[UIViewController new];
    vc.modalPresentationStyle=UIModalPresentationOverFullScreen;
    vc.modalTransitionStyle=UIModalTransitionStyleCrossDissolve;
    UIView *root=vc.view;
    root.backgroundColor=[UIColor colorWithWhite:0 alpha:0.55];
    root.accessibilityViewIsModal=YES;
    __weak UIViewController *panel=vc;
    UIAction *dismiss=[UIAction actionWithHandler:^(__kindof UIAction *action) {
        [panel dismissViewControllerAnimated:YES completion:nil];
    }];
    UIControl *backdrop=[[UIControl alloc] initWithFrame:root.bounds];
    backdrop.autoresizingMask=UIViewAutoresizingFlexibleHeight|UIViewAutoresizingFlexibleWidth;
    backdrop.isAccessibilityElement=NO;
    [backdrop addAction:dismiss forControlEvents:UIControlEventTouchUpInside];
    [root addSubview:backdrop];
    UIView *card=[UIView new]; card.backgroundColor=UIColor.secondarySystemBackgroundColor;
    card.layer.cornerRadius=16; card.clipsToBounds=YES;
    card.translatesAutoresizingMaskIntoConstraints=NO; [root addSubview:card];
    UILabel *title=[UILabel new]; title.text=@"赞助一下（喝杯饮料）";
    title.font=[UIFont boldSystemFontOfSize:17]; title.textAlignment=NSTextAlignmentCenter;
    title.accessibilityTraits=UIAccessibilityTraitHeader;
    UIImageView *qr=[[UIImageView alloc] initWithImage:image];
    qr.contentMode=UIViewContentModeScaleAspectFit; qr.clipsToBounds=YES; qr.layer.cornerRadius=8;
    qr.isAccessibilityElement=YES; qr.accessibilityLabel=@"微信收款码";
    [qr setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisVertical];
    [qr setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UILabel *hint=[UILabel new]; hint.text=@"微信扫一扫上面的二维码即可赞助，也可以截图后从相册选图付款";
    hint.font=[UIFont systemFontOfSize:13]; hint.textColor=UIColor.secondaryLabelColor;
    hint.numberOfLines=0; hint.textAlignment=NSTextAlignmentCenter;
    UIButton *close=[UIButton buttonWithType:UIButtonTypeSystem];
    [close setTitle:@"关闭" forState:UIControlStateNormal]; close.titleLabel.font=[UIFont systemFontOfSize:15];
    [close addAction:[UIAction actionWithHandler:^(__kindof UIAction *action) {
        [panel dismissViewControllerAnimated:YES completion:nil];
    }] forControlEvents:UIControlEventTouchUpInside];
    UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[title,qr,hint,close]];
    stack.axis=UILayoutConstraintAxisVertical; stack.alignment=UIStackViewAlignmentCenter;
    stack.translatesAutoresizingMaskIntoConstraints=NO; [card addSubview:stack];
    [stack setCustomSpacing:12 afterView:title]; [stack setCustomSpacing:10 afterView:qr]; [stack setCustomSpacing:6 afterView:hint];
    UILayoutGuide *safe=root.safeAreaLayoutGuide;
    NSLayoutConstraint *width=[card.widthAnchor constraintEqualToConstant:300]; width.priority=999;
    NSLayoutConstraint *height=[qr.heightAnchor constraintEqualToConstant:272]; height.priority=749;
    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor], [card.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
        [card.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-16],width,
        [card.heightAnchor constraintLessThanOrEqualToAnchor:safe.heightAnchor constant:-12],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:16], [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-10],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20], [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20],
        [qr.widthAnchor constraintEqualToConstant:200],height,[hint.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [close.heightAnchor constraintEqualToConstant:40], [close.widthAnchor constraintEqualToAnchor:stack.widthAnchor]
    ]];
    [self presentViewController:vc animated:YES completion:nil];
}
- (void)joinQQGroup {
    NSURL *qq=[NSURL URLWithString:@"mqqapi://card/show_pslcard?src_type=internal&version=1&uin=934601686&card_type=group&source=qrcode"];
    [UIApplication.sharedApplication openURL:qq options:@{} completionHandler:^(BOOL ok) {
        if (!ok) [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"https://qun.qq.com/"] options:@{} completionHandler:nil];
    }];
}

- (void)jboPresentEntryEditor {
    __weak typeof(self) weakSelf = self;
    [self jboPerformWithoutSearch:^{
        JBOListController *host = weakSelf;
        if (!host || host.presentedViewController) return;
        if (host.isEditing) [host setEditing:NO animated:NO];
        JBOEntryEditor *editor = [[JBOEntryEditor alloc] initWithStore:host.jboStore];
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:editor];
        navigation.modalPresentationStyle = UIModalPresentationFormSheet;
        [host presentViewController:navigation animated:YES completion:nil];
    }];
}

- (void)jboPresentEditorForItem:(JBOItem *)item {
    __weak typeof(self) weakSelf = self;
    [self jboPerformWithoutSearch:^{
        JBOListController *host = weakSelf;
        if (!host || host.presentedViewController) return;
        if (host.isEditing) [host setEditing:NO animated:NO];
        JBOItemEditor *editor = [[JBOItemEditor alloc] initWithItem:item store:host.jboStore];
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:editor];
        navigation.modalPresentationStyle = UIModalPresentationFormSheet;
        [host presentViewController:navigation animated:YES completion:nil];
    }];
}

- (void)jboConfirmResetItem:(JBOItem *)item {
    __weak typeof(self) weakSelf = self;
    [self jboPerformWithoutSearch:^{
        JBOListController *host = weakSelf;
        if (!host || host.presentedViewController) return;
        NSString *message = [NSString stringWithFormat:@"恢复「%@」的原名称和图标？收藏和排序不变。", [host jboNameForItem:item]];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复默认" message:message
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"恢复" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            if (![weakSelf.jboStore resetItem:item.key])
                JBOUIReportError(weakSelf, @"此项的默认名称与图标未能恢复，已保存的设置保持不变。");
            [weakSelf jboRequestReload];
        }]];
        [host presentViewController:alert animated:YES completion:nil];
    }];
}

- (void)jboConfirmResetAll {
    __weak typeof(self) weakSelf = self;
    [self jboPerformWithoutSearch:^{
        JBOListController *host = weakSelf;
        if (!host || host.presentedViewController) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复全部默认？"
            message:@"只清除当前归类的入口外观、名称、图标、收藏和排序。另一归类及原生设置不变。"
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"全部恢复" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            if (![weakSelf.jboStore resetAll])
                JBOUIReportError(weakSelf, @"全部恢复未能写入，已保存的归类设置保持不变。");
            [weakSelf jboRequestReload];
        }]];
        [host presentViewController:alert animated:YES completion:nil];
    }];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)path {
    JBOItem *item = [self jboItemAtIndexPath:path];
    if (!item || self.isEditing) return nil;
    __weak typeof(self) weakSelf = self;
    UIContextualAction *edit = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
        title:@"名称与图标" handler:^(UIContextualAction *action, UIView *source, void (^done)(BOOL)) {
            done(YES);
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf jboPresentEditorForItem:item]; });
        }];
    edit.backgroundColor = UIColor.systemBlueColor;
    edit.image = [UIImage systemImageNamed:@"pencil"];
    BOOL favorite = [self.jboStore isFavorite:item.key];
    UIContextualAction *star = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
        title:favorite ? @"取消常用" : @"加入常用"
        handler:^(UIContextualAction *action, UIView *source, void (^done)(BOOL)) {
            [weakSelf jboSetFavorite:![weakSelf.jboStore isFavorite:item.key] key:item.key];
            done(YES);
        }];
    star.backgroundColor = UIColor.systemOrangeColor;
    star.image = [UIImage systemImageNamed:favorite ? @"star.slash" : @"star"];
    UIContextualAction *reset = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
        title:@"恢复默认" handler:^(UIContextualAction *action, UIView *source, void (^done)(BOOL)) {
            done(YES);
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf jboConfirmResetItem:item]; });
        }];
    reset.image = [UIImage systemImageNamed:@"arrow.counterclockwise"];
    UISwipeActionsConfiguration *configuration = [UISwipeActionsConfiguration configurationWithActions:@[edit, star, reset]];
    configuration.performsFirstActionWithFullSwipe = NO;
    return configuration;
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView
    contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)path point:(CGPoint)point {
    JBOItem *item = [self jboItemAtIndexPath:path];
    if (!item || self.isEditing) return nil;
    __weak typeof(self) weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:item.key previewProvider:nil
        actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggestedActions) {
            UIAction *edit = [UIAction actionWithTitle:@"编辑名称与图标" image:[UIImage systemImageNamed:@"pencil"]
                identifier:nil handler:^(__kindof UIAction *action) { [weakSelf jboPresentEditorForItem:item]; }];
            BOOL favorite = [weakSelf.jboStore isFavorite:item.key];
            UIAction *star = [UIAction actionWithTitle:favorite ? @"取消常用" : @"加入常用"
                image:[UIImage systemImageNamed:favorite ? @"star.slash" : @"star"] identifier:nil
                handler:^(__kindof UIAction *action) {
                    [weakSelf jboSetFavorite:![weakSelf.jboStore isFavorite:item.key] key:item.key];
                }];
            UIAction *reset = [UIAction actionWithTitle:@"恢复默认名称与图标" image:[UIImage systemImageNamed:@"arrow.counterclockwise"]
                identifier:nil handler:^(__kindof UIAction *action) { [weakSelf jboConfirmResetItem:item]; }];
            reset.attributes = UIMenuElementAttributesDestructive;
            return [UIMenu menuWithTitle:@"" children:@[edit, star, reset]];
        }];
}

@end

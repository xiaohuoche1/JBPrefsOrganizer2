#import "JBOListController.h"
#import "JBOItemEditor.h"
#import "JBOCore.h"
#import <Preferences/PSSpecifier.h>
#import <math.h>

static NSString *JBOUITrim(NSString *value) {
    return [value isKindOfClass:NSString.class]
        ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
}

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

@interface JBOListController () <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating, UISearchControllerDelegate>
@property (nonatomic, strong) UITableView *jboTableView;
@property (nonatomic, strong) UISegmentedControl *jboModes;
@property (nonatomic, strong) UISearchController *jboSearch;
@property (nonatomic, strong) UIView *jboHeader;
@property (nonatomic, strong) UILabel *jboHint;
@property (nonatomic, strong) UIBarButtonItem *jboEditButton;
@property (nonatomic, strong) UIBarButtonItem *jboMoreButton;
@property (nonatomic, strong) NSMutableArray<JBOItem *> *jboVisibleItems;
@property (nonatomic, copy) NSString *jboQuery;
@property (nonatomic) BOOL jboShowingAll;
@property (nonatomic) BOOL jboNeedsReload;
@property (nonatomic) BOOL jboReloadScheduled;
@property (nonatomic, copy) void (^jboPendingPresentation)(void);
@end

@implementation JBOListController

- (UITableView *)jboTable { return self.jboTableView; }

- (void)loadView {
    self.jboTableView=[[UITableView alloc] initWithFrame:UIScreen.mainScreen.bounds style:UITableViewStyleInsetGrouped];
    self.jboTableView.dataSource=self; self.jboTableView.delegate=self;
    self.jboTableView.rowHeight=UITableViewAutomaticDimension;
    self.jboTableView.estimatedRowHeight=52;
    self.view=self.jboTableView;
}

- (BOOL)jboSearching {
    return self.jboSearch.isActive || JBOUITrim(self.jboQuery).length > 0;
}

- (NSString *)jboNameForItem:(JBOItem *)item {
    NSString *name = JBOUITrim([[JBOStore sharedStore] displayNameForItem:item]);
    if (!name.length) name = JBOUITrim(item.originalName);
    if (!name.length) name = JBOUITrim(item.specifier.name);
    return name.length ? name : (item.key.length ? item.key : @"未命名插件");
}

- (void)jboRebuildVisibleItems {
    JBOStore *store=[JBOStore sharedStore];
    NSArray<JBOItem *> *items=[store orderedItems:[JBOCatalog sharedCatalog].items favoritesOnly:!self.jboShowingAll];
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
    self.title = @"插件归类";
    self.definesPresentationContext = YES;
    self.jboSearch = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.jboSearch.searchResultsUpdater = self;
    self.jboSearch.delegate = self;
    self.jboSearch.obscuresBackgroundDuringPresentation = NO;
    self.jboSearch.hidesNavigationBarDuringPresentation = NO;
    self.jboSearch.searchBar.placeholder = @"搜索插件名称、原名";
    self.navigationItem.searchController = self.jboSearch;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.jboEditButton = [[UIBarButtonItem alloc] initWithTitle:@"编辑" style:UIBarButtonItemStylePlain
        target:self action:@selector(jboToggleEditing)];
    __weak typeof(self) weakSelf = self;
    UIAction *reset = [UIAction actionWithTitle:@"恢复全部默认…" image:[UIImage systemImageNamed:@"arrow.counterclockwise"]
        identifier:nil handler:^(__kindof UIAction *action) { [weakSelf jboConfirmResetAll]; }];
    reset.attributes = UIMenuElementAttributesDestructive;
    self.jboMoreButton = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"]
        menu:[UIMenu menuWithTitle:@"" children:@[reset]]];
    self.jboMoreButton.accessibilityLabel = @"更多操作";
    self.navigationItem.rightBarButtonItems = @[self.jboEditButton, self.jboMoreButton];
    [self jboConfigureHeader];
    [self jboRebuildVisibleItems];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(jboModelChanged:) name:JBOCatalogDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(jboModelChanged:) name:JBOStoreDidChangeNotification object:nil];
    [self jboUpdateChrome];
    [self jboUpdateEmptyState];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self jboRequestReload];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

#pragma mark - Header, coalesced reloads, empty states

- (void)jboConfigureHeader {
    self.jboModes = [[UISegmentedControl alloc] initWithItems:@[@"常用", @"全部"]];
    self.jboModes.selectedSegmentIndex = self.jboShowingAll ? 1 : 0;
    self.jboModes.accessibilityLabel = @"插件列表范围";
    [self.jboModes addTarget:self action:@selector(jboModeChanged:) forControlEvents:UIControlEventValueChanged];
    self.jboHint = [[UILabel alloc] init];
    self.jboHint.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.jboHint.adjustsFontForContentSizeCategory = YES;
    self.jboHint.textColor = UIColor.secondaryLabelColor;
    self.jboHint.numberOfLines = 0;
    self.jboHeader = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 94)];
    [self.jboHeader addSubview:self.jboModes];
    [self.jboHeader addSubview:self.jboHint];
    UITableView *table = [self jboTable];
    table.tableHeaderView = self.jboHeader;
    table.allowsSelectionDuringEditing = NO;
    table.allowsMultipleSelectionDuringEditing = NO;
    table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.jboNeedsReload) [self jboRequestReload];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UITableView *table = [self jboTable];
    if (!self.jboHeader || table.bounds.size.width < 1) return;
    CGFloat width = table.bounds.size.width;
    CGFloat left = MAX(16.0, table.safeAreaInsets.left + 16.0);
    CGFloat right = MAX(16.0, table.safeAreaInsets.right + 16.0);
    CGFloat available = MAX(1, width - left - right);
    CGFloat segmentHeight = MAX(32, self.jboModes.intrinsicContentSize.height);
    self.jboModes.frame = CGRectMake(left, 10, available, segmentHeight);
    CGFloat textHeight = ceil([self.jboHint sizeThatFits:CGSizeMake(available, CGFLOAT_MAX)].height);
    self.jboHint.frame = CGRectMake(left, segmentHeight + 20, available, textHeight);
    CGFloat height = segmentHeight + textHeight + 34;
    if (fabs(self.jboHeader.bounds.size.height - height) > 0.5 ||
        fabs(self.jboHeader.bounds.size.width - width) > 0.5) {
        self.jboHeader.frame = CGRectMake(0, 0, width, height);
        table.tableHeaderView = self.jboHeader;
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
    self.jboHint.text = searching ? @"搜索期间不能拖动排序；可按自定义名称或原名查找。" :
        (self.isEditing ? @"拖动右侧手柄排序，仅影响当前列表；点「完成」结束。" :
        @"点星标收藏；点「编辑」拖动排序。左滑或长按可改名称与图标。");
    [self.view setNeedsLayout];
}

- (void)jboUpdateEmptyState {
    UITableView *table = [self jboTable];
    if (self.jboVisibleItems.count) { table.backgroundView = nil; return; }
    NSString *title;
    NSString *message;
    if (JBOUITrim(self.jboQuery).length) {
        title = @"没有匹配的插件";
        message = @"试试其他名称，或清除搜索条件。";
    } else if (!self.jboShowingAll && [JBOCatalog sharedCatalog].items.count) {
        title = @"还没有常用插件";
        message = @"切换到「全部」，点插件右侧星标即可加入常用。";
    } else {
        title = @"暂未发现插件入口";
        message = @"这里只显示已注册的越狱插件设置。安装后返回本页可重新发现；不会加载未注册的散装设置包。";
    }
    UIView *empty = [[UIView alloc] init];
    UIImageView *image = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:
        (JBOUITrim(self.jboQuery).length ? @"magnifyingglass" : @"star")]];
    image.tintColor = UIColor.tertiaryLabelColor;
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
    BOOL favorite = [[JBOStore sharedStore] isFavorite:item.key];
    [star setImage:[UIImage systemImageNamed:favorite ? @"star.fill" : @"star"] forState:UIControlStateNormal];
    star.tintColor = favorite ? UIColor.systemOrangeColor : UIColor.secondaryLabelColor;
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
    content.image=[[JBOStore sharedStore] iconForItem:item] ?: [UIImage systemImageNamed:@"puzzlepiece.extension.fill"];
    content.imageProperties.maximumSize=CGSizeMake(30,30);
    content.imageProperties.cornerRadius=6;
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
            JBOUIReportError(host,@"原插件入口已更新，请返回设置首页后重新进入归类。"); return;
        }
        [owner tableView:nativeTable didSelectRowAtIndexPath:nativePath];
    }];
}

- (void)jboSetFavorite:(BOOL)favorite key:(NSString *)key {
    if (![[JBOStore sharedStore] setFavorite:favorite forKey:key]) {
        JBOUIReportError(self, @"收藏状态未能写入。请检查偏好目录权限后重试；原收藏状态保留。");
    }
    [self jboRequestReload];
}

- (void)jboFavoriteTapped:(JBOFavoriteButton *)sender {
    if (self.isEditing || !sender.itemKey.length) return;
    [self jboSetFavorite:![[JBOStore sharedStore] isFavorite:sender.itemKey] key:sender.itemKey];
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
    if (![[JBOStore sharedStore] saveOrder:keys favoritesOnly:!self.jboShowingAll]) {
        JBOUIReportError(self, @"排序未能写入，列表将恢复已保存的顺序。请检查偏好目录权限后重试。");
    }
    // Synchronous model notifications only enqueue the same safe, coalesced refresh.
    [self jboRequestReload];
}

#pragma mark - Per-item menus and resets

- (void)jboPresentEditorForItem:(JBOItem *)item {
    __weak typeof(self) weakSelf = self;
    [self jboPerformWithoutSearch:^{
        JBOListController *host = weakSelf;
        if (!host || host.presentedViewController) return;
        if (host.isEditing) [host setEditing:NO animated:NO];
        JBOItemEditor *editor = [[JBOItemEditor alloc] initWithItem:item];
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
            if (![[JBOStore sharedStore] resetItem:item.key])
                JBOUIReportError(weakSelf, @"此插件的默认名称与图标未能恢复，已保存的设置保持不变。");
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
            message:@"将清除所有自定义名称、图标、收藏与两套排序；不会删除或更改插件自己的设置。"
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"全部恢复" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            if (![[JBOStore sharedStore] resetAll])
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
    BOOL favorite = [[JBOStore sharedStore] isFavorite:item.key];
    UIContextualAction *star = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
        title:favorite ? @"取消常用" : @"加入常用"
        handler:^(UIContextualAction *action, UIView *source, void (^done)(BOOL)) {
            [weakSelf jboSetFavorite:![[JBOStore sharedStore] isFavorite:item.key] key:item.key];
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
            BOOL favorite = [[JBOStore sharedStore] isFavorite:item.key];
            UIAction *star = [UIAction actionWithTitle:favorite ? @"取消常用" : @"加入常用"
                image:[UIImage systemImageNamed:favorite ? @"star.slash" : @"star"] identifier:nil
                handler:^(__kindof UIAction *action) {
                    [weakSelf jboSetFavorite:![[JBOStore sharedStore] isFavorite:item.key] key:item.key];
                }];
            UIAction *reset = [UIAction actionWithTitle:@"恢复默认名称与图标" image:[UIImage systemImageNamed:@"arrow.counterclockwise"]
                identifier:nil handler:^(__kindof UIAction *action) { [weakSelf jboConfirmResetItem:item]; }];
            reset.attributes = UIMenuElementAttributesDestructive;
            return [UIMenu menuWithTitle:@"" children:@[edit, star, reset]];
        }];
}

@end

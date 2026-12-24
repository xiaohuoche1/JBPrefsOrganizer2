// Included after placement/reload helpers; no table mutations in delegates.
@interface JBOCatalogMonitor : NSObject
@property(nonatomic,weak) PSListController *root;
@property(nonatomic,strong) NSMutableArray *tokens;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger passes;
@property(nonatomic) BOOL scanScheduled;
- (instancetype)initWithRoot:(PSListController *)root;
- (void)start;
- (void)stop;
- (void)queueScan;
@end
@implementation JBOCatalogMonitor
- (instancetype)initWithRoot:(PSListController *)root {
    if ((self=[super init])) {
        self.root=root; self.tokens=[NSMutableArray array];
        __weak typeof(self) weakSelf=self;
        NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
        for (NSString *name in @[JBOCatalogDidChangeNotification,JBOControlsDidChangeNotification]) {
            id token=[center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                PSListController *host=weakSelf.root;
                if (!host || !JBOCatalogRootVisible(host)) return;
                UITableView *table=JBORootTable(host);
                if (table) JBOQueueControlsReload(host,table,JBOState(host));
            }];
            [self.tokens addObject:token];
        }
        id nativeToken=[center addObserverForName:JBOCatalogNeedsRevalidationNotification object:JBOCatalog.sharedCatalog
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { [weakSelf queueScan]; }];
        [self.tokens addObject:nativeToken];
        id activeToken=[center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                if (JBOCatalogRootVisible(weakSelf.root)) [weakSelf start];
            }];
        [self.tokens addObject:activeToken];
    }
    return self;
}
- (void)dealloc {
    for (id token in self.tokens) [NSNotificationCenter.defaultCenter removeObserver:token];
}
- (void)queueScan {
    if (self.scanScheduled || !JBOCatalogRootVisible(self.root)) return;
    self.scanScheduled=YES;
    __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,50*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        JBOCatalogMonitor *monitor=weakSelf; if (!monitor) return;
        monitor.scanScheduled=NO;
        PSListController *root=monitor.root;
        if (!JBOCatalogRootVisible(root) || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
        UITableView *table=JBORootTable(root);
        if (!table) return;
        if (table.hasUncommittedUpdates || table.isTracking || table.isDragging || table.isDecelerating || JBOState(root).updating) return;
        JBOCatalog *catalog=JBOCatalog.sharedCatalog;
        NSArray *specifiers=[root specifiers];
        // Native getters can now expose application metadata without replacing
        // either the array or its PSSpecifier instances. Force a fresh LS check, but
        // keep it data-only: a scan must never rebuild the table or the navigation.
        [catalog refreshRootSpecifiersData:specifiers owner:root];
        // Observe already-created visible rows from secondary native sources.
        for (NSIndexPath *path in table.indexPathsForVisibleRows) {
            PSSpecifier *specifier=[root specifierAtIndexPath:path];
            [catalog observeNativeSpecifier:specifier owner:root];
        }
        if (JBOCatalogReloadNeeded(JBOState(root))) JBOQueueControlsReload(root,table,JBOState(root));
    });
}
- (void)schedulePoll:(NSUInteger)generation {
    if (generation!=self.generation || !JBOCatalogRootVisible(self.root)) return;
    NSTimeInterval interval=self.passes++<20 ? 0.25 : 2.0;
    __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(interval*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        JBOCatalogMonitor *monitor=weakSelf;
        if (!monitor || generation!=monitor.generation || !JBOCatalogRootVisible(monitor.root)) return;
        if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
        [monitor queueScan]; [monitor schedulePoll:generation];
    });
}
- (void)start {
    self.generation++; self.passes=0;
    [self queueScan]; [self schedulePoll:self.generation];
}
- (void)stop { self.generation++; }
@end
static char JBOCatalogMonitorKey;
static JBOCatalogMonitor *JBOGetCatalogMonitor(PSListController *root) {
    JBOCatalogMonitor *monitor=objc_getAssociatedObject(root,&JBOCatalogMonitorKey);
    if (!monitor) {
        monitor=[[JBOCatalogMonitor alloc] initWithRoot:root];
        objc_setAssociatedObject(root,&JBOCatalogMonitorKey,monitor,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return monitor;
}

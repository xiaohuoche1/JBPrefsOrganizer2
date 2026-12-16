// Included after the root controller's placement state. Only the asynchronous
// pass reads live paths. Settings keeps all its original sections and cells.
@protocol JBOSpecifierCell <NSObject>
- (PSSpecifier *)specifier;
@end
static int JBOValueRank(id value) {
    if (object_isClass(value)) value=NSStringFromClass((Class)value);
    return [value isKindOfClass:NSString.class] ? JBOAnchorRank([(NSString *)value UTF8String]) : 0;
}
static int JBOSpecRank(PSSpecifier *spec) {
    if (![spec isKindOfClass:PSSpecifier.class]) return 0;
    int best=JBOValueRank(spec.identifier);
    for (NSString *key in @[@"cellClass",@"detail",@"bundle"]) {
        if (best==JBOFlight) break;
        int v=JBOValueRank([spec propertyForKey:key]);
        if (v>best) best=v;
    }
    return spec.cellType==PSGroupCell && best>JBOFlightGroup ? JBOFlightGroup : best;
}
static void JBOQueueFit(PSListController *,UITableView *,JBOPlacementState *);
static void JBOSetContact(JBOHeader *card,BOOL flush) {
    for (JBOEntryRow *row in @[card.plugins ?: (id)NSNull.null,card.apps ?: (id)NSNull.null]) {
        if (![row isKindOfClass:JBOEntryRow.class]) continue;
        BOOL last=(row==card.apps && !card.apps.hidden) || (row==card.plugins && card.apps.hidden);
        BOOL value=last && !row.hidden && flush;
        if (row.flush==value) continue;
        row.flush=value;
        if (!row.flush) { row.joinFill.hidden=YES; row.rightFill.hidden=YES; }
        [row setNeedsLayout];
    }
}
static void JBORetryFit(PSListController *root,UITableView *table,JBOPlacementState *state) {
    if (state.retryScheduled || state.retries>=5) return;
    state.retryScheduled=YES; state.retries++;
    __weak PSListController *owner=root;
    __weak UITableView *list=table;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        state.retryScheduled=NO;
        if (owner && list.window) JBOQueueFit(owner,list,state);
    });
}
static UITableViewCell *JBOReconcile(PSListController *root,UITableView *t,JBOPlacementState *state) {
    JBOHeader *card=state.card;
    if (!JBOHasActiveCategories() || !card || !t.window || !state.snapshot || !root.isViewLoaded || JBORootTable(root)!=t) return nil;
    if (state.updating || t.hasUncommittedUpdates || t.isEditing) {
        JBOSetContact(card,NO); JBORetryFit(root,t,state); return nil;
    }
    NSUInteger revision=state.revision;
    NSInteger mapped=-1,visible=-1;
    int visibleRank=0, mappedRank=state.anchorRank;
    PSSpecifier *anchor=state.anchor;
    if (state.joined && anchor && [root respondsToSelector:@selector(indexPathForSpecifier:)]) {
        @try {
            NSIndexPath *path=[root indexPathForSpecifier:anchor];
            if (path.length==2 && path.section>=0 && path.section!=NSNotFound && path.row>=0 && path.row!=NSNotFound &&
                [root specifierAtIndexPath:path]==anchor) mapped=path.section;
        } @catch (NSException *exception) { mapped=-1; }
    }
    // A Settings accessory may change the table mapping without rebuilding the
    // flat specifier list. Prefer the displayed row's own identity in that case.
    NSArray<UITableViewCell *> *rows=t.visibleCells;
    for (UITableViewCell *cell in rows) {
        if (cell.hidden || ![cell isDescendantOfView:t]) continue;
        NSIndexPath *path=[t indexPathForCell:cell];
        if (path.length!=2 || path.section<0 || path.section==NSNotFound) continue;
        PSSpecifier *spec=nil;
        @try {
            if ([cell respondsToSelector:@selector(specifier)]) spec=[(id<JBOSpecifierCell>)cell specifier];
            if (![spec isKindOfClass:PSSpecifier.class]) spec=[root specifierAtIndexPath:path];
        } @catch (NSException *exception) { continue; }
        int score=JBOSpecRank(spec);
        if (score>visibleRank) { visibleRank=score; visible=path.section; }
        if (visibleRank==JBOFlight) break;
    }
    if (state.revision!=revision || t.hasUncommittedUpdates) {
        JBOSetContact(card,NO); JBORetryFit(root,t,state); return nil;
    }
    if (visibleRank<mappedRank) visible=-1;
    // Remember the verified destination, not a flag protecting the old mount.
    // Dragging may defer the commit below; the target survives going offscreen.
    state.confirmedSection=JBOConfirmSection(state.confirmedSection,visible,visibleRank,mappedRank);
    NSInteger target=JBOStableSection(state.section,mapped,mappedRank,visible,visibleRank,state.confirmedSection);
    BOOL network=state.joined || visibleRank>=JBOWireless;
    if (!network) target=state.section;
    BOOL move=state.section!=target || state.joined!=network;
    BOOL changed=state.dirty || move;
    BOOL identified=network && (mapped==target || (visible>=0 && visible==target));
    UITableViewCell *first=nil;
    if (identified) for (UITableViewCell *c in rows) {
        NSIndexPath *ip=[t indexPathForCell:c];
        if (ip && ip.section==target && ip.row==0 && !c.hidden && [c isDescendantOfView:t]) { first=c; break; }
    }
    BOOL attached=card.window==t.window && [card isDescendantOfView:t] && !card.hidden;
    CGFloat gap=0; BOOL onScreen=NO;
    if (first) {
        CGFloat top=CGRectGetMinY([first convertRect:first.bounds toView:t]);
        onScreen=top>CGRectGetMinY(t.bounds)+t.adjustedContentInset.top+1;
        if (attached) gap=top-CGRectGetMaxY([card convertRect:card.bounds toView:t]);
    }
    BOOL contact=JBOIsFlush(attached,first!=nil,gap,t.traitCollection.displayScale);
    JBOSetContact(card,network && !changed && contact);
    if (contact && !changed) state.attempted=NO;
    if (JBORepairNeeded(changed,onScreen,!contact,state.attempted)) {
        if (t.isTracking || t.isDragging || t.isDecelerating || t.hasUncommittedUpdates) {
            JBORetryFit(root,t,state); return nil;
        }
        // Commit the new location before discarding the obsolete header and its
        // cached height. Do not remove or renumber any system specifier.
        state.dirty=NO; state.attempted=YES; state.joined=network; state.section=target;
        state.nativeHeight=0; state.lastHeight=0; state.sample=nil; state.updating=YES;
        @try {
            [UIView performWithoutAnimation:^{ [t reloadData]; }];
        } @finally { state.updating=NO; }
        state.retries=0; JBORetryFit(root,t,state); return nil;
    }
    state.retries=0; state.sample=first;
    return first;
}

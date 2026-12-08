// 季伯归类 设置包 —— 插件收纳页。
// 设计原则：不依赖系统生成器，不搬动系统分组，
// 只把 PreferenceLoader 里登记的第三方插件入口自己扫描出来，画成一张可拖动排序的列表。
#import "../PO2Common.h"
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSTableCell.h>
#import <Preferences/PSSwitchTableCell.h>
#import <UIKit/UIKit.h>
#include <objc/runtime.h>

static NSString *const JBDomain = @"com.jiboteng.prefsorganizer";
static NSString *const JBOrderKey = @"JBOrder";
static NSString *const JBSelfBundle = @"POPreferences";

@interface JBTweakFolderController : PSListController {
	NSMutableArray *_entrySpecs;   // 当前顺序下的条目 specifier（不含分组行/按钮行）
	NSMutableArray *_entryDicts;   // 与 _entrySpecs 一一对应的原始 entry 信息
}
@end

@implementation JBTweakFolderController

#pragma mark - 扫描

// 插件设置包的真实路径：图标要靠它来定位，只写 bundle 名框架找不到图
- (NSString *)jbBundlePathForName:(NSString *)bundle {
	if (![bundle isKindOfClass:[NSString class]] || bundle.length == 0) return nil;
	NSString *dirs[] = { PO2JBPath(@"/Library/PreferenceBundles"), @"/Library/PreferenceBundles" };
	NSFileManager *fm = [NSFileManager defaultManager];
	for (int i = 0; i < 2; i++) {
		NSString *p = [dirs[i] stringByAppendingPathComponent:[bundle stringByAppendingString:@".bundle"]];
		if ([fm fileExistsAtPath:p]) return p;
	}
	return nil;
}

// 扫描 PreferenceLoader 的入口清单，返回所有第三方插件的 entry 字典
- (NSMutableArray *)jbScanEntries {
	NSMutableArray *list = [NSMutableArray array];
	NSMutableSet *seen = [NSMutableSet set];
	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *dirs = @[ PO2JBPath(@"/Library/PreferenceLoader/Preferences"),
	                   @"/Library/PreferenceLoader/Preferences" ];

	for (NSString *dir in dirs) {
		NSArray *files = [fm contentsOfDirectoryAtPath:dir error:nil];
		for (NSString *file in files) {
			if (![file.pathExtension isEqualToString:@"plist"]) continue;
			NSDictionary *root = [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:file]];
			NSDictionary *entry = root[@"entry"];
			if (![entry isKindOfClass:[NSDictionary class]]) continue;

			NSString *bundle = entry[@"bundle"];
			if (![bundle isKindOfClass:[NSString class]] || bundle.length == 0) continue;
			if ([bundle isEqualToString:JBSelfBundle]) continue;
			if ([bundle hasPrefix:@"com.apple"]) continue;
			if ([seen containsObject:bundle]) continue;
			[seen addObject:bundle];

			NSString *label = entry[@"label"];
			if (![label isKindOfClass:[NSString class]] || label.length == 0) label = bundle;

			NSMutableDictionary *info = [NSMutableDictionary dictionary];
			info[@"bundle"] = bundle;
			info[@"label"] = label;
			info[@"plistFile"] = file;
			for (NSString *key in @[ @"detail", @"icon", @"isController", @"cell", @"plist", @"bundles" ]) {
				if (entry[key]) info[key] = entry[key];
			}
			[list addObject:info];
		}
	}
	return list;
}

// 通过 bundle 名把插件的设置包加载进来，再取 detail 类
- (Class)jbResolveDetailForEntry:(NSDictionary *)info {
	NSString *detail = info[@"detail"];
	if (![detail isKindOfClass:[NSString class]] || detail.length == 0) return Nil;

	Class c = NSClassFromString(detail);
	if (c) return c;

	NSString *bundle = info[@"bundle"];
	NSString *dirs[] = { PO2JBPath(@"/Library/PreferenceBundles"), @"/Library/PreferenceBundles" };
	for (int i = 0; i < 2; i++) {
		NSString *path = [dirs[i] stringByAppendingPathComponent:[bundle stringByAppendingString:@".bundle"]];
		@try {
			NSBundle *b = [NSBundle bundleWithPath:path];
			if (b && [b load]) {
				c = NSClassFromString(detail);
				if (c) return c;
			}
		} @catch (NSException *e) {
			NSLog(@"季伯归类: 加载 %@ 失败 %@", bundle, e);
		}
	}
	return Nil;
}

#pragma mark - 排序持久化

- (NSUserDefaults *)jbDefaults {
	static NSUserDefaults *d = nil;
	if (!d) d = [[NSUserDefaults alloc] initWithSuiteName:JBDomain];
	return d;
}

- (NSArray *)jbSavedOrder {
	NSArray *a = [[self jbDefaults] arrayForKey:JBOrderKey];
	return [a isKindOfClass:[NSArray class]] ? a : @[];
}

- (void)jbSaveOrder {
	NSMutableArray *ids = [NSMutableArray array];
	for (PSSpecifier *s in _entrySpecs) {
		NSString *b = [s propertyForKey:@"jb_bundle"];
		if (b) [ids addObject:b];
	}
	[[self jbDefaults] setObject:ids forKey:JBOrderKey];
	[[self jbDefaults] synchronize];
}

#pragma mark - 建表

- (PSSpecifier *)jbSpecifierForEntry:(NSDictionary *)info {
	Class detail = [self jbResolveDetailForEntry:info];
	if (!detail) return nil;

	NSString *cellName = info[@"cell"];
	if (![cellName isKindOfClass:[NSString class]] || cellName.length == 0) cellName = @"PSLinkCell";

	PSSpecifier *spec = [PSSpecifier preferenceSpecifierNamed:info[@"label"]
	                                                    target:self
	                                                       set:NULL
	                                                       get:NULL
	                                                    detail:detail
	                                                      cell:[PSTableCell cellTypeFromString:cellName]
	                                                      edit:nil];
	NSString *bundlePath = [self jbBundlePathForName:info[@"bundle"]];
	[spec setProperty:(bundlePath ?: info[@"bundle"]) forKey:@"bundle"];
	[spec setProperty:info[@"bundle"] forKey:@"jb_bundle"];
	if (info[@"icon"]) [spec setProperty:info[@"icon"] forKey:@"icon"];
	if (info[@"isController"]) [spec setProperty:info[@"isController"] forKey:@"isController"];
	if (info[@"plist"]) [spec setProperty:info[@"plist"] forKey:@"plist"];
	return spec;
}

- (NSMutableArray *)jbBuildSpecifiers {
	NSArray *raw = [self jbScanEntries];
	NSMutableDictionary *byBundle = [NSMutableDictionary dictionary];
	for (NSDictionary *info in raw) byBundle[info[@"bundle"]] = info;

	// 先按用户保存的顺序排，新增的按名称补在后面
	NSMutableArray *ordered = [NSMutableArray array];
	_entrySpecs = [NSMutableArray array];
	_entryDicts = [NSMutableArray array];

	for (NSString *bundleID in [self jbSavedOrder]) {
		NSDictionary *info = byBundle[bundleID];
		if (!info) continue;
		[ordered addObject:info];
		[byBundle removeObjectForKey:bundleID];
	}
	NSArray *rest = [byBundle allValues];
	rest = [rest sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
		return [a[@"label"] localizedCaseInsensitiveCompare:b[@"label"]];
	}];
	[ordered addObjectsFromArray:rest];

	NSMutableArray *failed = [NSMutableArray array];
	for (NSDictionary *info in ordered) {
		PSSpecifier *spec = [self jbSpecifierForEntry:info];
		if (!spec) { [failed addObject:info[@"label"]]; continue; }
		[_entrySpecs addObject:spec];
		[_entryDicts addObject:info];
	}

	NSMutableArray *all = [NSMutableArray array];
	[all addObjectsFromArray:_entrySpecs];

	PSSpecifier *footer = [PSSpecifier groupSpecifierWithName:nil];
	[footer setProperty:[NSString stringWithFormat:@"共 %lu 个插件 · 点右上角「排序」或按住右侧手柄拖动，位置会自动保存。",
	                     (unsigned long)_entrySpecs.count]
	             forKey:@"footerText"];
	[all addObject:footer];

	if (failed.count) {
		PSSpecifier *g = [PSSpecifier groupSpecifierWithName:[NSString stringWithFormat:@"未能加载（%lu）", (unsigned long)failed.count]];
		[g setProperty:[failed componentsJoinedByString:@"、"] forKey:@"footerText"];
		[all addObject:g];
	}

	PSSpecifier *btnGroup = [PSSpecifier groupSpecifierWithName:nil];
	[all addObject:btnGroup];
	PSSpecifier *reset = [PSSpecifier preferenceSpecifierNamed:@"恢复默认顺序"
	                                                    target:self
	                                                       set:NULL
	                                                       get:NULL
	                                                    detail:nil
	                                                      cell:PSButtonCell
	                                                      edit:nil];
	[reset setProperty:@"jbResetOrder" forKey:@"jb_action"];
	[reset setProperty:@(YES) forKey:@"enabled"];
	[all addObject:reset];

	return all;
}

- (NSArray *)specifiers {
	if (!_specifiers) _specifiers = [self jbBuildSpecifiers];
	return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	if (!self.navigationItem.rightBarButtonItem) {
		UIBarButtonItem *edit = [[UIBarButtonItem alloc] initWithTitle:@"排序"
		                                                         style:UIBarButtonItemStylePlain
		                                                        target:self
		                                                        action:@selector(jbToggleEdit:)];
		self.navigationItem.rightBarButtonItem = edit;
	}
	_specifiers = [self jbBuildSpecifiers];
	[self reloadSpecifiers];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self setEditing:NO animated:NO];
	self.navigationItem.rightBarButtonItem.title = @"排序";
}

#pragma mark - 拖动排序

// PSListController 自己管 _table，没有 -tableView 访问器；直接拿到表对象，
// 否则只调 setEditing 表格不进编辑态，不会出现右侧拖动小手柄。
- (UITableView *)jbTable {
	id t = nil;
	@try { t = [self valueForKey:@"_table"]; } @catch (NSException *e) {}
	if ([t isKindOfClass:[UITableView class]]) return (UITableView *)t;
	@try { t = [self valueForKey:@"tableView"]; } @catch (NSException *e) {}
	if ([t isKindOfClass:[UITableView class]]) return (UITableView *)t;
	@try {
		for (UIView *v in self.view.subviews) {
			if ([v isKindOfClass:[UITableView class]]) return (UITableView *)v;
		}
	} @catch (NSException *e) {}
	return nil;
}

- (BOOL)jbTableIsEditing {
	UITableView *t = [self jbTable];
	if (t) return t.isEditing;
	return [self isEditing];
}

- (void)jbSetTableEditing:(BOOL)on {
	@try { [super setEditing:on animated:YES]; } @catch (NSException *e) {}
	UITableView *t = [self jbTable];
	if (t) {
		t.allowsSelectionDuringEditing = YES;
		@try { [t setEditing:on animated:YES]; } @catch (NSException *e) {}
	}
}

- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
	@try { [super setEditing:editing animated:animated]; } @catch (NSException *e) {}
	UITableView *t = [self jbTable];
	if (t && t.isEditing != editing) {
		t.allowsSelectionDuringEditing = YES;
		@try { [t setEditing:editing animated:animated]; } @catch (NSException *e) {}
	}
}

- (void)jbToggleEdit:(id)sender {
	BOOL on = ![self jbTableIsEditing];
	[self jbSetTableEditing:on];
	self.navigationItem.rightBarButtonItem.title = on ? @"完成" : @"排序";
}

- (void)jbResetOrder {
	[[self jbDefaults] removeObjectForKey:JBOrderKey];
	[[self jbDefaults] synchronize];
	_specifiers = [self jbBuildSpecifiers];
	[self reloadSpecifiers];
}

// 只有第一段（插件条目）可动，分组行和按钮行不动
- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
	return indexPath.section == 0 && indexPath.row < (NSInteger)_entrySpecs.count;
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
	return indexPath.section == 0 && indexPath.row < (NSInteger)_entrySpecs.count;
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
	return UITableViewCellEditingStyleNone;
}

- (BOOL)tableView:(UITableView *)tableView shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)indexPath {
	return NO;
}

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
	if (from.section != 0 || to.section != 0) return;
	if (from.row >= (NSInteger)_entrySpecs.count || to.row >= (NSInteger)_entrySpecs.count) return;

	id spec = _entrySpecs[from.row];
	id info = _entryDicts[from.row];
	[_entrySpecs removeObjectAtIndex:from.row];
	[_entrySpecs insertObject:spec atIndex:to.row];
	[_entryDicts removeObjectAtIndex:from.row];
	[_entryDicts insertObject:info atIndex:to.row];

	// 同步底层数组：条目从 index 0 起，紧跟其后的才是分组行
	NSMutableArray *underlying = (NSMutableArray *)_specifiers;
	[underlying removeObjectIdenticalTo:spec];
	NSUInteger idx = to.row;
	if (idx > underlying.count) idx = underlying.count;
	[underlying insertObject:spec atIndex:idx];

	[self jbSaveOrder];
}

#pragma mark - 选择行

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	PSSpecifier *spec = nil;
	@try {
		if (indexPath.section == 0 && indexPath.row < (NSInteger)_entrySpecs.count) spec = _entrySpecs[indexPath.row];
	} @catch (NSException *e) {}

	NSString *jbAction = [spec propertyForKey:@"jb_action"];
	if (jbAction.length) {
		[tableView deselectRowAtIndexPath:indexPath animated:YES];
		@try {
			[self performSelector:NSSelectorFromString(jbAction) withObject:nil];
		} @catch (NSException *e) {
			NSLog(@"季伯归类: action %@ 失败 %@", jbAction, e);
		}
		return;
	}
	[super tableView:tableView didSelectRowAtIndexPath:indexPath];
}

#pragma mark - 按钮动作

- (void)jbPerformAction:(PSSpecifier *)spec {
	NSString *sel = [spec propertyForKey:@"action"];
	if (sel.length) {
		@try {
			[self performSelector:NSSelectorFromString(sel) withObject:nil];
		} @catch (NSException *e) {
			NSLog(@"季伯归类: action %@ 失败 %@", sel, e);
		}
	}
}

@end

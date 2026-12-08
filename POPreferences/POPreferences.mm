// 季伯归类 设置包 —— 插件收纳页。
// 设计原则：不依赖系统生成器，不搬动系统分组，
// 只把 PreferenceLoader 里登记的第三方插件入口自己扫描出来，画成一张可拖动排序的列表。
#import "../PO2Common.h"
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSTableCell.h>
#import <Preferences/PSSwitchTableCell.h>
#import <UIKit/UIKit.h>
#import <AudioToolbox/AudioToolbox.h>
#include <objc/runtime.h>
#include <stdlib.h>

static NSString *const JBDomain = @"com.jiboteng.prefsorganizer";
static NSString *const JBOrderKey = @"JBOrder";
static NSString *const JBSelfBundle = @"POPreferences";

@interface JBTweakFolderController : PSListController {

	NSMutableArray *_entrySpecs;   // 当前顺序下的条目 specifier（不含分组行/按钮行）
	NSMutableArray *_entryDicts;   // 与 _entrySpecs 一一对应的原始 entry 信息
	NSMutableArray *_cleanupLabels; // 根页清理行的条目名（按行序）
	NSMutableArray *_favSpecs;      // 置顶收藏的 specifier
	NSInteger _entrySection;        // 全部插件所在的段号
}
- (Class)jbControllerClassInsideBundle:(NSString *)bundlePath;
- (NSString *)jbBundlePathForName:(NSString *)bundle;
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
	// 名字对不上时做模糊匹配（常见：entry 写 AppData，实际包叫 AppDataPrefs.bundle）
	for (int i = 0; i < 2; i++) {
		NSArray *items = [fm contentsOfDirectoryAtPath:dirs[i] error:nil];
		NSString *best = nil;
		for (NSString *item in items) {
			if (![item.pathExtension isEqualToString:@"bundle"]) continue;
			NSString *stem = [item stringByDeletingPathExtension];
			if ([stem localizedCaseInsensitiveContainsString:bundle] ||
			    [bundle localizedCaseInsensitiveContainsString:stem]) {
				if (!best || stem.length < [[best stringByDeletingPathExtension] length]) best = item;
			}
		}
		if (best) return [dirs[i] stringByAppendingPathComponent:best];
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
			if (![bundle isKindOfClass:[NSString class]]) bundle = nil;
			NSString *detail = entry[@"detail"];
			if (![detail isKindOfClass:[NSString class]]) detail = nil;
			NSArray *items = entry[@"items"];
			BOOL inlinePage = [items isKindOfClass:[NSArray class]] && items.count > 0;

			// 常规入口要么有 bundle，要么有 detail/items（inline 页）
			if (!bundle.length && !detail.length && !inlinePage) continue;
			if (bundle && [bundle isEqualToString:JBSelfBundle]) continue;
			if (bundle && [bundle hasPrefix:@"com.apple"]) continue;

			NSString *label = entry[@"label"];
			if (![label isKindOfClass:[NSString class]] || label.length == 0) label = bundle;
			if (![label isKindOfClass:[NSString class]] || label.length == 0) label = [file stringByDeletingPathExtension];

			NSString *sig = (bundle.length ? bundle : label);
			if ([seen containsObject:sig]) continue;
			[seen addObject:sig];

			NSMutableDictionary *info = [NSMutableDictionary dictionary];
			info[@"label"] = label;
			info[@"plistFile"] = file;
			if (bundle.length) info[@"bundle"] = bundle;
			for (NSString *key in @[ @"detail", @"icon", @"isController", @"cell", @"plist", @"bundles" ]) {
				if (entry[key]) info[key] = entry[key];
			}
			if (inlinePage && !detail.length) {
				// inline 页：让 PSListController 直接读这份 plist 里的 items
				info[@"detail"] = @"PSListController";
				info[@"plist"] = [dir stringByAppendingPathComponent:file];
				info[@"isController"] = @(YES);
				info[@"bundle"] = dir;   // 同目录下的 icon png 靠它找图
			}
			[list addObject:info];
		}
	}
	// 补：用户手动加进来的入口
	NSDictionary *custom = [self jbCustomEntries];
	for (NSString *name in custom) {
		NSString *detail = custom[name];
		if (![detail isKindOfClass:[NSString class]] || !detail.length) continue;
		BOOL dup = NO;
		for (NSDictionary *info in list) {
			if ([info[@"label"] isEqualToString:name]) { dup = YES; break; }
		}
		if (dup) continue;
		Class cls = [self jbResolveLooseClass:detail];
		if (!cls) continue;
		NSMutableDictionary *info = [NSMutableDictionary dictionary];
		info[@"label"] = name;
		info[@"detail"] = detail;
		info[@"bundle"] = @"";
		info[@"plistFile"] = @"custom";
		NSString *bpath = [[NSBundle bundleForClass:cls] bundlePath];
		if ([bpath isKindOfClass:[NSString class]] && bpath.length) info[@"bundle"] = bpath;
		[list addObject:info];
	}

	// 补：有的插件不走入口 plist，直接把行塞进设置根页（如 禁字诀、Touch-Viz）。
	// 注入侧已把这些行的 detail 类名记在 JBRootRows 里，这里据此补建入口。
	NSDictionary *rows = [[[NSUserDefaults alloc] initWithSuiteName:JBDomain] dictionaryForKey:@"JBRootRows"];
	if ([rows isKindOfClass:[NSDictionary class]]) {
		for (NSString *name in rows) {
			NSDictionary *r = rows[name];
			if (![r isKindOfClass:[NSDictionary class]]) continue;
			NSString *detail = r[@"detail"];
			if (![detail isKindOfClass:[NSString class]] || detail.length == 0) continue;

			BOOL dup = NO;
			for (NSDictionary *info in list) {
				if ([info[@"label"] isEqualToString:name] || [info[@"detail"] isEqualToString:detail]) { dup = YES; break; }
			}
			if (dup) continue;

			Class cls = NSClassFromString(detail);
			if (!cls) continue;
			NSString *imgPath = nil;
			const char *img = class_getImageName(cls);
			if (img) imgPath = [NSString stringWithUTF8String:img];
			if (imgPath && ([imgPath containsString:@"/System/"] || [imgPath containsString:@"/Applications/"])) continue;

			NSMutableDictionary *info = [NSMutableDictionary dictionary];
			info[@"bundle"] = @"";
			info[@"label"] = name;
			info[@"detail"] = detail;
			info[@"plistFile"] = @"runtime";
			NSString *bpath = [[NSBundle bundleForClass:cls] bundlePath];
			if ([bpath isKindOfClass:[NSString class]] && bpath.length) info[@"bundle"] = bpath;
			[list addObject:info];
			NSLog(@"季伯归类: 补建运行时入口 %@ (%@)", name, detail);
		}
	}

	// 补：目录里存在设置包、但没进入口清单的，也按 Info.plist 名字建一条
	for (NSString *dir in dirs) {
		NSArray *items = [fm contentsOfDirectoryAtPath:dir error:nil];
		for (NSString *item in items) {
			if (![item.pathExtension isEqualToString:@"bundle"]) continue;
			NSString *stem = [item stringByDeletingPathExtension];
			if ([stem isEqualToString:JBSelfBundle]) continue;
			BOOL dup = NO;
			for (NSDictionary *info in list) {
				NSString *b = info[@"bundle"];
				if ([b isKindOfClass:[NSString class]] &&
				    ([b localizedCaseInsensitiveContainsString:stem] || [stem localizedCaseInsensitiveContainsString:[[b lastPathComponent] stringByDeletingPathExtension]])) { dup = YES; break; }
			}
			if (dup) continue;

			NSString *path = [dir stringByAppendingPathComponent:item];
			NSBundle *b = [NSBundle bundleWithPath:path];
			if (!b) continue;
			@try { [b load]; } @catch (NSException *e) { continue; }
			Class cls = [self jbControllerClassInsideBundle:path];
			if (!cls) continue;

			NSString *label = [b objectForInfoDictionaryKey:@"CFBundleDisplayName"];
			if (![label isKindOfClass:[NSString class]] || !label.length) label = [b objectForInfoDictionaryKey:@"CFBundleName"];
			if (![label isKindOfClass:[NSString class]] || !label.length) label = stem;

			NSMutableDictionary *info = [NSMutableDictionary dictionary];
			info[@"bundle"] = path;
			info[@"label"] = label;
			info[@"detail"] = NSStringFromClass(cls);
			info[@"plistFile"] = @"bundle";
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
	if ([detail isEqualToString:@"PSListController"]) return [PSListController class];

	NSString *bundle = info[@"bundle"];
	NSString *path = [self jbBundlePathForName:bundle];
	@try {
		NSBundle *b = path ? [NSBundle bundleWithPath:path] : nil;
		if (b && [b load]) {
			c = NSClassFromString(detail);
			if (c) return c;
			// 没写 detail：在这只包里找 PSListController 子类
			c = [self jbControllerClassInsideBundle:path];
			if (c) return c;
		}
	} @catch (NSException *e) {
		NSLog(@"季伯归类: 加载 %@ 失败 %@", bundle, e);
	}
	return Nil;
}

// 有些插件的设置类藏在没被框架加载的包里，先把所有包 load 一遍再找
- (Class)jbResolveLooseClass:(NSString *)clsName {
	if (![clsName isKindOfClass:[NSString class]] || !clsName.length) return Nil;
	Class c = NSClassFromString(clsName);
	if (c) return c;

	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *dirs = @[ PO2JBPath(@"/Library/PreferenceBundles"), @"/Library/PreferenceBundles" ];
	for (NSString *dir in dirs) {
		NSArray *items = [fm contentsOfDirectoryAtPath:dir error:nil];
		for (NSString *item in items) {
			if (![item.pathExtension isEqualToString:@"bundle"]) continue;
			@try {
				NSBundle *b = [NSBundle bundleWithPath:[dir stringByAppendingPathComponent:item]];
				if (b) [b load];
			} @catch (NSException *e) {}
			c = NSClassFromString(clsName);
			if (c) return c;
		}
	}
	return Nil;
}

- (Class)jbControllerClassInsideBundle:(NSString *)bundlePath {
	Class found = Nil;
	int count = objc_getClassList(NULL, 0);
	if (count <= 0) return Nil;
	Class *list = (Class *)malloc(sizeof(Class) * count);
	if (!list) return Nil;
	count = objc_getClassList(list, count);
	Class psList = objc_getClass("PSListController");
	for (int i = 0; i < count; i++) {
		Class c = list[i];
		if (!c || c == psList) continue;
		Class sup = class_getSuperclass(c);
		BOOL isSub = NO;
		for (int d = 0; sup && d < 12; d++, sup = class_getSuperclass(sup)) {
			if (psList && sup == psList) { isSub = YES; break; }
		}
		if (!isSub) continue;
		const char *img = class_getImageName(c);
		if (!img || !bundlePath) continue;
		NSString *p = [NSString stringWithUTF8String:img];
		if (p && [p hasPrefix:bundlePath]) { found = c; break; }
	}
	free(list);
	return found;
}

#pragma mark - 排序持久化

static NSString *const JBFavKey = @"JBFavorites";

- (NSString *)jbSignatureForInfo:(NSDictionary *)info {
	NSString *b = info[@"bundle"];
	if ([b isKindOfClass:[NSString class]] && b.length) return b;
	NSString *d = info[@"detail"];
	if ([d isKindOfClass:[NSString class]] && d.length) return d;
	NSString *l = info[@"label"];
	return [l isKindOfClass:[NSString class]] ? l : nil;
}

- (NSDictionary *)jbCustomEntries {
	NSDictionary *d = [[self jbDefaults] dictionaryForKey:@"JBCustomEntries"];
	return [d isKindOfClass:[NSDictionary class]] ? d : @{};
}

- (NSArray *)jbFavorites {
	NSArray *a = [[self jbDefaults] arrayForKey:JBFavKey];
	return [a isKindOfClass:[NSArray class]] ? a : @[];
}

- (void)jbToggleFavoriteForSignature:(NSString *)sig {
	if (![sig isKindOfClass:[NSString class]] || !sig.length) return;
	NSMutableArray *a = [NSMutableArray arrayWithArray:[self jbFavorites]];
	if ([a containsObject:sig]) [a removeObject:sig];
	else [a insertObject:sig atIndex:0];
	[[self jbDefaults] setObject:a forKey:JBFavKey];
	[[self jbDefaults] synchronize];
}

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
	NSString *bundleRaw = info[@"bundle"];
	NSString *bundlePath = nil;
	if ([bundleRaw isKindOfClass:[NSString class]] && [bundleRaw containsString:@"/"]) {
		NSFileManager *fm = [NSFileManager defaultManager];
		if ([fm fileExistsAtPath:bundleRaw]) bundlePath = bundleRaw;
	} else {
		bundlePath = [self jbBundlePathForName:bundleRaw];
	}
	[spec setProperty:(bundlePath ?: bundleRaw) forKey:@"bundle"];
	[spec setProperty:(bundleRaw ?: @"") forKey:@"jb_bundle"];
	NSString *sig = [self jbSignatureForInfo:info];
	if (sig) [spec setProperty:sig forKey:@"jb_id"];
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

	// 置顶收藏：按收藏顺序复制一份到最上面（点的还是同一个设置页）
	NSArray *favs = [self jbFavorites];
	_favSpecs = [NSMutableArray array];
	if (favs.count) {
		PSSpecifier *favGroup = [PSSpecifier groupSpecifierWithName:@"置顶收藏"];
		[favGroup setProperty:@"长按任意插件行可加入/移出置顶；这里只放你常用的几个。"
		            forKey:@"footerText"];
		[all addObject:favGroup];

		for (NSString *sig in favs) {
			NSDictionary *hit = nil;
			for (NSDictionary *info in _entryDicts) {
				if ([[self jbSignatureForInfo:info] isEqualToString:sig]) { hit = info; break; }
			}
			if (!hit) continue;
			PSSpecifier *fs = [self jbSpecifierForEntry:hit];
			if (!fs) continue;
			[fs setProperty:@(YES) forKey:@"jb_fav"];
			[_favSpecs addObject:fs];
		}
		[all addObjectsFromArray:_favSpecs];

		PSSpecifier *allGroup = [PSSpecifier groupSpecifierWithName:@"全部插件"];
		[all addObject:allGroup];
		_entrySection = 1;
	} else {
		_entrySection = 0;
	}

	[all addObjectsFromArray:_entrySpecs];

	PSSpecifier *footer = [PSSpecifier groupSpecifierWithName:nil];
	[footer setProperty:[NSString stringWithFormat:@"共 %lu 个插件 · 长按某行可置顶、再长按取消；点右上角「排序」可拖动调整顺序。",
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

	// 根页清理：有些插件自己往根页塞行、不登记入口，规则抓不到，这里手动点掉
	NSArray *rootNames = [self jbRootVisibleNames];
	if (rootNames.count) {
		PSSpecifier *g = [PSSpecifier groupSpecifierWithName:@"根页清理（点一下切换）"];
		[g setProperty:@"（先在设置根页上下滚一遍，名单才完整）点一下即隐藏、再点恢复；返回设置后下拉刷新生效。"
		      forKey:@"footerText"];
		[all addObject:g];

		NSArray *hidden = [self jbHiddenLabels];
		_cleanupLabels = [NSMutableArray array];
		for (NSString *n in rootNames) {
			BOOL isHidden = [hidden containsObject:n];
			PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:([NSString stringWithFormat:@"%@ %@", isHidden ? @"✓" : @"○", n])
			                                                    target:self
			                                                       set:NULL
			                                                       get:NULL
			                                                    detail:nil
			                                                      cell:PSButtonCell
			                                                      edit:nil];
			[row setProperty:@"jbToggleHideRow" forKey:@"jb_action"];
			[row setProperty:n forKey:@"jb_actionArg"];
			[row setProperty:@(_cleanupLabels.count) forKey:@"jb_hide_index"];
			[_cleanupLabels addObject:n];
			[row setProperty:@(YES) forKey:@"enabled"];
			[all addObject:row];
		}
	}

	return all;
}

#pragma mark - 根页显示项（手动隐藏）

- (NSArray *)jbHiddenLabels {
	NSArray *a = [[self jbDefaults] arrayForKey:@"JBHiddenLabels"];
	return [a isKindOfClass:[NSArray class]] ? a : @[];
}

- (void)jbSetHidden:(BOOL)hidden forLabel:(NSString *)label {
	if (![label isKindOfClass:[NSString class]] || label.length == 0) return;
	NSMutableArray *a = [NSMutableArray arrayWithArray:[self jbHiddenLabels]];
	if (hidden) {
		if (![a containsObject:label]) [a addObject:label];
	} else {
		[a removeObject:label];
	}
	[[self jbDefaults] setObject:a forKey:@"JBHiddenLabels"];
	[[self jbDefaults] synchronize];
}

// 从设置根页（本页的父控制器）抓出仍然显示着的条目名
- (NSArray *)jbRootVisibleNames {
	// 名字由注入侧在根页渲染时逐个记录（JBRootNames），这里只读，绝不去碰根控制器对象
	NSArray *a = [[self jbDefaults] arrayForKey:@"JBRootNames"];
	if (![a isKindOfClass:[NSArray class]]) return @[];
	NSMutableArray *names = [NSMutableArray array];
	for (id o in a) {
		if (![o isKindOfClass:[NSString class]] || [o length] == 0) continue;
		if ([o isEqualToString:@"季伯归类"]) continue;
		if (![names containsObject:o]) [names addObject:o];
	}
	[names sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
	return names;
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
	[self jbInstallLongPress];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self setEditing:NO animated:NO];
	self.navigationItem.rightBarButtonItem.title = @"排序";
}

#pragma mark - 长按置顶

- (void)jbLongPress:(UILongPressGestureRecognizer *)gr {
	if (gr.state != UIGestureRecognizerStateBegan) return;
	UITableView *t = [self jbTable];
	if (!t) return;
	CGPoint p = [gr locationInView:t];
	NSIndexPath *ip = [t indexPathForRowAtPoint:p];
	if (!ip) return;
	PSSpecifier *spec = [self jbSpecifierForIndexPath:ip inTable:t];
	NSString *sig = [spec propertyForKey:@"jb_id"];
	if (![sig isKindOfClass:[NSString class]] || !sig.length) return;

	BOOL wasFav = [[self jbFavorites] containsObject:sig];
	[self jbToggleFavoriteForSignature:sig];
	AudioServicesPlaySystemSound(1519); // 轻微触感反馈

	_specifiers = [self jbBuildSpecifiers];
	[self reloadSpecifiers];

	// 不弹框打扰，列表重建后自己会看到它出现在「置顶收藏」里
	(void)wasFav;
}

- (void)jbInstallLongPress {
	static BOOL done = NO;
	if (done) return;
	UITableView *t = [self jbTable];
	if (!t) return;
	UILongPressGestureRecognizer *gr = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(jbLongPress:)];
	gr.minimumPressDuration = 0.55;
	gr.cancelsTouchesInView = YES;
	[t addGestureRecognizer:gr];
	done = YES;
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
	return indexPath.section == _entrySection && indexPath.row < (NSInteger)_entrySpecs.count;
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
	return indexPath.section == _entrySection && indexPath.row < (NSInteger)_entrySpecs.count;
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
	return UITableViewCellEditingStyleNone;
}

- (BOOL)tableView:(UITableView *)tableView shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)indexPath {
	return NO;
}

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
	if (from.section != _entrySection || to.section != _entrySection) return;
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

- (void)jbToggleHideRow:(NSString *)label {
	BOOL isHidden = [[self jbHiddenLabels] containsObject:label];
	[self jbSetHidden:!isHidden forLabel:label];
	_specifiers = [self jbBuildSpecifiers];
	[self reloadSpecifiers];
}

static const NSInteger JBHideButtonTagBase = 9100;
static const NSInteger JBStarButtonTagBase = 9200;
static const NSInteger JBActionMaskTagBase = 9300;

- (void)jbActionMaskTap:(UIButton *)btn {
	NSString *packed = btn.accessibilityIdentifier;
	NSArray *parts = [packed componentsSeparatedByString:@"\n"];
	if (parts.count < 2) return;
	NSString *sel = parts[0];
	NSString *arg = parts[1];
	if (!sel.length) return;
	@try {
		// performSelector 的参数个数随动作不同，用 IMP 调用规避
		SEL s = NSSelectorFromString(sel);
		if (![self respondsToSelector:s]) return;
		if (arg.length) {
			[self performSelector:s withObject:arg];
		} else {
			[self performSelector:s];
		}
	} @catch (NSException *e) {
		NSLog(@"季伯归类: 动作 %@ 失败 %@", sel, e);
	}
}

- (void)jbStarTap:(UIButton *)btn {
	NSString *sig = btn.accessibilityIdentifier;
	if (![sig isKindOfClass:[NSString class]] || !sig.length) return;
	BOOL hidden = [[self jbFavorites] containsObject:sig];
	[self jbToggleFavoriteForSignature:sig];
	AudioServicesPlaySystemSound(1519);
	(void)hidden;
	_specifiers = [self jbBuildSpecifiers];
	[self reloadSpecifiers];
}

- (void)jbHideTap:(UIButton *)btn {
	NSInteger idx = btn.tag - JBHideButtonTagBase;
	if (idx < 0 || idx >= (NSInteger)_cleanupLabels.count) return;
	NSString *label = _cleanupLabels[idx];
	BOOL hidden = [[self jbHiddenLabels] containsObject:label];
	[self jbSetHidden:!hidden forLabel:label];
	_specifiers = [self jbBuildSpecifiers];
	[self reloadSpecifiers];
}

// 这些行由我们自己挂透明按钮处理点击，不依赖表格 delegate
- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
	@try { [super tableView:tableView willDisplayCell:cell forRowAtIndexPath:indexPath]; } @catch (NSException *e) {}

	@try {
		PSSpecifier *spec = [self jbSpecifierForIndexPath:indexPath inTable:tableView];

		// 1) 根页清理行：整行盖一个透明按钮接管点击
		NSNumber *idx = [spec propertyForKey:@"jb_hide_index"];
		UIButton *mask = nil;
		for (UIView *v in cell.contentView.subviews) {
			if ([v isKindOfClass:[UIButton class]] && v.tag >= JBHideButtonTagBase && v.tag < JBStarButtonTagBase) { mask = (UIButton *)v; break; }
		}
		if ([idx isKindOfClass:[NSNumber class]]) {
			if (!mask) {
				mask = [UIButton buttonWithType:UIButtonTypeCustom];
				mask.backgroundColor = [UIColor clearColor];
				[mask addTarget:self action:@selector(jbHideTap:) forControlEvents:UIControlEventTouchUpInside];
				[cell.contentView addSubview:mask];
			}
			mask.hidden = NO;
			mask.tag = JBHideButtonTagBase + [idx integerValue];
			mask.frame = cell.contentView.bounds;
			mask.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		} else {
			mask.hidden = YES;
		}

		// 1b) 普通动作按钮行（恢复默认顺序、未纳入归类等）：也盖一个遮罩，否则 PSButtonCell 点不动
		NSString *act = [spec propertyForKey:@"jb_action"];
		UIButton *actMask = nil;
		for (UIView *v in cell.contentView.subviews) {
			if ([v isKindOfClass:[UIButton class]] && v.tag >= JBActionMaskTagBase) { actMask = (UIButton *)v; break; }
		}
		if (![idx isKindOfClass:[NSNumber class]] && [act isKindOfClass:[NSString class]] && act.length) {
			if (!actMask) {
				actMask = [UIButton buttonWithType:UIButtonTypeCustom];
				actMask.tag = JBActionMaskTagBase;
				actMask.backgroundColor = [UIColor clearColor];
				[actMask addTarget:self action:@selector(jbActionMaskTap:) forControlEvents:UIControlEventTouchUpInside];
				[cell.contentView addSubview:actMask];
			}
			NSString *arg = [spec propertyForKey:@"jb_actionArg"];
			actMask.accessibilityIdentifier = [NSString stringWithFormat:@"%@\n%@", act, ([arg isKindOfClass:[NSString class]] ? arg : @"")];
			actMask.hidden = NO;
			actMask.frame = cell.contentView.bounds;
			actMask.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		} else {
			actMask.hidden = YES;
		}

		// 2) 插件行：右侧常驻星标，点它置顶/取消
		NSString *sig = [spec propertyForKey:@"jb_id"];
		UIButton *star = nil;
		for (UIView *v in cell.contentView.subviews) {
			if ([v isKindOfClass:[UIButton class]] && v.tag >= JBStarButtonTagBase) { star = (UIButton *)v; break; }
		}
		if (![sig isKindOfClass:[NSString class]] || !sig.length || tableView.isEditing) {
			star.hidden = YES;
		} else {
			if (!star) {
				star = [UIButton buttonWithType:UIButtonTypeCustom];
				star.tag = JBStarButtonTagBase;
				star.titleLabel.font = [UIFont systemFontOfSize:22];
				[star addTarget:self action:@selector(jbStarTap:) forControlEvents:UIControlEventTouchUpInside];
				[cell.contentView addSubview:star];
			}
			BOOL fav = [[self jbFavorites] containsObject:sig];
			star.hidden = NO;
			star.accessibilityIdentifier = sig;
			[star setTitle:(fav ? @"★" : @"☆") forState:UIControlStateNormal];
			[star setTitleColor:(fav ? [UIColor systemOrangeColor] : [UIColor secondaryLabelColor])
			            forState:UIControlStateNormal];
			CGFloat w = 34.0f;
			star.frame = CGRectMake(cell.contentView.bounds.size.width - w - 34.0f, 0, w,
			                        cell.contentView.bounds.size.height);
			star.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleHeight;
		}
	} @catch (NSException *e) {}
}

#pragma mark - 选择行

// 任意一段的行都要能拿到自己的 specifier：优先问 cell，其次按 _specifiers 走一遍分组
- (PSSpecifier *)jbSpecifierForIndexPath:(NSIndexPath *)indexPath inTable:(UITableView *)tableView {
	@try {
		UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
		if ([cell respondsToSelector:@selector(specifier)]) {
			id s = [(id)cell specifier];
			if ([s isKindOfClass:[PSSpecifier class]]) return s;
		}
	} @catch (NSException *e) {}

	NSInteger section = -1, row = 0;
	for (PSSpecifier *s in _specifiers) {
		if (![s isKindOfClass:[PSSpecifier class]]) continue;
		BOOL isGroup = NO;
		@try { isGroup = ([s cellType] == PSGroupCell); } @catch (NSException *e) {}
		if (isGroup) { section++; row = 0; continue; }
		if (section == (NSInteger)indexPath.section && row == (NSInteger)indexPath.row) return s;
		row++;
	}
	return nil;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	PSSpecifier *spec = nil;
	@try {
		if (indexPath.section == _entrySection && indexPath.row < (NSInteger)_entrySpecs.count) spec = _entrySpecs[indexPath.row];
	} @catch (NSException *e) {}
	if (!spec) spec = [self jbSpecifierForIndexPath:indexPath inTable:tableView];

	NSString *jbAction = [spec propertyForKey:@"jb_action"];
	if (jbAction.length) {
		[tableView deselectRowAtIndexPath:indexPath animated:YES];
		NSString *arg = [spec propertyForKey:@"jb_actionArg"];
		@try {
			if (arg) {
				[self performSelector:NSSelectorFromString(jbAction) withObject:arg];
			} else {
				[self performSelector:NSSelectorFromString(jbAction) withObject:nil];
			}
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

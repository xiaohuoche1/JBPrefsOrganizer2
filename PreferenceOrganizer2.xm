#import "PreferenceOrganizer2.h"
#import <objc/runtime.h>

// 基于 PreferenceOrganizer2 (RootHide/rootless 移植分支) 的骨架：
// 保留它的三个分类控制器、设置面板和 hook 位置（直接改 -specifiers 返回的表），
// 只把原来那套按 iOS 11 分组序号（STORE / CASTLE / 第 3、4、5 组…）的启发式
// 换成一个按 bundle 路径分类的函数。

@interface PSUIPrefsListController : PSListController
@end

static NSMutableArray *AppleAppSpecifiers = nil;
static NSMutableArray *SocialAppSpecifiers = nil;
static NSMutableArray *TweakSpecifiers = nil;
static NSMutableArray *AppStoreAppSpecifiers = nil;

static NSString *appleAppsLabel = nil;
static NSString *tweaksLabel = nil;
static NSString *appStoreAppsLabel = nil;

static BOOL shouldSyslogSpam = NO;
static BOOL shouldShowAppleApps = YES;
static BOOL shouldShowTweaks = YES;
static BOOL shouldShowAppStoreApps = YES;

#pragma mark - 偏好设置

static void PO2InitPrefs(void) {
	PO2SyncPrefs();
	PO2BoolPref(shouldShowAppleApps, ShowAppleApps, 1);
	PO2BoolPref(shouldShowTweaks, ShowTweaks, 1);
	PO2BoolPref(shouldShowAppStoreApps, ShowAppStoreApps, 1);
	PO2StringPref(appleAppsLabel, AppleAppsName, @"系统应用");
	PO2StringPref(tweaksLabel, TweaksName, @"插件");
	PO2StringPref(appStoreAppsLabel, AppStoreAppsName, @"应用");
}

#pragma mark - 分类

// 入口常常把 bundle 存成 bundle id 字符串而不是路径，按常见位置找一下文件
static NSString *PO2FindPrefBundlePath(NSString *bundleID) {
	if (![bundleID isKindOfClass:[NSString class]] || bundleID.length < 3) return nil;
	if ([bundleID rangeOfString:@".bundle"].location != NSNotFound) return bundleID;

	NSString *name = [bundleID stringByAppendingString:@".bundle"];
	NSArray *dirs = @[
		PO2JBPath(@"/Library/PreferenceBundles"),
		@"/Library/PreferenceBundles",
		@"/System/Library/PreferenceBundles"
	];
	for (NSString *dir in dirs) {
		NSString *p = [dir stringByAppendingPathComponent:name];
		if ([[NSFileManager defaultManager] fileExistsAtPath:p]) return p;
	}
	return nil;
}

static BOOL PO2IsGroup(id spec) {
	if (!spec) return NO;
	SEL sel = NSSelectorFromString(@"isGroupSpecifier");
	Method m = class_getInstanceMethod(object_getClass(spec), sel);
	if (m) {
		BOOL (*imp)(id, SEL) = (BOOL (*)(id, SEL))method_getImplementation(m);
		return imp(spec, sel);
	}
	id cell = [spec propertyForKey:@"cell"];
	Class groupCell = objc_getClass("PSGroupCell");
	if (cell && object_isClass(cell) && (Class)cell == groupCell) return YES;
	return NO;
}

static NSString *PO2BundlePathForSpecifier(PSSpecifier *s) {
	id detail = [s propertyForKey:@"detail"];
	NSString *path = nil;

	if (detail && object_isClass(detail)) {
		path = [NSBundle bundleForClass:(Class)detail].bundlePath;
	} else if ([detail isKindOfClass:[NSString class]] && [(NSString *)detail length]) {
		Class cls = NSClassFromString(detail);
		if (cls) path = [NSBundle bundleForClass:cls].bundlePath;
	}

	if (!path.length) {
		id b = [s propertyForKey:@"bundle"];
		if ([b isKindOfClass:[NSBundle class]]) path = [(NSBundle *)b bundlePath];
		else if ([b isKindOfClass:[NSString class]]) path = PO2FindPrefBundlePath(b);
		else if ([b respondsToSelector:@selector(bundlePath)]) path = [b bundlePath];
	}

	if (!path.length) {
		id bp = [s propertyForKey:@"bundlePath"];
		if ([bp isKindOfClass:[NSString class]]) path = bp;
	}
	if (!path.length) {
		id p = [s propertyForKey:@"path"];
		if ([p isKindOfClass:[NSString class]]) path = p;
	}
	if (!path.length) {
		id target = [s propertyForKey:@"target"];
		if (target) path = [NSBundle bundleForClass:object_getClass(target)].bundlePath;
	}
	if (!path.length) {
		id ident = [s propertyForKey:@"identifier"];
		if ([ident isKindOfClass:[NSString class]]) path = PO2FindPrefBundlePath(ident);
	}
	if (![path isKindOfClass:[NSString class]]) return nil;
	return path;
}

// 系统项 → system；插件（含 roothide 的 jbroot，路径里可能带 Containers）→ tweak；其余 App → app
static NSString *PO2CategoryForSpecifier(PSSpecifier *s) {
	NSString *path = PO2BundlePathForSpecifier(s);
	if (!path.length) {
		// 解析不到路径时按 identifier 兜底：com.apple.* 归系统，其余带点的归插件
		id ident = [s propertyForKey:@"identifier"];
		if ([ident isKindOfClass:[NSString class]] && [(NSString *)ident length]) {
			NSString *i = ident;
			if ([i hasPrefix:@"com.apple."] || [i hasPrefix:@"com.apple"]) return @"system";
			if ([i rangeOfString:@"."].location != NSNotFound) return @"tweak";
		}
		return nil;
	}

	if ([path rangeOfString:@"/System/Library/"].location != NSNotFound) return @"system";
	if ([path rangeOfString:@"/Library/PreferenceBundles/"].location != NSNotFound) return @"tweak";
	if ([path rangeOfString:@"/Containers/"].location != NSNotFound) return @"app";
	if ([path rangeOfString:@"/Applications/"].location != NSNotFound) return @"app";
	return nil;
}

#pragma mark - 重排

static PSSpecifier *PO2LinkSpecifier(NSString *label, NSString *category, Class detail, NSString *iconPath, PSListController *target) {
	PSSpecifier *link = [PSSpecifier preferenceSpecifierNamed:label
	                                                   target:target
	                                                      set:NULL
	                                                      get:NULL
	                                                   detail:detail
	                                                     cell:[PSTableCell cellTypeFromString:@"PSLinkCell"]
	                                                     edit:nil];
	[link setProperty:@YES forKey:@"po2Marker"];
	[link setProperty:category forKey:@"po2Category"];
	if (iconPath.length) {
		UIImage *icon = [UIImage imageWithContentsOfFile:iconPath];
		if (icon) [link setProperty:icon forKey:@"iconImage"];
	}
	return link;
}

static BOOL PO2OrganizeSpecifiers(NSMutableArray *specs, PSListController *root) {
	if (!specs.count) return NO;

	NSMutableArray *tweaks = [NSMutableArray array];
	NSMutableArray *toRemove = [NSMutableArray array];

	for (PSSpecifier *sp in [specs copy]) {
		if ([sp propertyForKey:@"po2Marker"]) { [toRemove addObject:sp]; continue; }
		if (PO2IsGroup(sp)) continue;
		if (![PO2CategoryForSpecifier(sp) isEqualToString:@"tweak"]) continue;
		[tweaks addObject:sp];
		[toRemove addObject:sp];
	}

	if (!toRemove.count && !tweaks.count) return NO;
	[specs removeObjectsInArray:toRemove];
	TweakSpecifiers = tweaks;

	if (!tweaks.count) return toRemove.count > 0;

	// 只插一条 PSLinkCell，不新建 PSGroupCell：
	// 根页是 grouped 表，一个 group 就是一节，凭空多一节会让 Apple 的
	// vpn/蓝牙生成器在 endUpdates 时抛 "invalid number of sections"（1.0.5/1.0.6 崩因）。
	PSSpecifier *link = PO2LinkSpecifier([NSString stringWithFormat:@"插件（%lu）", (unsigned long)tweaks.count],
	                                     @"tweak", [TweakSpecifiersController class], nil, root);

	// 落点必须在已有的节里：index 0 位于第一个 group 之前，会凭空开一个新节，
	// 那正是 UITableView "invalid number of sections" 的来源。
	NSUInteger idx = specs.count;
	if (idx > 0 && PO2IsGroup(specs[idx - 1])) idx -= 1;    // 末尾是分组头就插到它前面
	[specs insertObject:link atIndex:idx];
	return YES;
}

#pragma mark - 分类页

@implementation AppleAppSpecifiersController
-(NSArray *) specifiers {
	if (!_specifiers) self.specifiers = AppleAppSpecifiers ?: [NSMutableArray array];
	return _specifiers;
}
-(void) viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	self.specifiers = AppleAppSpecifiers ?: [NSMutableArray array];
	[self reloadSpecifiers];
}
@end

@implementation TweakSpecifiersController
-(NSArray *) specifiers {
	if (!_specifiers) self.specifiers = TweakSpecifiers ?: [NSMutableArray array];
	return _specifiers;
}
-(void) viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	self.specifiers = TweakSpecifiers ?: [NSMutableArray array];
	[self reloadSpecifiers];
}
@end

@implementation AppStoreAppSpecifiersController
-(NSArray *) specifiers {
	if (!_specifiers) self.specifiers = AppStoreAppSpecifiers ?: [NSMutableArray array];
	return _specifiers;
}
-(void) viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	self.specifiers = AppStoreAppSpecifiers ?: [NSMutableArray array];
	[self reloadSpecifiers];
}
@end

@implementation SocialAppSpecifiersController
-(NSArray *) specifiers {
	if (!_specifiers) self.specifiers = SocialAppSpecifiers ?: [NSMutableArray array];
	return _specifiers;
}
@end

#pragma mark - 根页

static BOOL po2Organizing = NO;
static BOOL po2Done = NO;
static BOOL po2Scheduled = NO;

// 只改 _specifiers 实例变量，不调 setSpecifiers:；
// 改完立刻 reloadSpecifiers，让 UITableView 与数组同步，
// 否则 Apple 后续的 vpn/蓝牙等批量更新会拿旧行数算 index path 直接抛异常（1.0.4 崩因）。
static void PO2OrganizeRoot(PSListController *self) {
	if (po2Organizing || po2Done) return;
	po2Organizing = YES;

	Ivar iv = class_getInstanceVariable([PSListController class], "_specifiers");
	NSMutableArray *specs = iv ? object_getIvar(self, iv) : nil;
	if (!specs) {
		// 懒加载：先让 PSListController 自己把列表建出来
		specs = [self specifiers];
		if (iv && specs) object_setIvar(self, iv, specs);
	}
	BOOL changed = NO;
	if (specs) {
		if (![specs isKindOfClass:[NSMutableArray class]]) {
			specs = [specs mutableCopy];
			if (iv) object_setIvar(self, iv, specs);
		}
		PO2InitPrefs();
		changed = PO2OrganizeSpecifiers(specs, self);
	}
	po2Done = YES;
	po2Organizing = NO;

	if (changed) [self reloadSpecifiers];
}

%hook PSUIPrefsListController

// 不在 viewDidLoad 里动数组：那时 Apple 的 VPN/蓝牙生成器还没跑完，
// 抢在它们前面改结构会让它们的 begin/endUpdates 与表格行数对不上（1.0.5/1.0.6 的崩溃）。
// 改到首次 viewDidAppear 之后延迟 0.4s，等 Apple 这轮更新全部落地再重排。
-(void) viewDidAppear:(BOOL)animated {
	%orig;
	if (po2Done || po2Scheduled) return;
	po2Scheduled = YES;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		PO2OrganizeRoot(self);
	});
}

-(void) _setupiCloudSpecifier:(id)specifier {
	if (!specifier) return;
	%orig;
}

-(void) _setupiCloudSpecifierAsync:(id)specifier {
	if (!specifier) return;
	%orig;
}

-(void) appleAccountsDidChange {
	if (![self specifierForID:@"CASTLE"]) return;
	%orig;
}

-(void) bluetoothPowerChanged:(id)note {
	if (![self specifierForID:@"BLUETOOTH"] && ![self specifierForID:@"Bluetooth"]) return;
	%orig;
}

-(void) vpnSpecifierGeneratorDidUpdate:(id)generator {
	if (![self specifierForID:@"VPN"]) return;
	%orig;
}



%end

%hook PSListController
-(void) replaceContiguousSpecifiers:(NSArray *)specifiers withSpecifiers:(NSArray *)replacement animated:(BOOL)animated {
	%orig(specifiers, replacement, NO);
}
%end

%ctor {
	%init();
}

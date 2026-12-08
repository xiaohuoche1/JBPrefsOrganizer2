// 季伯归类 · 注入侧
//
// 目标：设置根页只留一个「季伯归类」入口，点进去是全部已安装插件的列表。
// 做法（低风险）：
//   1. 只在 PSUIPrefsListController 的 -specifiers 返回值里做“删行 + 挪一格”，
//      绝不新增/移动系统分组，绝不改动系统项，所以蓝牙/Wi‑Fi/iCloud/VPN 生成器
//      的回调仍能按 identifier 找到自己的 specifier（前面几版的崩溃就是搬了系统组）。
//   2. 需要删掉的只是 PreferenceLoader 登记的第三方插件入口，判定依据是现场扫描
//      /Library/PreferenceLoader/Preferences 得到的 detail 类名与 bundle 名，
//      不写死任何插件名单。
//   3. 自己的入口挪到第一段第一行，也就是打开设置第一眼看到的位置。
//   4. PreferenceLoader 是异步补入口的，所以根页出现后补做两轮清理（必要时重载）。
#import "PreferenceOrganizer2.h"
#import <objc/runtime.h>

static const void *JBTagKey = &JBTagKey;

static NSMutableSet *JBTweakDetailNames = nil;
static NSMutableSet *JBTweakBundleNames = nil;
static NSTimeInterval JBScanStamp = 0;
static int JBRemovedThisPass = 0;
static BOOL JBForceRepass = NO;
static BOOL JBAppearedOnce = NO;

static NSArray *JBDirs(void) {
	static NSArray *dirs = nil;
	if (!dirs) {
		dirs = [[NSArray alloc] initWithObjects:PO2JBPath(@"/Library/PreferenceLoader/Preferences"),
		                                          @"/Library/PreferenceLoader/Preferences", nil];
	}
	return dirs;
}

static void JBScanEntries(void) {
	NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
	if (JBTweakDetailNames && now - JBScanStamp < 5.0) return;
	JBScanStamp = now;

	// 注意：本 dylib 是 MRC 编译，静态指针必须自己持有，否则 autorelease pool 一倒就成了野指针，
	// 下一次扫描/比对时就是 SIGBUS（1.1.0 首版正是死在这里）。
	NSMutableSet *classes = [[NSMutableSet alloc] init];
	NSMutableSet *bundles = [[NSMutableSet alloc] init];
	NSFileManager *fm = [NSFileManager defaultManager];

	for (NSString *dir in JBDirs()) {
		NSArray *files = [fm contentsOfDirectoryAtPath:dir error:nil];
		for (NSString *file in files) {
			if (![file.pathExtension isEqualToString:@"plist"]) continue;
			@try {
				NSDictionary *root = [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:file]];
				NSDictionary *entry = root[@"entry"];
				if (![entry isKindOfClass:[NSDictionary class]]) continue;

				id bundle = entry[@"bundle"];
				if ([bundle isKindOfClass:[NSString class]] && ![bundle hasPrefix:@"com.apple"]) {
					[bundles addObject:bundle];
				}
				id detail = entry[@"detail"];
				if ([detail isKindOfClass:[NSString class]]) {
					[classes addObject:detail];
				}
			} @catch (NSException *e) {
				NSLog(@"季伯归类: 扫描 %@ 失败 %@", file, e);
			}
		}
	}

	NSMutableSet *oldClasses = JBTweakDetailNames;
	JBTweakDetailNames = classes;
	[oldClasses release];

	NSMutableSet *oldBundles = JBTweakBundleNames;
	JBTweakBundleNames = bundles;
	[oldBundles release];
}

static NSString *JBStringProperty(PSSpecifier *spec, NSString *key) {
	id v = nil;
	@try { v = [spec propertyForKey:key]; } @catch (NSException *e) {}
	return [v isKindOfClass:[NSString class]] ? v : nil;
}

// detail 属性可能是 Class 对象，也可能是类名字符串
static NSString *JBDetailName(PSSpecifier *spec) {
	id v = nil;
	@try { v = [spec propertyForKey:@"detail"]; } @catch (NSException *e) {}
	if (!v) return nil;
	if ([v isKindOfClass:[NSString class]]) return v;

	Class c = (Class)v;
	if (c && class_isMetaClass(object_getClass((id)c))) return NSStringFromClass(c);
	return nil;
}

static PSSpecifier *JBMakeSelfCell(void) {
	@try {
		NSString *bundlePath = PO2JBPath(@"/Library/PreferenceBundles/POPreferences.bundle");
		NSBundle *b = [NSBundle bundleWithPath:bundlePath];
		@try { [b load]; } @catch (NSException *e) {}

		Class detail = NSClassFromString(@"JBTweakFolderController");
		if (!detail) return nil;

		PSSpecifier *spec = [PSSpecifier preferenceSpecifierNamed:@"季伯归类"
		                                                    target:nil
		                                                       set:NULL
		                                                       get:NULL
		                                                    detail:detail
		                                                      cell:PSLinkCell
		                                                      edit:nil];
		[spec setProperty:@"POPreferences" forKey:@"bundle"];
		[spec setProperty:@"PreferenceOrganizer2.png" forKey:@"icon"];
		[spec setProperty:@(YES) forKey:@"isController"];
		return spec;
	} @catch (NSException *e) {
		NSLog(@"季伯归类: 造入口失败 %@", e);
		return nil;
	}
}

%hook PSUIPrefsListController

- (id)specifiers {
	id result = %orig;
	if (![result isKindOfClass:[NSArray class]]) return result;
	if (!JBForceRepass && objc_getAssociatedObject(result, JBTagKey)) return result;

	// 只在主线程改表；后台队列（PreferencesUI 的 Loading 队列）只读不碰
	if (![NSThread isMainThread]) return result;
	// 防重入：本方法在生成器回调和我们的整理里都可能被再次调到
	static BOOL jbBusy = NO;
	if (jbBusy) return result;
	jbBusy = YES;

	@try {
		JBScanEntries();

		NSMutableArray *target = nil;
		BOOL immutable = ![result isKindOfClass:[NSMutableArray class]];
		if (immutable) target = [[result mutableCopy] autorelease];
		else target = (NSMutableArray *)result;

		PSSpecifier *mine = nil;
		NSMutableArray *drop = [NSMutableArray array];

		for (PSSpecifier *spec in target) {
			if (![spec isKindOfClass:[PSSpecifier class]]) continue;
			NSString *detailName = JBDetailName(spec);
			NSString *bundleName = JBStringProperty(spec, @"bundle");

			BOOL isMine = (detailName && [detailName isEqualToString:@"JBTweakFolderController"]) ||
			              (bundleName && [bundleName isEqualToString:@"POPreferences"]);
			if (isMine) {
				if (!mine) mine = spec;
				else [drop addObject:spec];
				continue;
			}
			if (detailName && [JBTweakDetailNames containsObject:detailName]) {
				[drop addObject:spec];
				continue;
			}
			if (bundleName && [JBTweakBundleNames containsObject:bundleName]) {
				[drop addObject:spec];
				continue;
			}
		}

		for (PSSpecifier *spec in drop) {
			[target removeObjectIdenticalTo:spec];
			JBRemovedThisPass++;
		}

		if (!mine && [target count] > 1) {
			mine = JBMakeSelfCell();
			if (mine) [target insertObject:mine atIndex:1];
		}

		if (mine) {
			// 放在第一段第一行（分组行之后），只挪一格，不动分组结构
			NSUInteger cur = [target indexOfObjectIdenticalTo:mine];
			NSUInteger want = target.count > 1 ? 1 : 0;
			if (cur != NSNotFound && cur != want) {
				[target removeObjectIdenticalTo:mine];
				if (want > target.count) want = target.count;
				[target insertObject:mine atIndex:want];
			}
		}

		objc_setAssociatedObject(result, JBTagKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		JBForceRepass = NO;

		jbBusy = NO;
		if (immutable) return target;
		return result;
	} @catch (NSException *e) {
		NSLog(@"季伯归类: 整理根页失败 %@", e);
		JBForceRepass = NO;
		jbBusy = NO;
	}
	return result;
}

- (void)viewDidAppear:(BOOL)animated {
	%orig;
	@try {
		if (JBAppearedOnce) return;
		JBAppearedOnce = YES;

		// PreferenceLoader 补入口是异步的，补两轮清理
		NSArray *delays = @[ @2.0, @4.5 ];
		for (NSNumber *d in delays) {
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)([d doubleValue] * NSEC_PER_SEC)),
			               dispatch_get_main_queue(), ^{
				@try {
					JBForceRepass = YES;
					JBRemovedThisPass = 0;
					[self specifiers];
					BOOL changed = (JBRemovedThisPass > 0);
					JBForceRepass = NO;
					if (changed) [self reloadSpecifiers];
				} @catch (NSException *e) {
					NSLog(@"季伯归类: 补清理失败 %@", e);
				}
			});
		}
	} @catch (NSException *e) {
		NSLog(@"季伯归类: viewDidAppear 失败 %@", e);
	}
}

%end

%ctor {
	%init();
}

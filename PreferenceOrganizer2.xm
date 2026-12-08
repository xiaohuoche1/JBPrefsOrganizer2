// 季伯归类 · 注入侧（1.2.0）
//
// 两次真机崩溃的结论：
//   1.1.0 SIGBUS：本 dylib 是 MRC，静态集合用了 autorelease 对象，池子一倒就是野指针。
//   1.1.1 SIGABRT：栈是 updateSpyglassWithCompletion → PSListController reloadSpecifier:
//   → UITableView _Bug_Detected_In_Client_Of_UITableView_Invalid_Batch_Updates。
//   也就是说：设置根页的异步生成器正在对表格做“批量增删行”时，我们从 specifier 数组里
//   抽了行，表格与数组的行数对不上，UIKit 直接抛异常终止进程。
//
// 所以 1.2.0 的硬规则：
//   * 只在“表格还没铺任何行”的那一次 -specifiers 里改一次（开机进程内仅一次），
//     改完就锁死，之后任何生成器回调都不再动数组；
//   * 不 reloadSpecifiers、不延时补清理、不在主线程动画期间插行删行；
//   * 只删第三方插件行，系统分组与系统项一个不动。
#import "PreferenceOrganizer2.h"
#import <objc/runtime.h>

static NSMutableSet *JBTweakDetailNames = nil;   // 自持有（MRC）
static NSMutableSet *JBTweakBundleNames = nil;   // 自持有（MRC）
static NSTimeInterval JBScanStamp = 0;
static BOOL JBRootPassDone = NO;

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

	NSMutableSet *old = JBTweakDetailNames;
	JBTweakDetailNames = classes;
	[old release];

	old = JBTweakBundleNames;
	JBTweakBundleNames = bundles;
	[old release];
}

static NSString *JBStringProperty(PSSpecifier *spec, NSString *key) {
	id v = nil;
	@try { v = [spec propertyForKey:key]; } @catch (NSException *e) {}
	return [v isKindOfClass:[NSString class]] ? v : nil;
}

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
	if (JBRootPassDone) return result;

	// 只允许“表格还空着”时改；表格一有行就锁死，绝不与生成器抢行号
	UITableView *tv = nil;
	@try { tv = self.tableView; } @catch (NSException *e) {}
	if (tv && [tv numberOfSections] > 0) return result;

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
		}

		if (!mine && [target count] > 1) {
			mine = JBMakeSelfCell();
			if (mine) [target insertObject:mine atIndex:1];
		}

		if (mine) {
			// 第一段第一行（分组行之后），只换位置，不改行数
			NSUInteger cur = [target indexOfObjectIdenticalTo:mine];
			NSUInteger want = target.count > 1 ? 1 : 0;
			if (cur != NSNotFound && cur != want) {
				[target removeObjectIdenticalTo:mine];
				if (want > target.count) want = target.count;
				[target insertObject:mine atIndex:want];
			}
		}

		JBRootPassDone = YES;

		if (immutable) return target;
		return result;
	} @catch (NSException *e) {
		NSLog(@"季伯归类: 整理根页失败（保持原样）%@", e);
		JBRootPassDone = YES;
	}
	return result;
}

%end

%ctor {
	%init();
}

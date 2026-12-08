#import "PreferenceOrganizer2.h"

// 1.0.10 起本 dylib 不再注入任何 hook：
// iOS 16.5 设置根页的 VPN/蓝牙/iCloud 生成器会做带动画的行替换，
// 任何外部结构性改动都会让 UITableView 的节数校验失败（前面多版崩溃均源于此）。
// 归类改由设置包里的容器页 JBTweakFolderController 完成，根页零改动。

%ctor {
	%init();
}

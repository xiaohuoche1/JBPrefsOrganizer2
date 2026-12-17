# 季伯归类 2.0.8 · 归类入口图标

- 「插件归类」紫底单拼图、「应用归类」蓝底四宫格，两个入口图标相互区分；主图标与包图标为紫底四宫格。
- 自身「季伯归类」入口随插件归类收纳；关闭插件分控或总控时回到原生首页，可随时重新开启。
- 首页主动重识别稍后就绪的应用目录；目录更新后异步刷新行高缓存，无需先进入应用归类。
- 原生二级异步行弱观察、双向映射校验、稳定排序；只在目录真实改变时刷新。滚动和原生更新期间延迟执行。
- 保留 2.0.6 全部开关、图标、收藏、排序与自定义外观及耳机定位修复，存储路径不变。

升级后完整关闭再打开设置。插件归类初始为“常用”，未收藏自身入口时请切到“全部”。仅选择与你越狱环境一致的一个包。请按 RELEASE_NOTES.md 的清单实机验收；云端编译和静态验签不代表 UIKit 已实测。下方为历史说明，当前行为以本节为准。

# 季伯归类 2.0.6 · 总开关与分开关

## 本版新增

- 设置首页保留独立「季伯归类」设置入口，三个开关全关也不会消失。
- 总开关「启用归类」，分开关「插件归类」「应用归类」，升级默认均开启。
- 关闭某项即恢复该类原生设置入口；全关移除自定义归类卡片。返回设置首页自动刷新。
- 只打开一类时使用单行卡片；保留网络组自适应、原生箭头及耳机动态定位修复。
- 总开关关闭不会覆盖分开关的选择，也不会删除收藏、排序、自定义名称、图标或入口外观。
- Controls.plist 独立保存，State.plist / Applications.plist 数据不迁移。保存失败回滚 UI 并提示。
- 按本次提供的图片更新插件与设置入口图标，小图裁去文字以保证 29pt 清晰；已有自定义入口图标继续优先。
- 归类页右上角「…」也可进入「归类开关…」。应用原图标与赞助/QQ群功能保留。

## 安装与验证

包 ID 不变，可从 2.0.5 覆盖升级。请选择适合越狱环境的 RootHide 或 rootless 一个包，勿混装。安装后按包管理器提示载入界面，完整关闭再打开「设置」。独立设置入口在原生插件设置区域，必要时向下滚动。

编译使用公开 GitHub Actions、macos-latest、Apple Xcode、固定版本 roothide/theos；仓库保持公开，不自动改 main、创建 Release、上传 APT、安装或注入。

本地 portable C / source guardrails、云端真实 Foundation 控制存储和原数据存储测试、Apple codesign 严格验证与包结构检查各自独立。**没有完成 iPhone 真机/ UIKit 验收**，静态通过不代表已确认所有越狱环境与 PreferenceLoader 版本的运行结果。

重点实测：总开关关/开、只开插件、只开应用、两个分开关都关、设置冷启动、已有收藏和外观保留，以及耳机连接/断开后的入口位置。

---
以下为历史说明；当前行为以本节为准。

# 季伯归类 2.0.5 · 双归类

同一包 ID 可直接升级。首页顺序：插件归类、应用归类、飞行模式。识别不到网络组时保留双行独立卡片。应用仅收录设置首页有原生入口且可确认已安装的第三方应用；无法确认的行留在原位。两页分别支持搜索、常用、拖动排序、改名、换图标及入口外观设置。重置仅影响当前归类。保留插件 State.plist，应用使用 Applications.plist。请按环境选择一个包，关闭设置再打开后验证。下方为历史说明，以本段为准。

# 季伯归类 2.0.3 · 拼接测试版

同版本重新安装。识别到网络组时，入口紧接飞行模式上方，使用 UIKit 原生箭头和单像素分隔线；未识别时回退到独立入口。以下为上一版说明。

# 季伯归类 2.0.3

针对 iOS 16.5 RootHide 中“设置”在 `libobjc readClass` 注册类时退出的问题。用 Apple Xcode 重新构建，检查 arm64e 的 Objective-C 镜像标志，以及每个类和元类的 isa、superclass、class_ro 认证记录。不要使用之前在非 Apple 工具链构建的 2.0.2 账户卡片包。

## 使用和升级

- 适配目标 iOS 15.0–17.3.1。按越狱环境选择 roothide（隐根）或 rootless（无根），不要混装。2.0.3 可覆盖同方案 2.0.2，包 ID 为 `com.jiboteng.prefsorganizer`。请勿同时启用多个归类插件。
- 按包管理器提示重新载入界面，彻底关闭再打开“设置”。在账户/个人资料下方找到“插件归类”。入口没有副标题，不读取用户姓名定位。
- “全部”中点星标收藏，“常用”和“全部”各有独立排序。点编辑拖动，可按原名或自定义名搜索。临时卸载的插件保留设置。
- 首页入口名称/图标：进入归类页 → 右上角「…」→「入口名称与图标…」。可改名、选照片、隐藏图标、恢复默认。点保存才写入。隐藏图标不影响文字入口。图标缩略至最多 256×256。取消导入不改已保存数据。
- 沿用 Application Support 下 `com.jiboteng.prefsorganizer.v2/State.plist`，收藏、排序、单插件名称和图标不迁移；入口外观通过独立键 `entryAppearance` 保存。

## 设置集成

不增加、移除或重排首页原生 specifier 行。只对已收纳行使用零高度与不可见处理。按缓存的账户分组添加页脚；网络分组在首位时附在原生表头后。回调不查询行数、分组数或分组坐标，避免旧版布局递归。只收纳能确认是 PreferenceLoader 或第三方 PreferenceBundles 的链接。归类页复用原生对象和 owner 打开设置面板，不二次解析，不手动加载插件库，不联网。部分空分组可能保留间距。

## 编译与验证

使用 macOS / 完整 Apple Xcode、iPhoneOS SDK、roothide/theos（含完整子模块）、ldid、GNU make 和 dpkg。`THEOS` 指向工具目录。进入 `Organizer/`，按所需方案分别执行：

```sh
python3 tests/test_core.py
python3 tests/test_entry_store.py
make clean package THEOS_PACKAGE_SCHEME=rootless THEOS_PACKAGE_DEBUG=0
python3 tests/verify_deb.py packages/*.deb rootless
# 将已验证的包移出 packages 后再编译另一方案
make clean package THEOS_PACKAGE_SCHEME=roothide THEOS_PACKAGE_DEBUG=0
python3 tests/verify_deb.py packages/*.deb roothide
```

此修复分支 `.github/workflows/organizer-v2.yml` 使用只读仓库权限，生成构建附件，不自动创建 Release 或更新软件源。验证覆盖 2,000 组排序、936 组布局、19 组定位、macOS Foundation / ImageIO 存储回归、双架构及 Apple 严格签名检查。

**未做 iOS 真机验收。** 请重点检查冷启动、入口位置、打开插件面板后返回、收藏与自定义是否保留。若仍闪退，先移除本插件且保留偏好，再提供最新的 Preferences 崩溃日志。详见 [发行说明](RELEASE_NOTES.md)。

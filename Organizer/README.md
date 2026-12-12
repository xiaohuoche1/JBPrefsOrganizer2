# 季伯归类 2.0.1 正式版

iOS **15.0–17.3.1** 越狱设置插件，分别构建 **rootless（无根）** 与 **roothide（隐根）**。两包均以 Apple Xcode 原生编译 arm64 + 现代 arm64e；不要混装两种方案。

## 2.0.1 更新

- 设置首页入口改为连续圆角卡片、40pt 图标、清晰的半粗体标题与短说明；文本按实际宽度换行，适配大字体、深浅色与 RTL，按压使用系统语义颜色，不添加缩放动画。
- 归类页新增概览卡片，展示实际插件和常用数量；统一分段、提示、列表图标和行间距。分段和星标保留至少 44pt 触达区，长名称可换行。
- 沿用 test3 已移除分组高度钩子和行数查询的修复，不收起空分组，不改系统原有行、原生点击分发、用户状态位置与 schema。
- 正式包版本为 **2.0.1**：Debian 将旧的 `2.0.0-test3` 排在裸 `2.0.0` 之后，因此不以降版本方式升级。保留 v2 的收藏、排序、自定义名与图标，无需清除数据。
- 发布渠道为 GitHub Actions 非 prerelease。**“正式版”是发布版本标识，不表示所有系统、越狱和第三方面板已完成真机验收。**

## 已知崩溃的修复沿革

用户 iOS 16.5 / RootHide 崩溃日志确认 test2 在分组高度回调查询 `UITableView numberOfRowsInSection:`，重入 UIKit 分组布局并耗尽主线程栈。test3 起完全移除该回调与查询，本版保留修复。请勿继续使用 test2。当前截图只证明设置首页可显示，不能替代内部面板或新构建的设备测试。

## 功能

- “设置”首页顶部显示 **插件归类** 入口。
- 进入后切换 **常用 / 全部**；给已安装插件设置入口加星收藏。
- 点 **编辑** 后拖动右侧把手排序，常用和全部保存各自顺序；搜索时禁用拖动。
- 每项可以编辑名称、从系统照片选择器导入自定义图标，并单项恢复默认。
- 支持按原名/自定义名搜索；新增插件自动补到全部列表尾部，临时卸载不会自动抹掉已保存配置。
- 用户配置原子写入，图标下采样至最多 256px；不请求读取整个相册，不联网。

## 使用

1. 从 Actions 产物中取与你的越狱环境一致的 `.deb` 安装。
2. 关闭并重新打开“设置”，点击顶部 **插件归类**。
3. 在“全部”里点星号收藏；“常用”显示收藏项。
4. 点“编辑”拖动排序；通过行的编辑入口修改名称与图标。

自定义名称和图标只改变本插件归类页中的显示，不修改其它插件的 bundle、配置面板文件或系统桌面图标。

## 安全的设置集成

本版**不移除、不重排、不插入设置首页的 PSSpecifier 行**，但**对已归类的插件入口采用零高度与不可见/无障碍隐藏**，不再在首页重复展示。系统设置行保持原状；**不改分组标题/页脚高度，全部插件行隐藏后可能保留原生分组间距**。入口使用 `tableHeaderView` 并保留原有表头，避免其它设置异步生成器批量增删时行数不一致。

本版修复 test1 的共同入口重建层：归类页改为 `PSViewController + UITableView`，不再继承 `PSListController` 或持有其 bundle-controller 解析状态；不再在归类页调用 `specifiersFromEntry:`，也不再克隆插件入口。目录仅记录设置首页已经生成的**原 specifier 与原 owner**，点击定位原生原行并委托其 `tableView:didSelectRowAtIndexPath:`，保留原生 lazy / target / action / loadAction / detail 的统一分发。归类页只编辑显示层，不改变原生入口属性。

只收纳能确认来自 PreferenceLoader 注册或第三方 PreferenceBundles 的链接，不扫描系统页、不手动 `dlopen` 插件库。`isController=NO` 产生的非链接 inline 控件仍在设置原位置保留，不将它们有损压成链接。未注册设置入口的后台插件不会凭空出现。test1 全部空白的精确 Apple 私有实现根因尚未取得实测证据，本版去除其共同重建/转移环节并交付测试验证。

用户数据位于系统给设置进程提供的 Application Support 目录下 `com.jiboteng.prefsorganizer.v2/State.plist`。卸载包本身不会清除此用户数据。旧版本的 NSUserDefaults 不会被覆盖，本版使用独立 v2 数据格式。

## 按指定命令编译

仓库 `Organizer/` 目录中运行：

```sh
# 无根
make clean package THEOS_PACKAGE_SCHEME=rootless THEOS_PACKAGE_DEBUG=0

# 隐根
make clean package THEOS_PACKAGE_SCHEME=roothide THEOS_PACKAGE_DEBUG=0
```

需要 roothide/theos、完整子模块、Apple Xcode 的 iPhoneOS SDK、ldid 和 dpkg。GitHub Actions 使用 `macos-latest` 与锁定的 Theos commit，并执行上述原始命令。

工作流：`.github/workflows/organizer-v2.yml`，分支 `feature/favorites-customization`。旧的 main 与旧版工作流不改。

## 验证范围

- 实际 C 排序核心编译并执行 2,000 组随机 case；另执行实际入口纯 C 几何计算的 468 个宽度/字体/安全区/RTL 用例。几何测试不加载 UIKit 字体渲染或私有框架。
- 源码 guardrail 检查设置单进程注入、原子保存、完整根页 getter 不搬行（含负例）、无网络与执行外部命令；保留已知布局重入禁用检查。
- 两种最终 DEB 检查包架构、路径、资源、版本、系统上/下限，Mach-O arm64 与现代 arm64e ABI subtype、iOS 15.0 部署目标，调用 Apple `codesign --verify --strict` 验证签名。
- **上述属于编译与静态检查，尚未进行 iOS 15–17.3.1 各版本真机运行验证。** 设置使用私有 API，支持范围不是对所有越狱组合已逐一实测的声明。不能把正式版发布或源码检查通过等同于新包的设置启动、插件面板内容及返回路径已真机验收。
- 真机验收：冷启动后开普通 bundle / 纯 plist / action-link；搜索、收藏、改名后打开；反复进入返回；确认插件内容正常、返回设置不闪退、首页不重复显示已收纳入口，且 Wi-Fi/蓝牙等系统设置仍正常。

## 升级与冲突

包 ID 沿用 `com.jiboteng.prefsorganizer`，用于替换此前的季伯归类，不要同时启用另一套移动/隐藏设置根页行的归类插件。安装本项目不会自动安装、注入、重启或操作当前设备；Actions 只编译并产出安装包。

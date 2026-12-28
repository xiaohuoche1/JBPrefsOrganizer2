# 季伯归类 2.0.25（保留 2.0.24 的拦截逻辑让页面原地不动；数组下标全部改为 objectAtIndex:，避开 UltraSwitcherIPad 下标钩子）

本版在 2.0.6 的归类修复之上，先于 2.0.8 替换了图标资源，2.0.9 再做界面改版。

- 设置页改为液态玻璃卡片：渐变底、玻璃质感卡片、顶部高光与描边，深浅色各自自适应；分类开关合并为一张卡片，底部为版本行（可点开更新日志）。
- 「插件归类 / 应用归类」列表页头部换玻璃面板：插件紫色、应用蓝色，统计与「常用 / 全部」分段控件收进同一张卡。
- 列表行图标加淡色底托（插件紫、应用蓝），收藏星标跟随主题色；行副标题显示原名或标识。
- 设置首页两个归类入口使用独立图标：「插件归类」iOS 紫 #AF52DE 单拼图，「应用归类」iOS 蓝 #007AFF 四宫格；插件入口此前复用主图标，两个入口外观重复的问题消除。
- 插件主图标与仓库包图标更新为紫底四宫格「季伯归类」，分别为 29/58/87 与 256/116/174。
- 季伯归类自身入口参与插件归类。插件分控或总开关关闭时，该原生入口恢复在首页，仍可重新开启。归类页菜单也保留归类开关。
- 同一原生数组/同一 PSSpecifier 的应用识别信息稍后就绪时，主动重新验证 LaunchServices，不再依赖用户先打开应用归类。
- 首页显示、重返前台期间异步重验证；前 5 秒较密集，之后仅可见首页每 2 秒检查。离开首页或应用不活跃时停止。
- 原生二级异步数据源的对象只弱观察；仅当前 owner 的双向索引映射有效才纳入，按 NSIndexPath 稳定排序，不保留陈旧入口。
- 目录实际改变才增加 revision；首页在主线程异步、滚动空闲且无未提交更新时重新加载原生行高缓存。
- 保留原生行数组、对象和点击 owner，不移动或复制系统原生行。不在表格尺寸/布局回调同步 reload 或查询行数、分组几何。
- 保留 2.0.6 的总开关、分开关、图标、收藏、排序、名称及图标自定义，以及耳机连接动态定位修复。存储路径不变。

## 构建

公开仓库隔离分支 `tmp/organizer-207-coldstart`；Apple Xcode/Theos 编译真正 arm64+arm64e，分别打包 RootHide / rootless。仅注入 `com.apple.Preferences`，iOS 15.0–17.3.1。

```sh
python3 tests/test_core.py
python3 tests/test_catalog.py      # macOS Foundation，生产目录片段 + 平台桩
python3 tests/test_controls.py     # macOS Foundation，真实生产开关模型
python3 tests/test_entry_store.py  # macOS Foundation，真实生产偏好存储
make clean package THEOS_PACKAGE_SCHEME=roothide THEOS_PACKAGE_DEBUG=0
make clean package THEOS_PACKAGE_SCHEME=rootless THEOS_PACKAGE_DEBUG=0
```

Linux 可用 `test_catalog.py --source-only`、`test_controls.py --source-only`，不代表 Foundation 或 UIKit 已运行。

## 实机验收（尚待完成）

编译、源守卫和签名静态验证不等于真机验证。安装后划掉设置重开：

1. 三开默认状态，自身入口应出现在插件归类的“全部”，应用无需先进入归类才隐藏。
2. 杀设置冷启动、多次重开、前后台切换、应用目录延迟超过 5 秒后，仍自动收纳已确认的第三方原生设置入口。
3. 进入自身设置可正常打开总控；关插件分控/总控时自身原生行复原，全关仍能重新打开。
4. 滚动过程中识别变化延迟到空闲刷新，不闪退、不循环重载；耳机连接后的归类卡片位置保持正确。
5. 原收藏、排序、自定义名称/图标及分开关状态应保留。

不是所有安装的 App 都会收录：仅收录设置首页确有原生 PSLinkCell、可确认为已安装 User 应用的第三方入口。系统入口、身份不明或已卸载的应用保持原生。

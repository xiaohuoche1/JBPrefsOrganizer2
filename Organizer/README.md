# 季伯归类 2.0.0-test1

iOS **15.0–17.3.1** 越狱设置插件，分别构建 **rootless（无根）** 与 **roothide（隐根）**。两包均以 Apple Xcode 原生编译 arm64 + 现代 arm64e；不要混装两种方案。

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

本版**不移除、不重排、不插入设置首页的 PSSpecifier 行**。入口使用 `tableHeaderView`，并保留原有表头。旧有插件/系统设置入口仍保留在原位置，避免其它设置异步生成器进行批量增删时发生行数不一致。

第三方设置项通过 PreferenceLoader 的原生 `specifiersFromEntry:sourcePreferenceLoaderBundlePath:title:` 建立，保留原生 bundle 延迟加载、inline pane 和过滤机制；运行时额外入口仅在能确认来自第三方 PreferenceBundles 时补充。不扫描或收藏系统设置页，不会手动 `dlopen` 所有插件库。未注册设置入口的纯后台插件不会凭空出现。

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

- 实际 C 排序核心编译并执行 2,000 组随机 case；包含重复/缺失收藏、空列表、同名不同 ID 等。
- 源码 guardrail 检查设置单进程注入、原子保存、根页不搬行、无网络与执行外部命令。
- 两种最终 DEB 检查包架构、路径、资源、版本、系统上/下限，Mach-O arm64 与现代 arm64e ABI subtype、iOS 15.0 部署目标，调用 Apple `codesign --verify --strict` 验证签名。
- **上述属于编译与静态检查，尚未进行 iOS 15–17.3.1 各版本真机运行验证。** 设置使用私有 API，支持范围不是对所有越狱组合已逐一实测的声明。本版作为 test1 交付。

## 升级与冲突

包 ID 沿用 `com.jiboteng.prefsorganizer`，用于替换此前的季伯归类，不要同时启用另一套移动/隐藏设置根页行的归类插件。安装本项目不会自动安装、注入、重启或操作当前设备；Actions 只编译并产出安装包。

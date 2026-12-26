<h1 align="center">Olog</h1>

<p align="center">
  <strong>你的个人兴趣档案</strong><br>
  记下玩过的游戏、读过的书、看过的电影，也留住每一次重逢时的感受。
</p>

<p align="center">
  <a href="#三个独立应用">应用一览</a> ·
  <a href="#如何体验">如何体验</a> ·
  <a href="docs/DEVELOPMENT_STATUS.md">开发状态</a> ·
  <a href="docs/ROADMAP.md">路线图</a> ·
  <a href="docs/README.md">文档中心</a>
</p>

Olog 帮你整理收藏，记住每次停在哪里，也让你能回看自己在一部作品上度过的时间。它以本地记录为主，你可以直接开始，也可以按需连接已有的游戏账号、阅读器备份和影视服务。

比如，几年前你读完一本小说，今天换了译本想再读一遍。你可以在同一部作品下添加新版，开始新一轮阅读，保留上次的进度和摘录。游戏的多周目、电影的重看，也有各自的记录方式。

> **暂时冻结 · Frozen / Development Paused · 2026-12-26**<br>
> 当前为 iOS 0.4（Build 9）测试候选。已通过 iPhone 模拟器回归，尚未签名或正式发行。

## 三个独立应用

Olog 的首批应用分别服务于游戏、阅读与观影。安装一次，在“今天”“阅读”或“片库”点左上角的四格按钮即可切换。你可以只启用其中一个，调整顺序，或指定每次打开时进入的应用。停用会保留已有档案。

<p align="center">
  <img src="docs/images/olog/delivery-launch.png" width="31%" alt="PlayLog 今天页，显示游玩时长、周活动和记录入口">
  <img src="docs/images/olog/shell-books.png" width="31%" alt="BookLog 阅读页，显示自建书籍与版本和导入 Reeden 备份入口">
  <img src="docs/images/olog/shell-film.png" width="31%" alt="FilmLog 片库页，可按已看、在看和想看筛选影片">
</p>
<p align="center"><sub>从左至右为 PlayLog、BookLog、FilmLog。截图取自 Build 9 的 iPhone 模拟器，展示首次使用时的空档案。</sub></p>

### PlayLog · 游戏

从“今天”记录一场游玩，在游戏库里管理同一款游戏的不同平台和版本。平台累计时长与个人游玩记录分开保存，方便回看某次通关用了多久、当时写了什么。

- 管理多平台账号、游戏库、版本、收藏和待玩清单，查看成就与价格变化。
- 用足迹、游戏日记和统计回顾游玩经历。六种布局、八种配色和[声明式小程序](miniapps/README.md)让首页按个人习惯排列。
- 可通过独立的 [Windows Agent](agent/README.md) 收集电脑端游戏活动，再在手机上预览导入。

### BookLog · 阅读

按作品、版本和阅读轮次整理书架。可以自建书籍与小说，按书名或 ISBN 检索，也可以从 EPUB 提取书目信息。

- 按页码或章节记录进度，保留阅读时间、重读历史、摘录、笔记和书评。
- 用智能书架、阅读日历、月度回顾和年度海报回看阅读习惯。
- 可导入 Reeden 备份，或授权只读访问指定的 WebDAV 备份。来源汇总与手工记录分开统计。

### FilmLog · 影视

在个人片库里整理电影、电视剧与动漫。可以从搜索结果添加作品，也可以离线手动录入。追剧时跟踪季集，重看时另记一次观影。

- 用片单、智能筛选、海报墙和播出日历组织想看、在看与看过的作品。
- 留下评分、影评和观影日记，按月或按年回顾。
- 支持 TMDB 资料查询，以及 Jellyfin、Trakt、Simkl 等来源的部分授权或导入流程。各来源能力不同，详见[影视接入进度](docs/film/TASK_BOARD.md)。

## 记录由你掌管

| 你的选择 | Olog 的处理方式 |
| --- | --- |
| 只在本机使用 | 无需连接第三方平台即可手工记录。三个应用各自管理档案、账号、偏好与缓存 |
| 从外部导入 | 根据来源权限读取可用信息。缺失字段保留未知，累计时长不会自动拆成游玩或阅读场次，播放位置也不会直接算作看完 |
| 在两台设备间接续 | 可按应用配对，在专用 HTTPS WebDAV 目录交换加密增量。遇到分歧时保留需要核对的版本。后台执行时间由系统决定 |
| 保留可恢复的副本 | 可独立备份，也可在切换器中组合、加密和拆分备份。恢复按应用分别进行，换机前应保留原件并在隔离档案试恢复 |

**同步文件不能替代完整备份。** 真实第三方账号授权与续期、双机并发、锁屏后台任务、系统文件选择器和旧版真机升级仍需验证。账号密钥、备份口令和私人档案请保存在自己的设备上。

[平台能力边界](docs/architecture/PLATFORM_LIMITS.md) · [备份与恢复](docs/mobile/MOBILE_SYNC.md) · [Build 9 设备配对操作指南](https://github.com/Darkspace-As/Olog/blob/10f6d8266dc03a55c851e128ad501b310aff68b2/README.md#配对后的自动云同步)

## 如何体验

### 选择适合你的版本

| 平台 | 当前范围 | 入口 |
| --- | --- | --- |
| iOS / iPadOS 17+ | 三应用整合版。iPhone 模拟器已验证，真机与 iPad 多窗口待验 | [Build 9 未签名候选](https://github.com/Darkspace-As/Olog/actions/runs/51807586036/artifacts/17874215454) |
| Android | 现有游戏客户端，尚未包含阅读与影视应用 | [移动端指南](docs/mobile/MOBILE.md) |
| Web / PWA、桌面、自托管 | 游戏记录、浏览器访问、桌面记录器和容器部署 | [快速开始](docs/QUICK_START.md) |
| Windows Agent | 独立的游戏活动、媒体与存档采集器 | [使用说明](agent/docs/USAGE.md) |

**Build 9 的 IPA 未签名，无法直接安装。** GitHub Actions 附件有保留期限，下载可能需要登录。[历史预发行版 Build 7](https://github.com/Darkspace-As/Olog/releases/tag/v0.4.0-rc.2) 仅包含游戏应用。真机测试需要在 Mac 上用 Xcode 配置有权使用原 App ID 的开发团队、开发证书、测试设备和匹配的[描述文件](https://developer.apple.com/help/account/provisioning-profiles/create-a-development-provisioning-profile/)，并按需启用[开发者模式](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)。

### 在 iPhone 模拟器运行

准备 macOS、Xcode 26.3、XcodeGen 2.46.0 和 iOS 26 iPhone 模拟器。以下命令检出生成候选包时的源码。

~~~bash
git clone https://github.com/Darkspace-As/Olog.git
cd Olog
git switch --detach 10f6d8266dc03a55c851e128ad501b310aff68b2
(cd ios && xcodegen generate && open PlayLog.xcodeproj)
~~~

在 Xcode 中选择 `PlayLog` 方案和 iPhone 模拟器，按 ⌘R 运行。为保持旧版安装与档案兼容，Olog 沿用已有的宿主工程、`app.darkspace.playlog` 标识和存储路径。应用切换器中的 PlayLog 指游戏应用。

首次体验可以在“今天”记录一场游戏，切到 BookLog 的“书架”自建一本书，再到 FilmLog 的“片库”手动添加影片并记录观影。退出重开后，检查上次打开的应用和三条记录。

<details>
<summary>独立运行 BookLog、FilmLog 和检查原生测试结果</summary>

在仓库根目录按需运行以下命令，打开工程后选择同名方案。

~~~bash
(cd ios/Modules/BookLog/DevHost && xcodegen generate && open BookLogDev.xcodeproj)
(cd ios/Modules/FilmLog/DevHost && xcodegen generate && open FilmLogDev.xcodeproj)
~~~

[原生验证记录](https://github.com/Darkspace-As/Olog/actions/runs/51807586036) 对应提交 [`10f6d8266d`](https://github.com/Darkspace-As/Olog/commit/10f6d8266dc03a55c851e128ad501b310aff68b2)。同一提交重跑未通过的作业后，最终核对 195 个 XCTest 方法通过，包括 137 个宿主单元测试、25 个宿主 UI 测试、20 个 BookLogDev 和 13 个 FilmLogDev UI 测试。

[本地原生验证脚本](tests/integration/check_native.sh) 需要 Python 3、专用模拟器 UUID 和新结果目录。重跑历史、IPA 校验值、加密备份隔离恢复测试及未验收项见[开发状态与成果记录](docs/DEVELOPMENT_STATUS.md)。

</details>

## 工程与文档

Olog 采用轻量宿主和独立业务模块。宿主处理应用注册、切换、生命周期、后台调度与备份编排。每个应用决定自己的首页、导航和主题。界面以 SwiftUI 为主，iOS 26 优先使用系统 Liquid Glass。游戏沿用原存储格式，书籍与影视分别使用独立的 SQLite 数据库和迁移逻辑。

| 目录 | 内容 |
| --- | --- |
| [ios/App](ios/App) · [ios/AppShell](ios/AppShell) | 启动入口、应用切换器、授权协调与组合备份 |
| [ios/Library](ios/Library) · [ios/Journal](ios/Journal) · [ios/Accounts](ios/Accounts) · [ios/Sync](ios/Sync) | 游戏库、个人记录、平台账号与交换协议 |
| [BookLog](ios/Modules/BookLog) · [FilmLog](ios/Modules/FilmLog) | 两个本地 Swift 包，各自包含业务核心、界面、测试和独立开发工程 |
| [ios-tests](ios-tests) · [ios-ui-tests](ios-ui-tests) · [tests](tests) | 原生单元与交互测试、跨模块和其他客户端回归 |
| [android](android) · [web](web) · [playlog_core](playlog_core) · [agent](agent) | Android、Web、Python 共享逻辑和 Rust 采集器 |
| [docs](docs) · [构建工作流](.github/workflows) | 设计规范、模块合同、开发交接与验证配置 |

**恢复开发**　收到所有者明确指令后，先读[协作规则](AGENTS.md)、[开发状态](docs/DEVELOPMENT_STATUS.md)与[路线图](docs/ROADMAP.md)，从 R0 核对冻结基线和真机测试条件。公共工程由 `integration/multi-app` 协调，三应用分别保留 `Games`、`feat/book-prototype`、`feat/film-prototype` 分支。历史文档沿用当时的项目名称和版本。

## 许可与致谢

仓库目前未声明统一的项目许可证。复用或分发前请确认授权，并分别遵守依赖、品牌素材和数据来源的使用条款。

感谢 [SQLite](https://www.sqlite.org/copyright.html)、[zlib](https://zlib.net/zlib_license.html)、[XcodeGen](https://github.com/yonaskolb/XcodeGen/blob/master/LICENSE) 和 [psutil](https://github.com/giampaolo/psutil/blob/master/LICENSE)。相关资料见[开源项目调研](docs/research/OPEN_SOURCE_RESEARCH.md)、[参考项目与技术资料](https://github.com/Darkspace-As/Olog/blob/10f6d8266dc03a55c851e128ad501b310aff68b2/README.md#参考与致谢)、[Agent 依赖](agent/Cargo.toml)、[Open Library 接口规则](https://openlibrary.org/developers/api)与 [TMDB 使用说明](https://developer.themoviedb.org/docs/faq)。

This product uses the TMDB API but is not endorsed or certified by TMDB.

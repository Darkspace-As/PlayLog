# PlayLog 游迹

**一份由自己掌管的游戏、阅读与观影档案。**

> **暂时冻结 · Frozen / Development Paused · 2026-12-26**
> iOS **0.4（Build 9）** 已通过原生模拟器回归，并生成未签名 arm64 候选包。尚未完成签名、真机升级及发行验收。项目保留，须由所有者明确恢复开发。

仓库现址为 [Darkspace-As/Olog](https://github.com/Darkspace-As/Olog)。本文沿用项目和应用名称 PlayLog。

[开发状态与成果记录](docs/DEVELOPMENT_STATUS.md) · [未来开发路线图](docs/ROADMAP.md) · [文档中心](docs/README.md) · [原生验证记录](https://github.com/Darkspace-As/Olog/actions/runs/51807586036)

PlayLog 以本地记录为起点。用户可以手动添加真实经历，按需接入获得授权的数据源，并自行决定哪些数据可以导出、交换和恢复。长期目标是在一个安装包里提供三个能独立使用的应用，保留既有游戏档案与跨端能力。账号、进度和历史各有归属，未知数据保持未知。

## 三个应用

| 应用 | 主要入口和现有能力 | 已在整合宿主验证的流程 |
| --- | --- | --- |
| **PlayLog** | 今天、发现、游戏库、足迹、我的。多平台账号、游戏与版本、成就、价格观察、游玩记录、日记、报表和小程序 | 记录游玩，重启后找回游戏，检查多级导航、侧滑、六布局和八配色 |
| **BookLog** | 阅读、书架、档案、我的。作品与版本、小说、EPUB 书目、轮次与重读、摘录、阅读日历及回顾 | 自建书籍，切换应用及重启后找回同一条目 |
| **FilmLog** | 片库、追踪、片单、档案。电影、电视剧、动漫、季集进度、评分、影评、重看及统计 | 离线添加影片，保存观影，重启后核对片库与观影次数 |

从“今天”“阅读”“片库”或相应设置进入应用切换器，调整顺序、启停应用、选择启动入口。停用保留档案。三个应用分别维护导航、主题、业务存储和同步状态。MusicLog 仅预留标识。

## 当前可用版本

- [原生验证提交 `10f6d8266d`](https://github.com/Darkspace-As/Olog/commit/10f6d8266dc03a55c851e128ad501b310aff68b2) 的三个工程均通过 Xcode 编译。按同一提交成功的测试组统计，195 个 XCTest 方法通过。含失败后重跑，范围和限制见[验收记录](docs/DEVELOPMENT_STATUS.md)。
- [Build 9 候选附件](https://github.com/Darkspace-As/Olog/actions/runs/51807586036/artifacts/17874215454) 保留期有限，下载可能需要登录 GitHub。**未签名 IPA 无法直接安装。** 请按提交及文件哈希识别候选，不要只看版本号。
- [历史预发行版](https://github.com/Darkspace-As/Olog/releases/tag/v0.4.0-rc.2) 为游戏版 Build 7，不含三应用宿主。冻结没有创建新标签或 Release。

## 平台和工程

| 平台 | 形态与边界 | 入口 |
| --- | --- | --- |
| iOS / iPadOS 17+ | 三应用宿主，SwiftUI、UIKit 生命周期桥接、本地 Swift 包。已测 iPhone 模拟器，iPad 多窗口和真机待验 | [工程定义](ios/project.yml) |
| Android | 既有游戏客户端，Java、JavaScript 与目录交换。未接入三应用宿主 | [移动安装](docs/mobile/MOBILE.md) |
| Web / PWA、电脑与自托管 | 既有游戏应用，Python、SQLite、浏览器、桌面记录器与容器入口 | [快速开始](docs/QUICK_START.md) |
| Windows Agent | 独立 Rust 采集器，游戏进程、媒体、存档及导入包。独立构建与发行 | [项目说明](agent/README.md) · [交换合同](agent/CONTRACT.md) |

宿主仅负责注册、切换、生命周期、授权调度与备份编排。游戏沿用原有 JSON、账号账本和离线队列。BookLog、FilmLog 各有 SQLite 数据库、迁移和凭据边界。iOS 26 优先使用系统原生 Liquid Glass，低版本保留系统导航。详见[模块合同](docs/integration/MODULE_CONTRACT.md)和[设计规范](docs/architecture/UI_SPEC.md)。

## 从源码运行

### iOS 模拟器

已验证工具链为 macOS、Xcode 26.3、XcodeGen 2.46.0。请先准备 iOS 26 iPhone 模拟器，使用独立测试档案。

~~~bash
git clone https://github.com/Darkspace-As/Olog.git
cd Olog
git switch --detach 10f6d8266dc03a55c851e128ad501b310aff68b2
(cd ios && xcodegen generate && open PlayLog.xcodeproj)
~~~

选择 `PlayLog` 方案和 iPhone 模拟器，按 ⌘R 运行。若单独检查模块，在仓库根目录分别执行下列命令，在相应工程中选择同名方案。

~~~bash
(cd ios/Modules/BookLog/DevHost && xcodegen generate && open BookLogDev.xcodeproj)
(cd ios/Modules/FilmLog/DevHost && xcodegen generate && open FilmLogDev.xcodeproj)
~~~

三个工程用于不同的验证范围。完整原生回归脚本为 [check_native.sh](tests/integration/check_native.sh)，需要 Python 3、专用模拟器 UUID 和新的结果目录。仅在恢复开发并需要复测时运行。

### 真机与其他客户端

真机需要有权使用 `app.darkspace.playlog` 的开发团队、开发证书及私钥、已注册的测试设备和匹配的[描述文件](https://developer.apple.com/help/account/provisioning-profiles/create-a-development-provisioning-profile/)。在 Mac 上配置 Xcode 签名，设备按需开启[开发者模式](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)。先在隔离设备验证，避免覆盖原安装。

Android 构建见[移动端说明](docs/mobile/MOBILE.md)。旧端按[快速开始](docs/QUICK_START.md)配置独立工作目录和 `PLAYLOG_KEY` 后运行 `python server.py`，访问 `http://127.0.0.1:8787`。桌面记录器使用 [requirements.txt](requirements.txt) 和 `desktop.pyw`。Windows Agent 另见[源码使用指南](agent/docs/USAGE.md)。

## 数据、隐私和限制

- 同步、公开资料刷新和第三方连接按应用授权。真实账号权限、OAuth 续期、双机 WebDAV 并发和系统后台机会尚未完整验收。服务端不可见的经历不会自动补造。
- 加密交换文件无法替代整库备份。组合备份按模块预检、拆分和恢复，没有跨库原子覆盖。保留原件和密码，先在隔离档案演练。[同步与恢复](docs/mobile/MOBILE_SYNC.md) · [候选版本的分步操作说明](https://github.com/Darkspace-As/Olog/blob/10f6d8266dc03a55c851e128ad501b310aff68b2/README.md#数据与隐私)
- 禁止提交密钥、Cookie、真实账号、私人截图、数据库和存档。请只使用合成或脱敏数据。真实设备、系统文件选择器、历史签名升级和开放问题仍需验收。

## 仓库导航

| 位置 | 职责 |
| --- | --- |
| [ios/App](ios/App) · [ios/AppShell](ios/AppShell) | 唯一正式入口、宿主、备份、后台调度与切换 |
| [ios](ios) · [ios/Modules](ios/Modules) | 原有游戏业务、设计资源、BookLog 和 FilmLog 包及独立 DevHost |
| [ios-tests](ios-tests) · [ios-ui-tests](ios-ui-tests) · [tests](tests) | 原生单元、UI、跨模块、Web 和桌面验证 |
| [android](android) · [web](web) · [miniapps](miniapps) · [playlog_core](playlog_core) | 其他客户端、扩展及共享逻辑，旧版 Python 启动和构建脚本保留在根目录 |
| [agent](agent) · [.github/workflows](.github/workflows) · [docs](docs) | 独立采集器、构建配置、规划与历史交接 |

## 恢复开发

收到明确恢复指令后，先读 [AGENTS.md](AGENTS.md)、[冻结状态](docs/DEVELOPMENT_STATUS.md) 和[路线图](docs/ROADMAP.md)。从 `main` 核对冻结点与远端变化，在 `integration/multi-app` 协调公共工作。游戏业务分支名为 `Games`，书籍与影视分别使用 `feat/book-prototype`、`feat/film-prototype`。首项工作是固定候选基线并准备隔离真机验收。历史计划不自动授权继续开发、远端 CI、签名或发行。

## 许可证、参考与致谢

仓库尚未声明统一的项目许可证。公开可见不代表已授予任意复制、修改或分发许可。对外分发前需明确项目许可，逐项核对依赖、品牌图标、媒体和数据服务条款。

感谢 [SQLite](https://www.sqlite.org/copyright.html)、[zlib](https://zlib.net/zlib_license.html)、[XcodeGen](https://github.com/yonaskolb/XcodeGen/blob/master/LICENSE) 与 [psutil](https://github.com/giampaolo/psutil/blob/master/LICENSE)。另见 [Agent 依赖](agent/Cargo.toml)、[开源调研](docs/research/OPEN_SOURCE_RESEARCH.md) 和[技术选型与项目致谢](https://github.com/Darkspace-As/Olog/blob/10f6d8266dc03a55c851e128ad501b310aff68b2/README.md#参考与致谢)。

This product uses the TMDB API but is not endorsed or certified by TMDB. 分发前需核对 [TMDB 署名要求](https://developer.themoviedb.org/docs/faq) 和 [Open Library 接口规则](https://openlibrary.org/developers/api)。

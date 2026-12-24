<h1 align="center">PlayLog</h1>

<p align="center"><strong>属于自己的数字生活档案</strong></p>

<p align="center">
  游戏 · 阅读 · 影视
  <br>
  独立的应用体验，完整的个人记录。
</p>

<p align="center">
  <a href="#应用矩阵">应用矩阵</a> ·
  <a href="#设计与架构">设计与架构</a> ·
  <a href="#下载与使用">下载与使用</a> ·
  <a href="#开发与文档">开发与文档</a> ·
  <a href="#参考与致谢">参考与致谢</a>
</p>

---

PlayLog 是一个以个人数据为中心的多应用项目，致力于整理游戏、阅读和观影过程中的收藏、进度、活动历史与回忆。不同领域拥有各自完整的应用体验，而不是同一个记录工具中的内容分类。

项目以 **iOS 原生体验、本地优先、授权自动记录、数据自主可控** 为设计方向。目标是在同一个安装包中自由切换多个独立应用，同时保留现有 PlayLog 的跨平台能力和独立 Windows Agent。

> **开发状态：多应用并行开发中。** 游戏应用已有历史预发行版本，书籍与影视正在独立开发，音乐暂为预留方向。统一安装包与应用切换器尚未完成；本分支描述产品方向，不代表所有功能已经实现或通过发行验收。

## 应用矩阵

| 应用 | 产品定位 | 开发状态 |
| --- | --- | --- |
| **PlayLog · 游迹** | 游戏库、游玩记录、账号、成就、收藏、游戏日记与统计 | 持续开发 |
| **BookLog** | 书籍与小说管理、阅读进度、阅读历史、笔记与阅读统计 | 独立开发中 |
| **FilmLog** | 电影、电视剧、动漫片库、观看进度、追剧与个人观影档案 | 独立原型与开发中 |
| **MusicLog** | 音乐记录与个人音乐档案 | 预留，需求待定 |

PlayLog 为当前仓库名称及游戏应用名称。其他模块名称暂定，最终产品品牌、图标和命名将在整合阶段确定。

### PlayLog · 游戏

<p align="center">
  <img src="docs/images/ios-preview.jpg" width="700" alt="PlayLog 历史 iOS 游戏应用预览">
</p>
<p align="center"><sub>既有游戏应用预览，仅代表历史游戏界面，不是多应用整合后的效果。</sub></p>

围绕完整的个人游戏旅程，持续建设游戏库、多平台账号与资料、游玩场次、成就、个人进度、游戏日记、收藏、回顾及统计。支持已有的文件互传、备份和同步机制，并通过独立 Agent 扩展电脑游戏活动记录。

[游戏开发分支](https://github.com/Darkspace-As/PlayLog/tree/Games) · [既有游戏文档](docs/README.md) · [平台能力边界](docs/architecture/PLATFORM_LIMITS.md)

### BookLog · 阅读

面向书籍、小说与电子书，独立设计书架、作品与版本管理、章节或页码进度、多次阅读记录、笔记、摘录及阅读统计。

优先研究阅读器的授权接口、同步与导出途径，在来源允许时减少手动记录。第三方阅读器身份、历史数据覆盖及自动化能力需要实际验证，不承诺读取其他 App 的私有数据。

### FilmLog · 影视

面向电影、电视剧和动漫，独立设计个人片库、搜索与资料、季集进度、观看历史、重看、片单、追剧日历及回顾统计。计划评估媒体服务器、观看记录平台和公开元数据服务的授权接入。

目前独立原型已包含基础数据模型、SQLite 存储验证和 SwiftUI 界面探索；网络接入、完整持久化、原生宿主与最终整合仍在开发范围内。

[影视原型分支](https://github.com/Darkspace-As/PlayLog/tree/feat/film-prototype) · [影视开发规划](https://github.com/Darkspace-As/PlayLog/blob/feat/film-prototype/docs/film/PLAN.md)

### PlayLog Agent · Windows

[PlayLog Agent](agent/README.md) 是独立的 Windows 游戏活动采集器，不要求作为游戏启动器使用。项目包含游戏进程观察、时长记录、本地档案发现、截图与录像归类、版本化存档和可验证的 ZIP / JSON 数据交换等源码能力。

Agent 与手机应用独立运行、构建和发行。既有交换协议继续兼容，Windows 原生与手机真实交换仍需按对应阶段验收。

[Agent 项目](agent/README.md) · [使用文档](agent/docs/USAGE.md) · [数据交换合同](agent/CONTRACT.md)

## 设计与架构

### 一体安装，独立体验

目标架构采用最小化 Multi-App Shell。容器仅负责应用注册、启用、顺序、切换、生命周期与必要的全局偏好。各应用独立拥有首页、导航、主题、设置、业务逻辑、数据库、账号、缓存、同步和备份。

```text
iOS Host / Multi-App Shell                 规划中
    ├── PlayLog                            游戏
    ├── BookLog                            阅读
    ├── FilmLog                            影视
    └── MusicLog                           预留

PlayLog Agent                              独立 Windows 项目
```

不强制共享业务模型、底部导航栏或页面模板。网络、日志和文件等公共工具仅按需采用。新架构不要求迁移现有 PlayLog 数据格式，也不改变 Agent 的既有数据交换合同。

### 产品设计原则

- **原生体验**：iOS 优先，利用 SwiftUI 与系统 Liquid Glass（iOS 26+），在旧系统上按能力降级。
- **清晰层级**：通过独立导航和多级页面组织复杂功能；界面内部保持一致，各应用不必采用同一视觉主题。
- **记录可信**：区分真实事件、来源快照、累计统计、估算与手动输入；缺失信息保留未知。
- **本地优先**：外部服务按用户授权接入；同步失败、数据冲突和导入恢复均应可见、可控。
- **兼容与可持续**：保护既有档案、备份和历史发行；独立开发、小步审查、分阶段验证。

详见 [多应用总规划](docs/integration/MASTER_PLAN.md) · [现有系统架构](docs/architecture/ARCHITECTURE.md) · [游戏 UI 规范](docs/architecture/UI_SPEC.md)。

## 下载与使用

目前可下载的是既有 PlayLog 游戏项目的历史预发行版本，不包含完整 BookLog、FilmLog 或统一应用切换器。未签名 iOS IPA 需自行完成适用的签名；源码检查点不等于正式发行。

| 平台或组件 | 当前入口 |
| --- | --- |
| iOS / Android | [历史版本下载](https://github.com/Darkspace-As/PlayLog/releases) · [移动端安装指南](docs/mobile/MOBILE.md) |
| Web / 自托管 / 旧桌面端 | [快速开始](docs/QUICK_START.md) |
| Windows Agent | [源码使用指南](agent/docs/USAGE.md) |
| 数据互传、同步与恢复 | [移动端同步文档](docs/mobile/MOBILE_SYNC.md) |

## 数据与隐私

用户决定记录哪些活动、连接哪些账号，以及何时导出和同步。各应用独立维护数据与凭据，不因切换应用而改变记录归属；关闭应用模块不等同于删除其数据。第三方服务遵守实际权限、授权范围与使用条款。

禁止将私人档案、账号凭据、Cookie、真实媒体、存档及私人记录提交到仓库。不同应用在同一安装包内采用逻辑数据隔离，不宣称具有独立系统沙盒级的安全边界。

## 开发与文档

### 仓库结构

以下为当前主线保留的目录；新模块目录与宿主接入以独立开发分支及最终合同为准。

```text
PlayLog/
├── ios/              SwiftUI 原生游戏应用
├── ios-tests/        iOS 单元测试
├── ios-ui-tests/     iOS 界面测试
├── android/          既有 Android 应用
├── web/              Web / PWA
├── playlog_core/     Python 服务内部模块
├── agent/            独立 Rust / SQLite Windows Agent
├── miniapps/         游戏声明式扩展与示例
├── tests/            共享回归、基准与集成测试
└── docs/             用户指南、架构与开发档案
```

### 开发路线

| 阶段 | 工作内容 |
| --- | --- |
| 独立开发 | 游戏、书籍、影视分别建设与测试；音乐暂缓 |
| 接入与整合 | 审查独立成果，确定最小接入协议、应用切换和数据隔离 |
| 全量验收 | 原生编译、跨模块回归、旧数据升级、真实设备与账号验证 |
| 候选与发行 | 经明确授权后再进行候选构建、签名与发布 |

稳定主线 `main` 保留既有成果；`Games` 为游戏开发分支；书籍、影视独立开发；`integration/multi-app` 管理总体架构及后续整合。并行开发期间不覆盖其他分支，不未经授权将其合并至主线。

### 文档索引

| 分类 | 入口 |
| --- | --- |
| 多应用规划 | [总体规划](docs/integration/MASTER_PLAN.md) · [并行开发规范](docs/integration/AI_PROMPTS.md) |
| 用户指南 | [快速开始](docs/QUICK_START.md) · [文档中心](docs/README.md) |
| 技术架构 | [架构文档](docs/architecture/ARCHITECTURE.md) · [目录指南](docs/development/REPOSITORY_LAYOUT.md) |
| 开发协作 | [AGENTS.md](AGENTS.md) · [历史封存与交接](docs/development/FROZEN_STATUS.md) |
| 游戏与 Agent | [游戏路线图](docs/development/ROADMAP.md) · [Agent 路线图](agent/PLAN.md) · [交换协议](agent/CONTRACT.md) |
| 问题与建议 | [GitHub Issues](https://github.com/Darkspace-As/PlayLog/issues) |

## 参考与致谢

感谢以下项目、技术文档及开源社区。参考来源分为已有研究依据与后续候选方向，不代表全部已被集成。

### 游戏与活动记录

| 项目或资料 | 参考方向 |
| --- | --- |
| [Playnite](https://github.com/JosefNemec/Playnite) · [Heroic Games Launcher](https://github.com/Heroic-Games-Launcher/HeroicGamesLauncher) | 多平台游戏库、来源适配与元数据管理 |
| [Steamworks Web API](https://partner.steamgames.com/doc/webapi_overview) | Steam 数据接口与权限边界 |
| [Ludusavi](https://github.com/mtkennerly/ludusavi) | 游戏存档发现与备份 |
| [ActivityWatch](https://github.com/ActivityWatch/activitywatch) | 本地活动观测与事件建模 |
| [RomM](https://github.com/rommapp/romm) | 游戏档案与元数据组织 |

### 阅读与影视

| 项目或资料 | 参考方向 |
| --- | --- |
| Open Library、Google Books、Openreads、BookWyrm | 书籍资料、书架与阅读记录的调研候选 |
| [Yamtrack](https://github.com/FuzzyGrim/Yamtrack) · [Ryot](https://github.com/ignisda/ryot) | 媒体进度、重复体验与个人记录 |
| [Jellyfin SDK](https://typescript-sdk.jellyfin.org/interfaces/generated-client.UserItemDataDto.html) · [Trakt API](https://trakt.docs.apiary.io/reference/sync) | 观看状态、历史事件与授权同步研究 |
| Plex、Emby、Simkl、TMDB、Bangumi | 媒体资料与观看记录的候选来源，接入待验证 |

### 原生设计与技术

- [Apple Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/) — 原生界面、导航与可访问性设计参考。
- [SwiftUI](https://developer.apple.com/documentation/swiftui) — iOS 原生界面及交互实现。

详细研究与许可边界见 [开源研究](docs/research/OPEN_SOURCE_RESEARCH.md)、[开源审阅](docs/research/OPEN_SOURCE_REVIEW.md)、[Agent 数据来源](agent/ARCHIVE_SOURCES.md) 及 [多应用规划](docs/integration/MASTER_PLAN.md)。

参考不等于复用上游源码、专有界面、图片素材或凭据。任何第三方代码、资源、数据与服务的实际使用，均须单独核查其许可证、署名义务、授权范围和分发条件。

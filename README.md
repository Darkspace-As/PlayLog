<p align="center">
  <img src="web/app-icon.svg" width="88" alt="PlayLog">
</p>

<h1 align="center">PlayLog · 游迹</h1>

<p align="center">记录每一段游戏旅程，掌握自己的游戏档案。</p>

<p align="center">
  <a href="https://github.com/Darkspace-As/PlayLog/releases">版本下载</a> ·
  <a href="docs/QUICK_START.md">快速开始</a> ·
  <a href="docs/README.md">文档中心</a> ·
  <a href="agent/README.md">PlayLog Agent</a>
</p>

PlayLog 是一个以个人数据为中心的跨平台游戏档案项目。它将游戏库、游玩历史、个人进度、游戏日记与回顾整理到统一的私人档案中，并通过独立的 Windows 采集器记录电脑游戏活动。

> **项目状态：暂停开发。** 当前主线为开发预览源码，尚未完成原生设备及正式发行验收。恢复开发请从 [封存与交接](docs/development/FROZEN_STATUS.md) 开始。

## 项目组成

| 项目 | 定位 | 主要功能 |
| --- | --- | --- |
| [PlayLog](docs/README.md) | 个人游戏档案 | 游戏库、账号资料、场次、成就、收藏、进度、日记与统计；文件导入、备份及同步 |
| [PlayLog Agent](agent/README.md) | Windows 后台采集器 | 观察已确认的游戏进程、记录时长、发现本地档案、归类截图与录像、版本化存档、交换包与可选同步 |

Agent 无需作为游戏启动器。电脑采集与手机展示相互独立；数据通过可验证的 ZIP / JSON 交换包传递，不要求常在线服务器。

## 使用与下载

- [历史预发行版本](https://github.com/Darkspace-As/PlayLog/releases)：下载已有产物并查看对应的发行说明。未签名 iOS IPA 需自行完成适用签名；源码状态不等于已发行的安装包。
- [iOS / Android 安装与使用](docs/mobile/MOBILE.md)
- [Web、自托管及旧桌面入口](docs/QUICK_START.md)
- [Windows Agent 源码使用说明](agent/docs/USAGE.md)
- [文件互传、同步与恢复](docs/mobile/MOBILE_SYNC.md)

平台资料依赖实际授权与来源覆盖；未知数据不会当作零或伪造历史。详见 [数据来源与边界](docs/architecture/PLATFORM_LIMITS.md)。

## 仓库结构

```text
PlayLog/
├── ios/              iOS 原生应用（按功能分组）
├── android/          Android 应用
├── web/              Web / PWA
├── playlog_core/     Python 服务内部业务模块
├── agent/            独立 Rust Windows 采集器
├── miniapps/         声明式小程序规范与示例
├── tests/            共享回归、基准与集成测试
├── ios-tests/        iOS 单元测试
├── ios-ui-tests/     iOS 界面测试
└── docs/             用户文档、架构与开发档案
```

根目录保留已有运行入口、共享协议、构建配置与验收工具，以维持既有使用方式。详见 [源码目录指南](docs/development/REPOSITORY_LAYOUT.md)。

## 文档

| 分类 | 入口 |
| --- | --- |
| 使用 | [快速开始](docs/QUICK_START.md) · [平台账号](docs/mobile/IOS_ACCOUNTS.md) · [小程序作者手册](miniapps/README.md) |
| 架构 | [系统架构](docs/architecture/ARCHITECTURE.md) · [设计规范](docs/architecture/UI_SPEC.md) · [交换协议](agent/CONTRACT.md) |
| 开发 | [封存与交接](docs/development/FROZEN_STATUS.md) · [PlayLog 路线图](docs/development/ROADMAP.md) · [Agent 路线图](agent/PLAN.md) |
| 历史 | [PlayLog 开发日志](docs/development/DEVELOPMENT_LOG.md) · [Agent 开发日志](agent/DEVELOPMENT_LOG.md) · [文档索引](docs/README.md) |

## 数据与隐私

本地优先；用户决定哪些游戏、媒体、存档和记录被采集、导出或同步。平台累计时间与本机观测场次分别保存；导入、恢复与冲突处理须尊重原始来源及备份。不提交私人档案、存档、凭据或真实账号数据。

## 参考与致谢

PlayLog 的资料来源、技术选型与独立设计参考包括：

- [Steamworks Web API](https://partner.steamgames.com/doc/webapi_overview) — Steam 公开接口与数据边界。
- [Playnite](https://github.com/JosefNemec/Playnite) — 多平台游戏库与活动管理。
- [Ludusavi](https://github.com/mtkennerly/ludusavi) — 游戏存档发现与备份。
- [ActivityWatch](https://github.com/ActivityWatch/activitywatch) — 本地活动观测与数据模型。
- [RomM](https://github.com/rommapp/romm) — 游戏档案与元数据组织。

详细依据与许可边界见 [开源研究](docs/research/OPEN_SOURCE_RESEARCH.md) 和 [Agent 数据来源](agent/ARCHIVE_SOURCES.md)。感谢相关开源项目和社区；参考不代表复用其所有代码、素材或服务。

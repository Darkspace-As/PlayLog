# PlayLog Agent

PlayLog 的独立 Windows 本地游戏采集器。无需从指定启动器启动游戏：对已登记的游戏进程进行观察，将游玩场次、媒体及存档整理成可供 PlayLog 导入的私人档案。

> 当前为开发预览，项目暂停开发。A1–A7 核心源码与 A8 iOS 导入源码已实现；Windows 原生安装包、真实双端导入及 Android 接收尚未完成验收。

## 功能

- **采集**：自动观察已确认的进程，避免重复计时，并记录可确认的启动、退出和来源证据。
- **档案**：识别 Steam 等本地安装、非 Steam 快捷方式、公开元数据与可读取的历史。
- **媒体与备份**：归类授权目录中的图片、录像，生成可校验的存档版本；可结合用户自备的 Ludusavi。
- **交换与同步**：ZIP / JSON 全量或增量交换包、文件夹 ready 标记，可选 WebDAV、原生托盘及自启动控制。

Agent 使用本地 SQLite；默认不联网、不启用自启动，不监测未确认的普通程序。手机端负责展示、管理、日记和统计。

## 开发预览

安装适用的 Rust / Cargo 及 Windows 本地编译依赖，在仓库根目录执行：

```powershell
cd agent
cargo test --locked --all-targets
cargo run --locked -- --help
```

完整的登记、运行、导入、导出及同步命令见 [使用指南](docs/USAGE.md)。正式用户版尚未发行。

## 工程结构

| 路径 | 说明 |
| --- | --- |
| `src/` | 记录、身份、存储、发现、归档、交换与桌面适配 |
| `schemas/` | 交换包格式 |
| `tests/` | 合成夹具与集成测试 |
| `examples/` | 导出和互操作辅助工具 |
| `docs/` | 使用指南 |

## 文档

- [开发计划与验收](PLAN.md) · [开发日志](DEVELOPMENT_LOG.md)
- [跨端交换协议](CONTRACT.md) · [游戏档案数据来源](ARCHIVE_SOURCES.md)
- [项目封存与交接](../docs/development/FROZEN_STATUS.md) · [协作约定](AGENTS.md)

## 参考与致谢

[Steamworks](https://partner.steamgames.com/doc/webapi_overview) · [Ludusavi](https://github.com/mtkennerly/ludusavi) · [ActivityWatch](https://github.com/ActivityWatch/activitywatch) · [Playnite](https://github.com/JosefNemec/Playnite)。具体来源及许可边界见 [数据来源](ARCHIVE_SOURCES.md)。

[返回 PlayLog 项目首页](../README.md)

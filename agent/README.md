# PlayLog Agent

PlayLog 的独立 Windows 本地游戏采集器。无需从指定启动器启动游戏：对已登记的游戏进程进行观察，将游玩场次、媒体及存档整理成可供 PlayLog 导入的私人档案。

> **0.1.0-rc.1 · Windows x64 便携测试候选**。未签名，须使用含 PC 游戏档案的 iPhone 版本。真实平台游戏与 iPhone 仍待验收。

## 下载和使用

1. 登录 GitHub，打开 [Agent Windows 构建](https://github.com/Darkspace-As/PlayLog/actions/workflows/agent-windows.yml?query=branch%3Afeat%2Fagent-windows-ready)，选中与 [PR #17](https://github.com/Darkspace-As/PlayLog/pull/17) 最新提交一致且成功的运行。在 Artifacts 下载 PlayLog-Agent-0.1.0-rc.1-windows-x64（保留 30 天）。核对来源与包内 BUILD.txt。
2. 全部解压，双击 `playlog-agent.exe`。按提示选实际游戏 EXE，或右键托盘扫描平台并逐个确认。运行不需要 Rust、Cargo、Python 或独立 SQLite。
3. 按平常方式打开游戏。左键看状态，退出游戏并等一至两次采样后右键导出 iPhone 档案 ZIP。普通软件保持未登记。
4. 将 ZIP 保存到 iPhone「文件」。在 PlayLog 的「我的 → 同步与备份 → PC 游戏档案 → 导入电脑 ZIP 或 JSON」核对预览、确认导入。保留原包和独立备份。

[随包须知](docs/START.txt) · [使用与恢复](docs/USAGE.md) · [验证范围和交接](docs/WINDOWS_RC.md)

## 功能

- **采集**：自动观察已确认的进程，避免重复计时，并记录可确认的启动、退出和来源证据。
- **档案**：识别 Steam 等本地安装、非 Steam 快捷方式、公开元数据与可读取的历史。
- **媒体与备份**：归类授权目录中的图片、录像，生成可校验的存档版本；可结合用户自备的 Ludusavi。
- **交换与同步**：ZIP / JSON 全量或增量交换包、文件夹 ready 标记，可选 WebDAV、原生托盘及自启动控制。

Agent 使用本地 SQLite；默认不联网、不启用自启动，不监测未确认的普通程序。手机端负责展示、管理、日记和统计。

## 从源码构建（仅开发者）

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
- [历史封存记录](../docs/development/FROZEN_STATUS.md) · [协作约定](AGENTS.md)

## 参考与致谢

[Steamworks](https://partner.steamgames.com/doc/webapi_overview) · [Ludusavi](https://github.com/mtkennerly/ludusavi) · [ActivityWatch](https://github.com/ActivityWatch/activitywatch) · [Playnite](https://github.com/JosefNemec/Playnite)。具体来源及许可边界见 [数据来源](ARCHIVE_SOURCES.md)。

[返回 PlayLog 项目首页](../README.md)

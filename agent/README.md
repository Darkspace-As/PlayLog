# PlayLog Agent

**0.7.1 稳定候选**　升级和回退见[使用说明](docs/USAGE.md)。本次修复自动备份收尾、离线历史保护和相册预览，保留可选助手、原有设置与交换默认值。[手机联调样本](docs/PHONE_FIXTURES.md)可独立复验。构建和待验项见[交接](docs/WINDOWS_RC.md)。

新增的[快捷设置](docs/USAGE.md)位于帮助与关于顶部。只有预览后点应用才改变偏好。截图可按应用分类，存档可一键整理，成就分账号离线查看。[v2](CONTRACT.md) 手动导出成就，原有 v1 和自动同步继续可用。构建证据见[草稿 #17](https://github.com/Darkspace-As/PlayLog/pull/17)。

PlayLog 的独立 Windows 本地游戏采集器。无需从指定启动器启动游戏：对已登记的游戏进程进行观察，将游玩场次、媒体及存档整理成可供 PlayLog 导入的私人档案。

> **单文件档案中心候选版 0.7.1 · Windows x64**。未签名。已验证 Windows 11 x64 26100 合成环境，真实平台游戏和 iPhone 尚待验收。

从旧版升级时先在托盘完全退出旧版并复制整个本机档案。到「游戏库 → 整库存档检查」可先只读预览或选择「启用整库保护」。在「设置 → 扫描与存档 → 设置读取范围」检查历史、归档、残留存档、素材收件箱、Microsoft Store、本机成就和联网选项。已有授权保留。已授权 Steam 历史和媒体的用户首次升级可能归档大量旧截图，请预留空间。

- 游戏库「全部作品」弹出分类菜单，与收藏、平台、排序组合使用。Steam 累计与 Windows 本机记录分开。无充分证据的时长保留未知。
- 「截图 → 素材收件箱」先浏览再确认作品。普通游戏平台用「发现游戏」，商店包用「平台」。包入口只能确认身份，计时仍需绑定可访问的本体。
- 内置规则 2026.12-r2 与 Ludusavi Manifest 固定版 ed36f195 的 Windows 路径索引 及各项限制见[用户指南](docs/USAGE.md)和[验收记录](docs/WINDOWS_RC.md)。

- 右侧「采集」显示任务与排查入口。「存档 → 扫描存档」使用随包的 Windows x64 Ludusavi 0.31.0。文件、注册表和历史版本分开。多选前请核对重叠与归属。独立原生历史不写入手机协议。详见[能力与验证](docs/LUDUSAVI.md)。

## 下载和使用

1. 直接取得 PlayLog.exe 时，放在固定的本地目录，双击即可。也可登录 GitHub，在 [Agent 专用构建](https://github.com/Darkspace-As/PlayLog/actions/workflows/agent-windows.yml?query=branch%3Afeat%2Fagent-windows-ready) 选择与 [草稿 #17](https://github.com/Darkspace-As/PlayLog/pull/17) 当前 SHA 对应的成功运行。下载 PlayLog-Windows-x64（保留 30 天）。GitHub 自动压缩附件，取出其中唯一的 PlayLog.exe 即可。用 Get-FileHash 与该运行的构建日志核对。
2. 「发现游戏」会自动找 Steam、Epic、Xbox、Amazon Games 和 GOG。点「启用自动记录」确认范围，按需勾选 Steam 本地历史、自动归档及 Alt + F10 截图，再点「应用并扫描」。平台没找到时粘贴或选择整个游戏目录。有歧义的程序留在「待确认」。独立程序可直接选 EXE。
3. 「资料与进度 → 资料设置 → 全部开启并更新」会启用商店补全、名称搜索及本机成就与进度读取。可以单独开启。Steam 按商品编号查询，其他平台及本地游戏按授权名称匹配。点封面查看详情，有误可重新匹配。无需 Steam 登录或 Web API 密钥。
4. 照常打开游戏，结束后在「游玩记录」查看。「游戏库 → 查看档案」可以搜索、收藏、改名、选封面或重新定位本体。「本次回顾」显示观察证据与关联素材。「截图与存档」支持看大图、打开录像、对比存档版本并恢复到新目录。左侧有内置使用说明。
5. 在「导出到手机」配置私人交换目录并选择范围，或手动把 ZIP 放到 iPhone「文件」。电脑发布后需在手机确认。用含 PC 档案入口的 PlayLog 在「我的 → 同步与备份 → PC 游戏档案」预览并导入。保留原包，另备份手机 PC 档案和兼容场次回执。

升级前完全退出并备份 %LOCALAPPDATA%\PlayLogAgent。新版可在暂停后用「设置 → 数据与备份 → 备份与迁移」。个人备注、封面与收藏仅随电脑档案备份。本机横幅、商店资料、素材收件箱及个人进度在本机显示，成就和进度按本机来源重新读取。手机交换格式保持兼容。手机游戏库的新增入口需要相应 iOS 代码构建，仍待 Apple 环境验证。

[使用、备份、恢复和卸载](docs/USAGE.md) · [验证范围和交接](docs/WINDOWS_RC.md) · [旧版命令行托盘说明](docs/START.txt)

## 功能

- **采集**：自动观察已确认的进程，避免重复计时，并记录可确认的启动、退出和来源证据。
- **档案**：识别 Steam 等本地安装、非 Steam 快捷方式、公开元数据与可读取的历史。
- **媒体与备份**：归类授权目录中的图片、录像，生成可校验的存档版本；含受管 Ludusavi 0.31.0，旧版命令行仍可指定外部工具。
- **交换与同步**：ZIP / JSON 全量或增量交换包、文件夹 ready 标记，可选 WebDAV、原生托盘及自启动控制。

Agent 使用本地 SQLite；默认不联网、不启用自启动，不监测未确认的普通程序。手机端负责展示、管理、日记和统计。

## 从源码构建（仅开发者）

安装适用的 Rust / Cargo 及 Windows 本地编译依赖，在仓库根目录执行：

```powershell
cd agent
cargo test --locked --all-targets
cargo run --locked -- --help
# Windows MSVC 及 .NET Framework
./scripts/package.ps1
./windows/build.ps1
python -X utf8 windows/tests/verify.py target/single/PlayLog.exe
```

完整的登记、运行、导入、导出及同步命令见 [使用指南](docs/USAGE.md)。正式用户版尚未发行。

## 工程结构

| 路径 | 说明 |
| --- | --- |
| `windows/` | WPF 桌面、平台发现、单文件打包与隔离验收 |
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

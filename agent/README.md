# PlayLog Agent · Windows 采集器

独立于手机界面的轻量 Windows 游戏活动采集工程，和 PlayLog 手机端共享同一 Git 仓库，但独立开发、测试、构建及发布。当前状态：**A1 源码原型及 A2-01 Steam 本地档案/历史导入原型已实现（0.1.0-alpha.1 开发分支），Linux 回归与 Windows x64 类型交叉检查通过；仍待 Windows 实机与原生构建验收**。

## 产品边界

- Windows：开机自启动（用户可关闭）、系统托盘、游戏识别、会话记录、截图/录像归档、存档与配置备份、数据导出及可选文件同步。无需通过指定启动器启动游戏；不做游戏封面墙、商城或完整统计界面。
- 手机：iOS/Android 继续在现有工程内开发，负责游戏库、成就、相册、记录、统计、日记、通关管理与导入预览。采集器不负责手机 UI。
- 不论从 Steam、Epic、GOG、桌面快捷方式、模拟器或本地程序启动，只监测用户实际运行的游戏；不修改平台拥有状态、成就、DRM 或游戏程序。
- 本地优先，默认断网可用。用户选定目录和保留范围；不同游戏和设备的数据独立归档，可选全量/增量 ZIP 或 JSON 导出，后续支持坚果云/WebDAV、iCloud Drive 等同步文件夹。

## 工程入口

- [协作规则](AGENTS.md)
- [独立路线及验收](PLAN.md)
- [数据交换合同提案](CONTRACT.md)
- [开发日志与接手](DEVELOPMENT_LOG.md)
- [游戏档案数据来源与进度/日记雏形](ARCHIVE_SOURCES.md)

## A1 · 现有源码的使用方法（开发预览）

目前为命令行原型，不是正式发布的 Windows 安装包；用户使用正式版时不需要安装 Rust。开发者可以在 Windows PowerShell 中执行（已验证工具链为 Rust/Cargo 1.100.1，尚未承诺最低版本；默认内置 SQLite，Windows 原生构建需可用 C/C++ 构建工具）：

```powershell
cd agent
cargo test --locked --all-targets
cargo run --locked -- register --title "我的游戏" --exe "D:\Games\MyGame\Game.exe"
cargo run --locked -- list
cargo run --locked -- run
```

保持 run 运行，从 Steam、桌面或其他地方直接启动登记过的 EXE。在另一终端：

```powershell
cargo run --locked -- status
cargo run --locked -- scan
cargo run --locked -- stop
cargo run --locked -- export-preview
```

- A1 默认每 2.5 秒观察一次；可用 `run --poll-ms 500` 至 `10000` 调整。登记精确绝对路径，不监测未知程序；同一游戏可用 `register --game-id UUID --exe PATH` 添加另一个有效的可执行文件。用 `disable UUID` / `enable UUID` 禁用或启用该游戏。
- 游戏的多个已登记进程重叠时只计一次。PID 与创建时间共同识别进程，时钟跳变、采样中断、不可访问与异常退出以最后确认点收尾。采样得到的是**观察到的运行时长**，前台窗口证据另记，不等于玩家活跃时长。短于轮询周期的运行可能被漏掉。未运行 Agent 的历史时长不可凭空复原。
- 同一数据目录仅允许一个记录器运行；默认本地目录为 `%LOCALAPPDATA%\PlayLogAgent`。可在命令前加 `--data-dir PATH` 隔离测试数据。SQLite 是本地权威索引，文件锁与 WAL 不要共享到同步盘。
- `export-preview` 将已完成会话输出到 stdout，排除 EXE 路径、PID、账号凭据；它是 A1 调试预览，**不是手机导入格式**。用户填写的名称/来源仍应自行审阅。
- A2-01 已增加 Steam 本地多库、账号历史、非 Steam 快捷方式、构建版本和截图目录分组预览。仍需 A2-02/03 候选 EXE 绑定/其他平台发现及身份整合，A4 原图归档，A5 存档备份，A6 ZIP，A7 托盘、自启动和网盘，A8 手机导入。CLI 不要求网络，也未设置自启动。

### A2 · Steam 本地档案预览和导入

```powershell
# 仅发现本机安装清单，默认不读取任何账号目录
cargo run --locked -- steam-scan --root "D:\Steam"
# 用户明确选择读取全部本地 Steam 账号 + 截图目录（不打开图片，不复制）
cargo run --locked -- steam-scan --root "D:\Steam" --account all --media yes
# 确认预览后导入安装、历史、快捷方式到 Agent DB
cargo run --locked -- steam-import --root "D:\Steam" --account all
cargo run --locked -- steam-catalog
```

标准 Windows 安装路径唯一时可以省略 `--root`；自定义路径应明确指定。可用 `--account 数字目录ID` 只读选定本地账号；缺省不读取账号历史。输出不会显示完整路径、真实账号目录标识和快捷方式启动参数；持久化使用本地随机档案 UUID，对账号目录 ID 的映射只留 SQLite。首次打开已识别 A1 数据库自动事务升级到 schema v2，保留原设备、映射及会话。非 Steam 的 64 位 GameID 按字符串输出，未知值仍是 null。安装清单的 Build ID 不是公开营销版本号或所有权证明。截图分组只数已有图片和字节，未备份原图；没有可靠匹配的组标 unresolved。Steam 历史累计分钟不与 Agent 实测时长相加。目录或文件格式变化时会提示警告；曾导入的数据不会因本轮缺失而删除。当前这些数据单独在 `steam-catalog`，正式导出与手机协议以后协调。

### 测试状态

| 检查 | 结果 |
|---|---|
| Linux x64 `cargo test --locked --all-targets` | 20 通过，0 失败，1 个仅供子进程调用的夹具默认忽略（含新增 8 个 VDF、Steam、迁移、隐私及 CLI 测试） |
| Linux x64 `cargo clippy --locked --all-targets -- -D warnings` | 通过 |
| `cargo fmt --check` | 通过 |
| `cargo check --locked --target x86_64-pc-windows-gnu --no-default-features --all-targets` | 通过（不链接 SQLite，不生成 Windows EXE） |
| Windows 原生带内置 SQLite 的编译、实机、资源占用 | 待验收 |

`tests/process_smoke.rs` 使用中文文件名的合成进程、独立工作目录和真实子进程，覆盖启动、两个实例、单实例记录器、结束与预览；可在 Windows 上原生重跑。没有真实账号、游戏或私人数据参与测试。

## 现有代码与后续策略

主仓库已有 `tracker.py`、`tracker_store.py`、`desktop.pyw`、`journal_schema.py`、`steam.py`、`tests/integration/recorder_smoke.py` 及相关测试。它们是现有产品兼容基线，不是新 Agent 的独立实现；先复用经过验证的思路及契约；新 Agent 已采用 Rust + Win32 + SQLite 的独立原型，仍需 A1 实际 Windows 测试确认最终选型。不要搬迁、覆盖或删除这些文件。本工程开发只动 `agent/`；共享接口和手机导入器需要单独协调。

运行时数据应放在用户选定的目录或 Windows 本机应用数据目录，不放 Git 工作区。不提交真实游戏列表、截图、存档、设备名字、账号凭据或真实数据库。

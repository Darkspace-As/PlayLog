# PlayLog Agent · Windows 采集器

独立于手机界面的轻量 Windows 游戏活动采集工程，和 PlayLog 手机端共享同一 Git 仓库，但独立开发、测试、构建及发布。当前状态：**A1 源码原型已实现（0.1.0-alpha.1），Linux 核心和真实进程测试通过；Windows x64 接口交叉检查通过，仍待 Windows 实机与原生构建验收**。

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
- 尚未实现 A2 自动发现 Steam、本地历史读取、多账号、多安装身份，A4 截图，A5 存档备份，A6 ZIP，A7 托盘、自启动和网盘，A8 手机导入。当前 CLI 不要求账号或网络，也未设置自启动。

### 测试状态

| 检查 | 结果 |
|---|---|
| Linux x64 `cargo test --locked --all-targets` | 12 通过，0 失败，1 个仅供子进程调用的夹具默认忽略 |
| Linux x64 `cargo clippy --locked --all-targets -- -D warnings` | 通过 |
| `cargo fmt --check` | 通过 |
| `cargo check --locked --target x86_64-pc-windows-gnu --no-default-features --all-targets` | 通过（不链接 SQLite，不生成 Windows EXE） |
| Windows 原生带内置 SQLite 的编译、实机、资源占用 | 待验收 |

`tests/process_smoke.rs` 使用中文文件名的合成进程、独立工作目录和真实子进程，覆盖启动、两个实例、单实例记录器、结束与预览；可在 Windows 上原生重跑。没有真实账号、游戏或私人数据参与测试。

## 现有代码与后续策略

主仓库已有 `tracker.py`、`tracker_store.py`、`desktop.pyw`、`journal_schema.py`、`steam.py`、`tests/integration/recorder_smoke.py` 及相关测试。它们是现有产品兼容基线，不是新 Agent 的独立实现；先复用经过验证的思路及契约；新 Agent 已采用 Rust + Win32 + SQLite 的独立原型，仍需 A1 实际 Windows 测试确认最终选型。不要搬迁、覆盖或删除这些文件。本工程开发只动 `agent/`；共享接口和手机导入器需要单独协调。

运行时数据应放在用户选定的目录或 Windows 本机应用数据目录，不放 Git 工作区。不提交真实游戏列表、截图、存档、设备名字、账号凭据或真实数据库。

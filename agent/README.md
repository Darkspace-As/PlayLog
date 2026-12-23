# PlayLog Agent · Windows 采集器

独立于手机界面的轻量 Windows 游戏活动采集工程，和 PlayLog 手机端共享同一 Git 仓库，但独立开发、测试、构建及发布。当前状态：**A1–A3 核心源码及 CLI 原型已实现（0.1.0-alpha.1 开发分支），Linux 回归与 Windows x64 类型交叉检查通过；仍待 Windows 实机与原生构建验收**。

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
- A2-01 已增加 Steam 本地多库、账号历史、非 Steam 快捷方式、构建版本和截图目录分组预览。A2-02/03 已加入其他平台候选与精确 EXE 绑定、完整身份与旧数据导入；A3 已加入档案存储、备份校验。仍需 A4 自动媒体归档，A5 自动存档扫描与备份，A6 ZIP，A7 托盘、自启动和网盘，A8 手机导入。CLI 不要求网络，也未设置自启动。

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

标准 Windows 安装路径唯一时可以省略 `--root`；自定义路径应明确指定。可用 `--account 数字目录ID` 只读选定本地账号；缺省不读取账号历史。输出不会显示完整路径、真实账号目录标识和快捷方式启动参数；持久化使用本地随机档案 UUID，对账号目录 ID 的映射只留 SQLite。首次打开已识别 A1 数据库先备份原库再事务升级到 schema v3，保留原设备、映射及会话。非 Steam 的 64 位 GameID 按字符串输出，未知值仍是 null。安装清单的 Build ID 不是公开营销版本号或所有权证明。截图分组只数已有图片和字节，未备份原图；没有可靠匹配的组标 unresolved。Steam 历史累计分钟不与 Agent 实测时长相加。目录或文件格式变化时会提示警告；曾导入的数据不会因本轮缺失而删除。这些数据仍在 `steam-catalog`，确认商品后可关联至作品 UUID；正式导出与手机协议以后协调。

### A2 · 跨平台识别、档案身份与旧记录

```powershell
# 只读预览，不创建 DB；手动给出自定义根目录
cargo run --locked -- discover --source auto
cargo run --locked -- discover --source local --root "D:\Games\MyGame" --title "我的游戏"
# 保存候选并检查随机 UUID，确认才开启精确 EXE 监听
cargo run --locked -- discover-save --source steam --root "D:\Steam"
cargo run --locked -- candidates
cargo run --locked -- confirm --candidate CANDIDATE_UUID
cargo run --locked -- identities
cargo run --locked -- profile-add --platform steam --label "我的档案"
cargo run --locked -- legacy-scan --file "D:\Old\tracker.db"
# 确认旧数据后才导入；重复不会增加历史记录
cargo run --locked -- legacy-import --file "D:\Old\tracker.db"
cargo run --locked -- legacy-catalog
cargo run --locked -- steam-details-import --file "D:\Metadata\appdetails.json"
cargo run --locked -- steam-details
```

来源支持 steam、epic、gog、heroic、local；auto 只使用已知标准根。平台商品、作品、安装、档案分离。精确 manifest EXE 优先，推断匹配优先最深目录，同级冲突等待确认；不会自动登记安装器/未知进程。可用 confirm --game-id UUID 关联已知作品，rename 保留作品 UUID。换账号时先 stop，再用 confirm --game-id UUID --profile-id UUID --switch-profile yes 明确切换，保留历史场次及原安装。账号不会自动推断。旧 tracker 仅白名单只读完成记录/库快照；平台累计及旧历史绝不充当实测场次。Steam 商店资料只允许显式导入离线 AppDetails JSON（非自动网络爬取，非拥有权或来源真实性证明）。

### A3 · 本地档案与备份

```powershell
# 示例 UUID 需替换为 identities 中实际值
cargo run --locked -- archive-add --game-id GAME_UUID --kind screenshot --file "D:\Screenshots\example.png"
cargo run --locked -- archive-add --game-id GAME_UUID --kind save --file "D:\Saves\slot1.sav"
cargo run --locked -- archive-list
cargo run --locked -- archive-policy --max-bytes 10737418240 --keep-days 90
cargo run --locked -- archive-doctor
cargo run --locked -- stop
cargo run --locked -- archive-backup --destination "E:\PlayLogAgent-Copy"
cargo run --locked -- --data-dir "E:\PlayLogAgent-Copy" archive-doctor
```

原件保持不动；SQLite 索引关联作品、安装、档案和可选场次；按游戏 UUID / SHA-256 存储内容、支持独立分类和同游戏内容去重。archive-add 是显式单文件归档（按扩展名限制，不是图像解码或多文件存档恢复）；自动发现、监听、缩略图及 Ludusavi 在 A4/A5。配额限制新增文件，保留天数仅预览过期对象数、**不自动删除**。校验发现损坏/孤立对象只报告，不自动重建或删除。备份必须用全新目录，仅复制一致数据库和已索引文件、校验通过后交付；源目录保留，确认后手动更换 --data-dir，不要同时运行同设备身份的两份数据。数据库 schema 1/2 自动备份并事务迁移 v3；日志有限轮替，change_log 与回执为 A6 的基础，并非 ZIP/手机导入。真实 Windows 长路径、ACL、物理磁盘满、可移动盘和断电验证仍待验收。

### 测试状态

| 检查 | 结果 |
|---|---|
| Linux x64 `cargo test --locked --all-targets` | 32 通过，0 失败，1 个仅供子进程调用的夹具默认忽略（本轮新增 12 个发现、身份、档案、迁移及隐私测试） |
| Linux x64 `cargo clippy --locked --all-targets -- -D warnings` | 通过 |
| `cargo fmt --check` | 通过 |
| `cargo check --locked --target x86_64-pc-windows-gnu --no-default-features --all-targets` | 通过（不链接 SQLite，不生成 Windows EXE） |
| Windows 原生带内置 SQLite 的编译、实机、资源占用 | 待验收 |

`tests/process_smoke.rs` 使用中文文件名的合成进程、独立工作目录和真实子进程，覆盖启动、两个实例、单实例记录器、结束与预览；可在 Windows 上原生重跑。没有真实账号、游戏或私人数据参与测试。

## 现有代码与后续策略

主仓库已有 `tracker.py`、`tracker_store.py`、`desktop.pyw`、`journal_schema.py`、`steam.py`、`tests/integration/recorder_smoke.py` 及相关测试。它们是现有产品兼容基线，不是新 Agent 的独立实现；先复用经过验证的思路及契约；新 Agent 已采用 Rust + Win32 + SQLite 的独立原型，仍需 A1 实际 Windows 测试确认最终选型。不要搬迁、覆盖或删除这些文件。本工程开发只动 `agent/`；共享接口和手机导入器需要单独协调。

运行时数据应放在用户选定的目录或 Windows 本机应用数据目录，不放 Git 工作区。不提交真实游戏列表、截图、存档、设备名字、账号凭据或真实数据库。

# PlayLog Agent 独立开发日志 / 接手

## 2026-12-25 · 0.7.1 稳定性复核

从 44b3095 接续，50cffba 修复时钟回拨时的退出回执、备份历史离线和空间预检，限制相册预览并提示旧自启动路径。2ea7c2e 增加隔离 v1/v2 样本生成与校验。保留快捷助手自愿开启和原高级入口。未改手机业务、自动交换格式或签名。

Windows 11 x64 26100，隔离复现历史目录缺失导致统计重置、系统时间倒退导致错取前一场。修复后 managed、features、图库返回及独立交换样本脚本通过。0.7.0 同源 Rust 引擎基线用两个重叠外部合成进程运行 420.6 秒，CPU 3.33 秒，工作集峰值 10.86 MiB。该指标只覆盖引擎。候选的最终验证记录单列于草稿 #17。

## 2026-12-25 · Windows 0.7

0fe2f96 基线上，45c0249 完成 Windows 增量，e274501 加入两版协议、手机接收和交叉测试，c9815a3 对齐 Games 的预览重构。实测旧版两种来源都关闭时按键虽触发，提示没有改变。新控件检查覆盖取消不写偏好、仅开启本机读取、重复点击及完成反馈。修复了含成就档案恢复校验中的错误变量。执行范围与未验证项见[交接](docs/WINDOWS_RC.md)。

## 2026-12-25 · Windows 0.6

00acf11 开始调整父窗口、日期、分类和导航。后续接入固定发行版的独立配置、离线清单和原生历史。按实际 CLI JSON 适配。旧 SQLite 与手机交换保持原版本。真实资料只在本机隔离核对，仓库只保留合成测试。

## 2026-12-25 · Windows 0.5

从 84eeb86 接续，复核 Games e278327。f05d4ec、e50fc8b 增加全库位置检查、跨商品重复信号、独立文件组保护和暂停收尾。b431cab 改造 WPF 主窗口、平台导航、详情和主题。原 v5 数据表及手机 v1 交换保持兼容。实际库仅在本机隔离副本与临时恢复目录检查，真实路径、账户和文件均不提交。见 [交接与验收](docs/WINDOWS_RC.md)。

## 2026-12-25 · 桌面档案中心候选版 0.4

从 37485b2 接续，保持 SQLite v5 与手机包 v1。新增历史证据建档、受限存档查找、分页收件箱、来源状态、分账号时长和成就、按角色使用图片、Store 包入口与虚拟化发现页。测试分为合成 Windows 旅程、本机只读抽查与未完成的实机项目，详见 [交接](docs/WINDOWS_RC.md) 和草稿 PR #17。

## 2026-12-25 · 桌面资料与进度 0.3

在 1d4b2e7 单文件版上新增独立授权、Steam 商店与 Wikidata 查询、离线封面和作品资料、本机成就及两种存档解析。商业资料只作展示，来源身份、个人编辑、数据库和传输协议保持原有规则。Windows 11 使用公开商品及临时档案，真实账号和真机未验。最新可复核的提交、附件、测试及限制见 [草稿 #17](https://github.com/Darkspace-As/PlayLog/pull/17)。

## 2026-12-25 · 作品档案、场次回顾与增量交换

- 在 f61f186 上继续。d0a34d5 增加事务式换路径和纠正归属，保留原安装、场次及纠正记录。cde8272 单独接入本机游戏页和 PC 档案，用精确来源和兼容副本 ID，既有手动复制规则不变。83db3ee 连接作品编辑、回顾、媒体浏览、恢复清单、交换目标和桌面备份。
- 本机 1,200 款合成游戏、12,000 条历史，档案页从整库绘制改为每页 30 行。同机一次离屏布局从 2,012 ms 降至 62 ms，非启动或帧率指标。新增 1,201 款首尾页边界回归和 recording.py 后台采样。
- 运行 Windows 合成流程，核对移动后历史、原件校验、上一版差异、分页、全量和增量重复接收。WSL Swift 检查身份、备份与回执。按最终构建 SHA 查看 [草稿 PR 的结果](https://github.com/Darkspace-As/PlayLog/pull/17)。保留真机、长期运行、文件提供器和个人日记关联待办，见[交接](docs/WINDOWS_RC.md)。

## 2026-12-24 · 单文件图形候选

12bbf51、35cbc99 接入本机清单与已确认规则，支持运行中授权单文件和目录。windows/ 采用 WPF 与已有 Rust 引擎。自动定位、可补选目录、账号授权、截图与存档、设置及使用说明集成在 PlayLog.exe。独立新档案验证合成四平台、真实 Windows 子进程、原件另存与存档恢复、iOS JS 去重和八页渲染。CI 仅上传单个 EXE，按对应提交的作业日志核验。未改手机协议、签名和发布设置。见[交接与复验](docs/WINDOWS_RC.md)。

## 2026-12-24 · Windows 0.1.0-rc.1

- 经用户明确恢复。核实 main d0a4bc0 已含 feat/agent-a1 e6c45da 和 A8 b2bc5e7，Games bb0eef9 另有 PC 备份、空档案恢复、回执和冲突保护。以 Games 为父线创建 feat/agent-windows-ready，[草稿 #17](https://github.com/Darkspace-As/PlayLog/pull/17)，保持现有客户端、签名、发行和其他流水线不变。
- 3c99896 原生基线发现 7 个备份/迁移访问拒绝和 1 个子进程超时。67a5365 改可写刷新、确认路径与短目录名、重叠计时、当前桌面会话、休眠时钟和前台证据；强杀重启验证。80eb950 接入双击、发现确认、启停、追加 EXE、导出和等待退出；原生 JSON 新文件。2dabe5e 修复 Windows 测试夹具未关闭 SQLite 连接。
- 403308c 首个便携包；1f9118b、a740c3e 增加离线恢复、实际快捷方式和 JSON/ZIP 跨端去重、资源采样、Ludusavi 0.31 隔离复验。9a38cfe 防止在残缺档案上新建数据库。Windows 11 原生 GNU 58 通过、0 失败、1 个子进程夹具按设计忽略，fmt、Clippy 通过。见 [实测、复跑和剩余验收](docs/WINDOWS_RC.md)。Android、成就、通用进度、Mod 和性能面板后置。

- 67b1700 在 Windows 11 本机重复验证 58 个 Rust 测试、11 个接收 JS 测试、13 个旧手机传输/日记/档案 Python 用例和 21 组 WSL Swift 隔离检查。用 bb0eef9 旧程序的合成 v5 档案验证候选版读取、校验备份与保留旧版副本。远端 Games 同期推进至 121fb7d，保留四个新提交，修复两处文档冲突，未改其手机代码。最终构建请按 PR 最新提交核对。

- a02601d 已保留 Games 121fb7d。桌面能创建快捷方式，Windows runner 的 WScript.Shell 测试前置步骤返回 1。区分桌面快捷方式和无桌面独立启动器两种验证，各自要求首个实例已被观察才允许开启第二个；不改变 Agent 运行逻辑。

- 576455b 的 CI 已通过，但 Windows 11 长一点的本地托盘采样发现退出时标准错误管道失效可导致 Win32 回调异常终止。复现为关闭启动方的 stderr 管道后退出，2/2 异常。移除共享停止逻辑中的打印，仅 CLI 尝试输出诊断；验证脚本主动关闭管道，要求正常退出。不要使用该旧构建，以草稿 PR 最新通过的 SHA 和附件为准。

- b5bfe70 本地运行 180 秒的调试版通过关闭管道、快捷方式与直接启动重叠、退出落盘及手机协议回放。另用 Win32 消息验证首次使用的中文路径选择、显式确认、状态显示，发现对话框期间额外发送 WM_CLOSE 会让默认处理提前销毁托盘。现保留退出请求到对话框关闭后，等待记录器退出。--check-welcome 在隔离桌面测试档案重现该情形。最新便携包及精确 SHA、复测结果见草稿 #17。

## 2026-12-24 · 历史封存整理

用户批准将 A1–A8 与最新 PlayLog 合并 main，暂停继续开发。Agent Rust 源码、锁文件和交换协议保持原样，README 精简，原完整命令移至 [使用指南](docs/USAGE.md)。本轮复跑实际 Linux Agent→iOS 同源 JS 交换测试通过；原生 Windows/iOS、Android 导入、真实云盘和 A9/A10 暂停，不启动新构建或发行。详见 [封存交接](../docs/development/FROZEN_STATUS.md)。

## 2026-12-23 · A0

- 用户批准同一个 Darkspace-As/PlayLog 仓库内独立建立 Windows 后台采集工程，并在不同对话并行维护手机端与采集端。采集端仅记录、分类、备份、导出/同步，不做完整游戏库与数据显示。
- 基线：远端 main 唯一正式产品分支，开工观察 HEAD f42879219a5d46f88f0ada8b286ee1e5b7236846；旧 Python tracker/store、桌面 GUI 与共享 journal schema 已存在。iOS 当前仍在独立体验修复/验证，禁止干扰。
- 建立 feat/playlog-agent 工作分支以及 agent/ 项目文档、边界、计划、交换提案和本目录忽略规则；不迁移已有源文件，不改手机或根构建，不运行 Windows Build/Release，不合并 main。
- 本轮为文档初始化；没有独立采集程序、Windows 二进制或手机导入器。A1 待开发、Windows 实机和兼容测试待执行。现有根记录器测试不是新 Agent 的验收。
- 接手先核对实际分支 HEAD 和 PR，再读 agent/AGENTS.md 与 PLAN.md。下一步评估复用基线、隔离 Windows 进程观测与最小会话存储。工作期间只修改 agent/；与手机端另一个对话协调 CONTRACT.md 后才考虑共享接口。

## 2026-12-23 · main 源码整合

按用户最新授权，A0 目录和文档与 iOS V4、仓库分类同时汇入默认 main；从实际最新 main 开独立分支继续 A1。这个整合不改变手机端数据合同、旧 tracker 或新 Agent 的 A0 状态，不执行 Windows Build/Release。

## 2026-12-23 · Agent 实施总计划（A0 后续）

- 用户确认此对话今后主要负责 PlayLog Agent。远端 main 已实际整合 PR #9/#7/#8，基线 9817cde53dba285578924251da99245292f4552d；Agent 仍是 A0 文档骨架，旧根 tracker 和移动端不变。旧 iOS 构建取消/失败不属于 Agent 验收。
- 从 main 创建 feat/agent-a1，完成 PLAN.md 的产品边界、技术选型提案、A1–A10 任务/依赖/验收/里程碑、存储/识别/同步/安全/跨端测试、独立发布策略。更新 README 和 AGENTS。首选 Rust + Windows 原生 API + SQLite，A1 实测决定；Linux 本机缺 Rust/.NET 与 Windows 原生测试环境。
- 本轮只提交计划及日志，没有 Agent 源码、协议变更、测试、可执行文件、Build/Release；不改手机端/根文件。下一步 A1-01–04（最小无 UI 进程监听、会话状态机、SQLite CLI）、并行仅指独立模块工作，不宣称已有并行代理实施。真实 Windows、脱敏样例及手机端交换合同另行验收。

## 2026-12-23 · A1 源码原型 / 测试检查点

- 用户确认按计划继续；仅在独立 feat/agent-a1（PR #10，计划提交 b407aa17c3fd2fc705a4db469aaf81c7ec307857）实施，不接管手机端或根构建。采用 Rust 单 package、Win32 只读进程 API、SQLite 默认 bundled feature；版本 0.1.0-alpha.1。
- 新增 CLI register/list/scan/status/enable/disable/run/stop/export-preview，随机稳定设备、游戏与安装 ID，精确 EXE 映射、单实例锁及停止请求代际隔离；默认 2.5 秒观察，普通软件不产生记录。新 Agent 数据库不迁移或覆盖旧 tracker。
- 状态机按 PID+创建时间识别，共享游戏的重叠进程只计一次；权限丢失/不完整扫描/时钟或休眠间隔均以最后确认时刻关闭。保存观察运行时长和可选前台证据，不声称测得玩家活动时长。SQLite 事务、WAL、FULL 同步、开放记录恢复、未知 schema 拒绝重建，正式会话不可被后续写入篡改；预览排除未完成会话和本地 EXE 路径。
- 验收：隔离环境 Rust/Cargo 1.100.1；`cargo test --locked --all-targets` 12 通过（1 解析、6 状态机、4 SQLite、1 真实 Linux 子进程测试），0 失败，1 子进程专用夹具默认忽略但由 smoke 调用。中文文件名的合成游戏从外部启动，验证重叠实例、重复记录器拒绝、退出/停止和预览隐私。`cargo clippy --locked --all-targets -- -D warnings`、`cargo fmt --check` 均通过。
- `cargo check --locked --target x86_64-pc-windows-gnu --no-default-features --all-targets` 通过，包括 Windows adapter 与 Windows 可执行的 smoke 测试源码。该命令不完成原生 SQLite 链接，不生成 Windows EXE，不等于 Windows 运行；Windows x64 实机、MSRV、原生资源基准和完整依赖许可证审查待验。
- 尚无 Steam 自动发现/历史累计、截图、存档、正式导出 ZIP/手机导入、自启动、托盘和云盘。下一步 A2 先实现只读 Steam 多库、快捷方式与可用历史元数据，累计不与实测会话相加；同时保留 A1 Windows 原生验收清单。仅 Agent 源码及本地测试，未触发移动端或 Windows GitHub Build/Release。

## 2026-12-23 · A2-01 Steam 本地档案与历史原型

- 用户补充了 Steam 官方档案、实时计时、Steam 截图与录像、Ludusavi 存档、成就、真实进度、素材、版本、可选性能、MOD（推定）与手机日记需求；新增 ARCHIVE_SOURCES.md 综合具体参考与分阶段提案。不自动抓取 SteamDB；未 vendoring 任何第三方项目代码/数据。
- 远端 main 开工观察 a77e572f392df2e65fcbc272cc89d6e8cf7ff59d，较 9817cde 的 agent/ 无变动；接续独立 PR #10 源码提交 0288fc7a25c3a01a5479c1d8d28b438b087ad019，不动主分支或手机侧。新增 discovery/vdf、discovery/steam 和 steam_store。
- 支持 `steam-scan`（纯预览，不创建 DB）、`steam-import`（显式写入）、`steam-catalog`（已保存来源）。阅读多库 ACF、Build ID、更新时间、指定本地账号 localconfig 累计分钟/最后游玩、binary shortcuts 完整长 ID 和已有截图分组。默认不读取账号；选择 all 或数字目录 ID 后才读账号相关文件；不输出真实目录标识、绝对路径和命令参数；不向 Steam 写入任何数据。未知媒体 ID 归 unresolved，不猜测。
- DB schema v1→v2 新增 4 张来源表，保留 A1 session、规则及设备 ID。每账号本地随机 UUID，重复导入 upsert，缺项不覆写已有历史，旧观测不覆盖更新值。历史累计从不写入实时场次/总运行毫秒。当前仅目录分组及数量/字节预览，尚未复制图片或读取真实图像格式；媒体归档 A4、正式手机导入 A6/A8。
- Linux Rust/Cargo 1.100.1：20 测试通过、0 失败、1 个合成子进程夹具默认忽略（实际 smoke 调用）；8 个新增测试（2 个 VDF 解析，6 个合成 Steam 多库、多账号、shortcut、截图、重复/缺失/坏源隔离、迁移、CLI、越界链接相关测试）。Clippy -D warnings、fmt、Windows x64 GNU 无默认特性的 all-targets 类型检查通过。未真实运行 Windows 或使用玩家私人数据，未构建发行产物。
- 下一步 A2-02/03：Epic/GOG/本地候选发现、明确确认 Steam 安装/快捷方式与真实 EXE、作品/商品/安装/档案身份映射。然后 A3/A4/A5 完整档案目录、原图去重与 Ludusavi 备份。历史版本、性能、进度、日记目前为实施草图，未声明已接入。


## 2026-12-23 · A2/A3 核心源码检查点

- 用户明确要求完成 A2 和 A3；在 feat/agent-a1 / PR #10 继续，前一远端提交 b738c4c0fc3e09c85b65d6712804c9742cb47637；核对当时 main a77e572f392df2e65fcbc272cc89d6e8cf7ff59d，未修改根或手机端。
- A2-02：Steam/Epic/GOG（含 Windows 注册表）/Heroic/手选本地游戏目录候选扫描；只读预览与显式保存分开，限定目录、精确目标优先、辅助 EXE 排除、歧义不自动登记。
- A2-03：稳定作品、商品、安装、账号档案 UUID；重装/改名/跨来源显式关联，切换账号不改写旧场次；Steam 历史关联；旧 tracker SQLite queue/JSON 库白名单导入、重复幂等、保留源记录；AppDetails 离线 JSON 资料原型，自动在线获取后置。
- A3-01/02：schema v3、备份后事务迁移 v1/v2、完整性/外键检查、会话观察、媒体/备份/对象索引、变更日志与回执基础；按游戏 UUID、SHA-256 隔离和去重；显式单文件归档、限额与保留预览、原件不动、验证备份、日志轮替。尚不自动删除、恢复或生成 ZIP。
- Linux/Cargo 1.100.1：32 通过、0 失败、1 辅助子进程夹具默认忽略；本轮新增 12 项。clippy --locked --all-targets -- -D warnings、fmt --check 通过；Windows x86_64-pc-windows-gnu 无默认特性 all-targets 类型检查通过，不代表原生链接或 Windows 实机运行。
- 剩余：真实 Windows 安装/账号/长路径/ACL/物理磁盘满/可移动盘/断电验收；未实际接触私人账号、存档、游戏进程。A4 自动截图/录像、A5 Ludusavi、A6 交换 ZIP、A7 托盘/同步、A8 手机导入、A9 Windows 正式交付。没有触发远端 CI、Build/Release 或合并；源码检查点不等同正式可运行版本。


## 2026-12-23 · A4/A5 核心源码检查点

- 用户批准继续 A4/A5，基于 feat/agent-a1 / PR #10 的真实远端提交 bddb947cc81f9da5ac6198624a62aeab1b62a4e7；核对 main 及 iOS Actions，移动端独立开发和构建中，本轮只改 agent/。
- A4：指定 Steam 账号原图与已确认 Steam/Shortcut 身份、screenshots.vdf 时间证据；未知 ID 待分类；用户指定游戏专用截图/录像目录并可精确文件；稳定文件双观测、默认 15 秒独立线程轮询与增量补扫、同游戏 SHA-256 原件去重、媒体事件、image 0.25 限制解码与 JPEG 缩略图。仅已有导出录像，不解析 Steam 时间轴、不自动录屏、不猜混合目录身份。
- A5：Ludusavi 官方 CLI 文档 https://github.com/mtkennerly/ludusavi/blob/master/docs/cli.md 及 API JSON 说明 https://github.com/mtkennerly/ludusavi/blob/master/docs/help/command-line.md；显式可信外部程序固定单游戏预览、禁清单自动更新/云同步（或 UTF-8 JSON），根/文件白名单，注册表只计数。无捆绑二进制/清单。游戏不再运行后稳定扫描，完整版本列表 + 按内容增量复用；失败不提交完整版本，保全源与旧版本；校验后只恢复到新目录，保留预览保护最新版本，不执行原位覆盖/自动删除。
- Schema v4：v1/v2/v3 备份迁移、媒体事件/来源/待分类/缩略图/版本文件索引及变更日志；doctor 验证版本数量、字节和关联；本地档案整体备份可携带 v4。未修改根或手机端交换协议。
- Linux Rust/Cargo 1.100.1：42 passed、0 failed、1 child helper ignored（实际 smoke 调用），新增 10 个测试，包括真实后台采集、原图去重/缩略图、Steam 索引/账号/Shortcut、Ludusavi 固定调用参数合成程序、存档稳定/版本/配额、恢复/损坏拒绝、v3 保全。Clippy -D warnings、fmt、Windows x64 GNU 无默认特性 all-targets 类型检查通过。真实 Windows/Ludusavi 可执行程序、Steam 和 Game Bar、特殊文件锁/ACL/移动盘/物理 IO 等未验收。
- 下一步 A6 正式 ZIP/JSON 交换和增量回执，A7 托盘/自启动/同步文件夹。仍无原生 Windows 安装包，不主动触发远端 CI/Build/Release、不合并 main。

## 2026-12-23 · A6/A7 核心源码检查点

- 用户批准继续 A6+A7。基于真实远端 feat/agent-a1 / PR #10 的 d880f4908a469cbe37c1b169f9810a46508e45c2；开始时 main 08556b06f3dd8584aa728e31a51498fae3b47b63，iOS 构建独立进行。仅改 agent/；不修改共享协议实现、手机端、根目录、CI 或发布。
- A6：新增 exchange.rs 与 ZIP/JSON v1，类型/游戏/日期选择、快照全量/变更日志增量、稳定 ID 和内容寻址对象、原件/缩略图明确选择、严格版本/引用/文件数量/大小/中央目录/路径和 SHA-256 校验、原子新文件无覆盖、回执去重；已关闭场次毫秒观测与 Steam 累计、快捷方式、Build、脱敏商店资料、旧记录分开。保留旧 exact journal 场次预览，未改变旧协议。三份 JSON Schema、完全合成 fixture、生成 ZIP/ready 脚本和手机对接文档已加入。本地备份依然用于原路径恢复；手机交换包只含存档不透明文件 ID。摘要不是签名，交换包未加密；ACK 是本机验证而非手机接收。
- A7：Windows 原生 Win32 托盘及当前用户 HKCU Run 登录启动（默认关闭），暂停/恢复、登记 EXE、发现、打开数据目录、立即同步和退出；CLI 负责详细设置；独立后台同步线程、每目标固定范围/游标、不可变 ZIP+ready、冲突不覆盖、校验后才推进、失败退避、无变化不重发；schema v5 事务迁移/原库备份，完整档案副本禁用同步。支持用户自行安装的云盘文件夹客户端和可选 HTTPS WebDAV，后者 Windows Credential Manager、TLS 验证、条件 PUT 和远端回读，撤权禁用、不自动删除远端、不给凭据进包。
- Linux Rust/Cargo 1.100.1：57 passed、0 failed、1 子进程 helper ignored（实际 smoke 使用），A6/A7 新增 15。cargo test --locked --all-targets、clippy --locked --all-targets -- -D warnings、fmt --check、Windows x64 GNU cargo check --locked --target x86_64-pc-windows-gnu --no-default-features --all-targets 和 Linux cargo build --locked 通过；合成 fixture 实际生成 ZIP/ready 后使用 CLI 校验通过，三份 JSON Schema 结构验证通过，旧式场次用根 journal_schema 校验通过。模拟条件上传/冲突、真实临时文件夹及独立后台线程，不用私人资料或真实网盘密码。
- 余项：原生 Windows EXE 链接、托盘/自启动/凭据库存取实机、真实 Steam/Ludusavi/游戏、真实 WebDAV/坚果云/iCloud/OneDrive、资源验证均未完成；停止时等待在途复制/传输，详细设置 CLI。A8 独立手机导入器需按 CONTRACT.md 接手并双端实测；A9 Windows 独立 Build/Release 需授权。本轮是源码检查点，不代表正式安装包或真实手机导入。

## 2026-12-24 · A8 iOS 对接源码检查点

- 用户调整文件归属，明确批准本轮在现有 Agent 独立 PR #10 直接对接 iOS。以远端 A7 3edd9fdf4260b5984b75da9b75ad12fac6679465 和最新 main 08556b06f3dd8584aa728e31a51498fae3b47b63 为共同父提交，保留 V4 最新移动改动。禁止直接合并 main、构建/发行和触发 CI，Android/Web/服务端非本轮目标。
- Agent v1 wire 格式未变；新增 examples/export_mobile_json.py，调用真实 Agent `package-preview --files none`，写 UTF-8 新文件前边界/回读核验，同名拒绝覆盖，避免 shell 编码。新增实际生产者 fixtures 和合成端到端脚本。核对时间合同及缩略图路径语义。原 Agent Rust 代码不必为兼容重复实现。
- iOS 原生入口 PC 游戏档案，手动 ZIP/索引 JSON、独立 Files 同步目录 ready 列表，用户逐包预览；ZIP 中央目录/本地头/CRC/SHA 及原件分块校验，JS 核心严格结构/引用/游标/冲突，私有暂存、内容去重及原子 ledger。分设备/游戏场次毫秒、截图/缩略图、录像原件、存档版本、Steam 历史及未关联数据。用户手动选择才复制无损整秒、与旧本机记录无重叠的场次；不自动写账号/平台所有权、服务器、日记。旧 MobileTransfer 不包含 PC vault；保留交换包。未做手机 direct HTTPS、WebDAV 登录、自动后台接收或 Android。
- 本轮实际可用测试：复用 A7 Linux Agent 编译产物生成 full+delta ZIP/ready、合成 PNG/缩略图及存档、metadata JSON，并直接执行 iOS 使用的同源 Node JS verifier/planner；重复、不同范围、历史与未知毫秒、损坏/引用/冲突/游标缺口及纯 JSON 双传输验证。9 项新 Node 测试通过；现有根回归 31 JS 脚本与 135 Python 通过。4 个 iOS XCTest 源码已新增，设备 fixture 均为隔离合成数据。Swift/Xcode、原生 JavaScriptCore/Compression、Windows、真实网盘和手机未运行；A8 真机和 Android 对接仍待，A9 未启动。

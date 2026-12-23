# PlayLog Agent 独立开发日志 / 接手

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

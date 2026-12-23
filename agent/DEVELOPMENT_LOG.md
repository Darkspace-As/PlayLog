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

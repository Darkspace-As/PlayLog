## V12.11 · 2026-12-24 · 大书库分轮、双机核对与冲突筛选

以 `2575724cae616557f7a6cfd818c1f6f99f8d9ef5` 为业务基线。`ExchangeBatch.swift` 由 SwiftPM 自动收录，保留原配对、加密和回执格式。切勿将“核对本轮文件”用作自动导入或云端送达凭据。参考[交接](HANDOFF.md)、[测试](TEST_REPORT.md)和[计划](PLAN.md)。

DevHost 可用 `--booklog-ui-test --booklog-ui-seeded --booklog-ui-reading --booklog-ui-sent` 启动仅含合成数据的已发送状态。检查 `book.exchange.inspect`、`book.exchange.deferredRecords`、`book.exchange.filter` 和 `book.exchange.unresolved`。真机上重点观察跨轮次手动回传、后台到期取消、暂存恢复及筛选后切换页面的选择保留。

---

## V12.10 · 2026-12-24 · 长笔记分轮、保存中断恢复与 Reeden 拒绝访问保护

从 `d51d6bc8e17bcd449df32890b58265cf3f90e840` 接续，见[本轮合同](HANDOFF.md)、[测试证据](TEST_REPORT.md)。新增 `PendingBookExchange.swift` 随 SwiftPM 自动收录。待登记时不推进游标，不可把本机输出文件当作另一端来信导入。用户确认前不要通知对端接收。在 DevHost 使用 `--booklog-ui-test --booklog-ui-seeded --booklog-ui-reading --booklog-ui-interrupted-save` 仅创建合成的保存中断状态。新增 `book.exchange.deferred`、`book.exchange.pending`、`book.exchange.verifySaved`、`book.exchange.abandon`、`book.sync.accessDenied` 界面标识。

---

## V12.9 · 2026-12-24 · 大书库增量、旧配对保护与恢复空间

从 `79a5f7688b02a50799a0f0a5ef7620988c756fdf` 继续。请先看[当前合同](HANDOFF.md)、[验收记录](TEST_REPORT.md)和[看板](TASK_BOARD.md)。SwiftPM 合成与规模用例已跑。保留 `BookLogCloud.pairingRevoked` 的提交后通知和每次绑定复验。断开只作用于当前档案，服务端授权仍须用户自行撤销。不要清理历史副本或把回执写入备份。

下一步在宿主验证断开时阻止在途上传、恢复后重配对、后台切换蜂窝权限、双窗口自动检查及锁屏重试。DevHost UI 新增本机档案页取消新建的用例。`book.archive.current`、`book.archive.other`、`book.sync.cellular` 为新增可访问性标识。

---

## V12.8 · 2026-12-24 · 独立备份保护、重读核对与授权复查

从 `6802f09c99673f47d5a9a4961ae9bed74ca75f65` 接续。先读[模块交接](HANDOFF.md)、[授权和冲突边界](RESEARCH.md)和[测试结果](TEST_REPORT.md)。旧文档只写明文备份、禁止处理所有并行重读或仅检查前台开关的部分已由本版更新。

---

## V12.7.1 · 2026-12-24 · 自动合并前的本机空间检查

接续 `7722b5e39ba27b7fb961eaf55dbf6562c8ab5db4`。已加入本机空间预检和恢复副本数量提示。接入时读[宿主合同](HANDOFF.md)，并保留 SwiftPM 两个目标的隐私资源。后续需在真机核验文件空间变化和 Xcode 隐私报告。

---

## V12.7 · 2026-12-24 · 已配对自建书库的自动增量交换

接续 `d9da5fc27c16a1819f6e5036fd001bebf66eec2a`。已为自建书库实现 BookLogCloud 的本机轮次、自动合并、可验证待发记录与手工恢复。宿主负责远端接口、密文、凭据与调度。请先读[宿主合同](HANDOFF.md)、[数据边界](RESEARCH.md)和[测试结果](TEST_REPORT.md)。下文保留为历次交接。

---

## V12.6.1 · 2026-12-24 · 同步文件的可选密码保护

接续 `55367fdc305e8ca2df8e7848834d05350748c414`。宿主可注入 `bookLogExchangeProtection`，未注入时保留独立开发宿主的明文流程。先读[宿主合同和验收入口](HANDOFF.md)、[测试报告](TEST_REPORT.md)及[数据边界](RESEARCH.md)。不涉及任何第三方授权或写入。下文各版本为历史记录。

---

## V12.6 · 2026-12-24 · 设备间文件同步与恢复

当前 `feat/book-prototype` 在既有 V9 结构上支持手动双向增量文件交换。接手从[模块交接](HANDOFF.md)、[测试报告](TEST_REPORT.md)和[数据边界](RESEARCH.md)开始。无新增远端写入，Reeden 维持只读。下面各阶段保留为历史记录。

---

## V12.5 · 2026-12-24 · 独立授权的后台读取

本轮增加 `BookLogBackgroundRefresh` 与独立的后台授权。根参数和 V9 数据库未改。宿主负责系统任务调度与停用、暂停、过期取消。原生接入和未验项目见[模块交接](HANDOFF.md)与[测试报告](TEST_REPORT.md)。旧版关于无后台实现的描述保留作历史记录。

---

## V12.4 · 2026-12-24 · 授权前台检查与备份核对

沿用独立分支、四个根页、SQLite V9 和 BOOKLOG1。宿主可控制 BookLog 自动检查，保存连接和持续前台刷新仍须用户分别授权。接手先查[交接](HANDOFF.md)、[看板](TASK_BOARD.md)和[测试报告](TEST_REPORT.md)。旧交接保留历史状态。

---

## V12.3 · 2026-12-24 · 阅读日历、重读与档案保护

本次沿用既有独立分支及模块路径。V9 数据库与宿主参数不变。阅读日历、已结束轮次、来源版本冲突和临时备份保护的最新证据见[交接](HANDOFF.md)与[测试报告](TEST_REPORT.md)。

---

## V12.2 · 2026-12-24 · 授权同步、阅读历史与多窗口

本轮以 [交接](HANDOFF.md) 和 [测试报告](TEST_REPORT.md) 为准。独立包与宿主保持相同公开根签名。已支持静态快照校验、受控的 WebDAV 刷新、手工历史和同档案多窗口协调。下文旧版封存状态仅供追溯。

---

# V12 接管记录

继续使用 `feat/book-prototype`，已落实下列 V11 交接中未归档的三项工作。SQLite 包模块现为 BookLogSQLite，数据库先做只读结构核验，DevHost 仅在显式 UI 测试启动参数下提供模拟切换器。参见 [最新状态](FINAL_READINESS.md) 与 [开发日志](DEVELOPMENT_LOG.md)。V11 原始证据保留。

---

# BookLog — Codex source transfer

This branch is an independent, source-only checkpoint for Codex. The user's explicit request authorizes publication to `feat/book-prototype` without merging main, launching CI, signing, or release. The source baseline is `integration/multi-app` commit `17c6eaa2786b09fcf62d55198266b401e663dd28`. All 74 files from the latest recoverable complete `BookLog-V11-handoff.zip` (SHA-256 `5e84960b5b10c29264d60be2575283141bd518b46695871456f01aa0528006b0`) are transferred without source changes. Source, standalone development host, tools, synthetic fixtures, tests, evidence and module README are in `ios/Modules/BookLog/`; the seven original development and handoff documents are in `docs/book/`. A forwarding document preserves the original README link. Original documents describe historical checkpoints, including the earlier planned `feat/book` name; this actual transfer uses `feat/book-prototype`.

## Start here

- [Final readiness](FINAL_READINESS.md), [handoff](HANDOFF.md), [test report](TEST_REPORT.md), [development history](DEVELOPMENT_LOG.md), [task board](TASK_BOARD.md).
- [Package](../../ios/Modules/BookLog/Package.swift), [module README](../../ios/Modules/BookLog/README.md), [native verification script](../../ios/Modules/BookLog/Tools/verify_native.sh).
- The archived evidence covers 87 selected Linux XCTest cases and one separate synthetic HTTPS loopback test, not native iOS acceptance. Actual Reeden live-cloud synchronization and production host extension permissions remain unverified. No private user backup, real database, screenshots or credentials are included.

## Last integration-review session: recoverable conclusions, not delivered code

The session after V11 reported a potential SwiftPM system-module collision (`CSQLite` in both BookLog and FilmLog), a need for read-only database identity/structure preflight before any WAL or migrations, and an optional development-host switch preview. The session also reported synthetic co-linking and isolation tests. However, the only recoverable file from that session is a README byte-identical to the V11 README; no revised source tree, test source, or 90-test evidence was archived. Consequently those reported changes are NOT part of this commit and must not be considered verified or present. Inspect the actual code and address these findings before integration; retain the original V11 evidence and do not claim the later test count for this branch.

## Integration constraints

Do not add the standalone DevHost `@main` to the production target. Keep BookLog data, credentials, navigation and backup separate; do not modify game/film/Agent or shared project configuration without coordinator authorization. Confirm the shell contract, dependency names, native Xcode build and simulator/device acceptance, and actual authorized Reeden provider before production integration. Do not assume private/deleted record semantics. No main merge, CI dispatch, signing or release in this source-transfer operation.

## V12.11 · 2026-12-24 · 大书库分轮、双机核对与冲突筛选

业务基线 `2575724cae616557f7a6cfd818c1f6f99f8d9ef5`。Linux SwiftPM `224` 项 XCTest、13 项 CLI、两份隐私清单和 iOS 语法检查通过。仍需 Apple SDK 类型检查、20 项 DevHost 原生界面测试、真实文件供应商和两台设备的大档案锁屏、低空间、内存及后台限时验收。宿主独立验证 HTTPS 回环和外层加密。本轮可供联合回归，尚缺正式发行验收证据。

---

## V12.10 · 2026-12-24 · 长笔记分轮、保存中断恢复与 Reeden 拒绝访问保护

业务源码 `d51d6bc8e17bcd449df32890b58265cf3f90e840`。SwiftPM Linux 规模回归 217 项、CLI 13 项、两份隐私资源和 iOS 语法解析通过。Apple SDK 类型检查、19 项原生 UI 测试、真实文件供应商、设备存储压力、第三方授权和后台调度仍待验。已提供合并基线，未达到正式发行验收条件。

---

## V12.9 · 2026-12-24 · 大书库增量、旧配对保护与恢复空间

当前业务基线 `79a5f7688b02a50799a0f0a5ef7620988c756fdf`。Linux 207 项 XCTest、13 项 CLI、两份 SwiftPM 隐私资源和 Apple 目标语法检查通过。未做 Apple SDK 类型检查、18 项 DevHost UI 用例、真机储存空间压力、系统钥匙串、锁屏后台、蜂窝切换、真实双设备及授权服务验收。宿主独立验证 HTTPS 回环、加密和断开后的调度。可进入联合回归，发行验收尚缺上述证据。

---

## V12.8 · 2026-12-24 · 独立备份保护、重读核对与授权复查

业务源码 `6802f09c99673f47d5a9a4961ae9bed74ca75f65`，附加测试 `6afb076454fc77578bc0a014aac502a39ab56409`。196 项 Linux XCTest、13 项 CLI 和两份 SwiftPM 隐私资源核对通过。真实外层加密由宿主验证。未进行 Apple SDK 类型检查、设备锁屏与后台调度、分享时退出、大文件内存压力、17 项原生界面用例和真实服务复测。尚未达到发行验收条件。

---

## V12.7.1 · 2026-12-24 · 自动合并前的本机空间检查

`7722b5e39ba27b7fb961eaf55dbf6562c8ab5db4` 通过 Linux 186 项 XCTest，包含 16 项云同步专项，13 项离线 CLI 检查也通过。SwiftPM 两份隐私资源已实测。未验证真机低存储、Apple SDK、Xcode Archive 隐私报告和系统后台行为，尚未达到发行条件。

---

## V12.7 · 2026-12-24 · 已配对自建书库的自动增量交换

`d9da5fc27c16a1819f6e5036fd001bebf66eec2a` 可交总控联调。Linux 183 项 XCTest、13 项 CLI 检查通过，13 个云同步用例另跑 4 轮。真实加密服务、条件写和调度由宿主验收，模块未运行 Apple SDK、17 项原生用例、真机与长期低存储测试。尚未达到发行验收条件。

---

## V12.6.1 · 2026-12-24 · 同步文件的可选密码保护

源码 `55367fdc305e8ca2df8e7848834d05350748c414` 可交总控整合。模块的 170 项 Linux XCTest 和 13 项离线 CLI 检查通过，额外重复 15 次晚返回取消测试。宿主的真实加密实现由总控另验。缺少 Apple SDK 编译、原生界面及设备间往返实测，尚未达到发行验收条件。详见[测试报告](TEST_REPORT.md)。

---

## V12.6 · 2026-12-24 · 设备间文件同步与恢复

功能提交 `dbc77252e844c0c0f688be1fb5d4b4851f9d028a` 可供总控整合。Linux 164 项核心回归、30 次额外重复和 13 项 CLI 检查通过。实际交换文件尚未在 iPhone 和 iPad 之间测试。16 项原生界面用例、Apple SDK 构建、系统文件选择与后台任务仍待设备验证，尚未达到发行条件。详见[测试报告](TEST_REPORT.md)。

---

## V12.5 · 2026-12-24 · 独立授权的后台读取

源码 `b7783ff4996ca69d1b2f3d97ff43ac0e3dfdfcf2` 可交总控整合。150 项核心 XCTest、13 项离线 CLI 及 60 次额外重复回归通过。DevHost 15 个原生用例未运行。未实测系统后台唤醒、锁屏和 Keychain、真实授权服务、Apple SDK 构建及原生界面。尚未达到发行验收条件。见[交接](HANDOFF.md)和[测试报告](TEST_REPORT.md)。

---

## V12.4 · 2026-12-24 · 授权前台检查与备份核对

源码 `a951681bbdd7b43258e2fa9dfae86badcf2804a1` 可交总控整合。Linux 核心 137 项、CLI 合成检查 13 项和三种并发行为各重复 20 次通过。DevHost 14 个原生 UI 用例尚未执行。未进行 Apple SDK 类型检查、签名、真实授权、真机或发行验证，未达到发行验收条件。见[交接](HANDOFF.md)和[测试报告](TEST_REPORT.md)。

---

## V12.3.1 · 2026-12-24 · Reeden 本地检查器

最新检查器提交 `c7fc77e3e26027668b850d22384ee087fa50a254`。原合成 UI 备份已可通过命令行全流程。13 项 CLI 样例和 127 项核心测试通过。设备、原生构建与真实服务的发行验收条件不变。

---

## V12.3 · 2026-12-24 · 阅读日历、重读与档案保护

功能提交 `0d3bda6fe0fe7add244673cccc972e061fd0f197` 可交总控进行源码整合。Linux 核心 127 项通过，并发恢复额外重复 20 次通过。13 项原生 UI 用例未执行。未达到发行验收条件。见[交接](HANDOFF.md)和[测试报告](TEST_REPORT.md)。

---

## V12.2 · 2026-12-24 · 授权同步、阅读历史与多窗口

`feat/book-prototype` 功能提交 `95d941c7df028aa7f7fe48e9b062ee12dbc12692` 已完成 Linux 核心回归 114 项，iOS 源码语法解析通过。支持总控源码联编与验证。尚未具备发行验收条件，真实服务、iOS SDK 构建、设备交互、锁屏和快捷指令仍待实测。参考 [交接](HANDOFF.md) 和 [测试报告](TEST_REPORT.md)。

---

## V12.1 · 2026-12-24 · 在线书目检索

功能提交 `8702e8c806b8ca5765238ac595a333929188a2d2` 已增加按标题或 ISBN 显式请求 Open Library，确认后本地新增作品与版本。未改变 V9 或备份协议。Swift 6.1.2 Linux 98 项核心回归通过，另测实际公开书目响应形状。尚未验证 iOS 实际请求和交互，独立 DAV TLS 由总控复核。此前“在线书目待实施”由本条更新。发行仍需核实 API 使用要求和真实设备验收。

---

# BookLog V12 · 宿主源码接入检查点

2026-12-24，实际分支 `feat/book-prototype`。在 V11 源码转交提交 `d2a036c5008076beb4feddcfbc84dc01b4323c16` 上增量开发。以下 V11 归档仅作历史证据。总控合同基线为 `663a19e09f001c22f4b0e5a4c9026f57d798c628`，代码通过回调接入，无需导入宿主业务。

- 已具备总控源码联编、合并审查条件。功能检查点 `cfbae821b948b5d705f7f3cc6148bbc60d2452b0`。Linux 95 项核心用例通过，独立 TLS 回环由总控记录。iOS 仅语法解析，9 项 DevHost UI 测试尚未运行。
- 上线条件未满足。必须通过同一提交的 Apple SDK 编译、原生交互和实际授权的来源验收。目录、账号、迁移与发布限制见 [交接](HANDOFF.md)，精确命令见 [测试报告](TEST_REPORT.md)。仅用户授权的导出文件和指定 WebDAV 对象可进入同步流程。
- V9 数据库新增作品收藏和轮次位置。V3–8 旧 BookLog 数据库先预检，兼容 V4–8 快照。便携归档格式仍为 BOOKLOG1。旧客户端无法打开 V9，升级前保留独立旧备份。未接触用户真实数据。

---

# V11 readiness / controller handoff (2026-12-24)

## Decision: isolated source candidate for controller review; NOT merge-ready

The user authorized B and continuing all remaining implementation, not remote CI, release/signing, production shell changes or an unapproved base. Both remote checks: integration/multi-app `17c6eaa2786b09fcf62d55198266b401e663dd28`; MODULE_CONTRACT.md 404; exact feat/book search empty. No remote write, branch, PR, git commit, or production package. This archive is not a formal baseline.

## V11 changes
- Database schema V8: source hold, preserved across restart, bounded log rotation, and snapshot/recovery. V7 and older supported snapshots migrate. Historical privacy diagnostics still retained at upgrade create conservative holds. A detected unsupported source visibility state retains all existing rows, suspends automatic access, discards conditional GET receipts, prevents import/digest publication until explicit local review. No invented per-book deletion semantics. Trusted direct store query/backup APIs remain available for local preservation; the BookLogRoot view gates normal presentation. This is not authentication, encryption, DRM or a guarantee that an older independently recovered archive reflects current upstream privacy. Previously cached OS widget values may remain until OS refresh; failed revoke is reported, not represented as success.
- Protected archive UI with logs, switch and new empty archive. Optional explicit acknowledgement only to inspect preserved local copy, revokes saved connection and digest first; cannot establish current upstream state. No old/stale acknowledgement release. Backup preview suppresses counts when hold exists. New archive has unique scope and keeps original untouched. Seven XCUITest source cases, unrun.
- Actual synthetic HTTPS loopback verified PROPFIND, Basic-auth GET/import, ETag 304, refused redirect, 401 and declared length limit. The initial TLS trial refused the untrusted self-signed certificate (runtime did not honor env bundle); no bypass. A subsequent trusted trial revealed redirect status categorization inconsistency, fixed in BoundedDAVTransport. Final passed 6 read-only requests; redirect destination never contacted. Temporary generated test CA was added only in the disposable execution container for that trial and its trust bundle was restored byte-for-byte in finally. No private source, credential or cert/key shipped. `Tools/verify_dav_loopback.py` can use a pretrusted synthetic test cert/key explicitly; it does not install trust, and untrusted/runtime failures must remain failures. Never change production trust or use production keys for this test.
- `Tools/verify_native.sh` checks Mac/Xcode 26, validates simulator UUID, copies to temp, runs core tests, generates local dev project and runs simulator XCTest (no signing/IPA/remote CI); refuses overwriting result directory. Linux preflight intentionally stops. Shell syntax checked; Xcode script execution itself unverified.

## Evidence
`Evidence/swift-test.log`: 87 executed, 0 failures, scale enabled, loopback test excluded from this run. `Evidence/dav-loopback.log`: 1 executed, 0 failures, actual loopback. Total 88 tested cases across two runs, no skipped cases in those selected final runs. `Evidence/reeden-check-redacted.log`: actual user-authorized file verified in memory; allowlisted rows/repeated import, stats, filters, shelves, graph, digest. No raw real counts/payload/backup in archive. `Evidence/ios-parse.log`: syntax only. Scale synthetic 160k rows: 8.547s initial, 0.487s queries, 1.354s repeat (Linux memory, not device SLA). Core Swift 6.2.1 Linux.

## Remaining gates and owners
| Gate | Owner | Acceptance |
| --- | --- | --- |
| Actual upstream synchronization | user + BookLog | Identify authorized Reeden provider/layout; test selected .red endpoint with updated snapshot; verify actual visibility/deletion and nonempty repeat-round samples separately. Do not equate selected backup GET with Reeden live cloud sync. No credentials in chat or repository. |
| Native build and behavior | BookLog + controller on Mac | Run `Tools/verify_native.sh --list`, then script with actual iOS simulator UUID and new evidence dir. Same source Apple SDK compile, all UI tests, native glass, dynamic type, split view/iPad, dark mode, file-provider/Keychain, real device. Inspect actual rendered views. |
| Shell contract & host extensions | controller | Publish exact approved SHA, ownership, descriptors/switch/lifecycle/backup and dependency contract; coordinate widget/App Group, AppIntents, optional BGTaskScheduler permissions and verify real refresh/lock state. No production permission values guessed. |
| Integration PR | controller + BookLog | Recheck branch ancestry/PRs/tags/CI triggers and worktree; from approved SHA create feat/book only if absent, copy owned paths only, keep DevHost @main out of production; review diff and local tests before authorized push; target integration/multi-app. Verify combined app switch, no cross-module state or database writes, old game data/Agent retained. No main merge/CI/release/signing without separate approval. |

No need for new speculative versions solely to wait for these gates. Use this source candidate as next review input. Do not announce “可以总合并” until verified gates pass.

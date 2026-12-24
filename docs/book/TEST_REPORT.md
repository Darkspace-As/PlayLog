# Test report

Environment: Linux x86_64, Swift 6.2.1, SQLite 3.46.1, Python 3.13.5. No Xcode. Synthetic fixtures only.

- `swift test`: 12 XCTest cases, 0 failures. Storage: duplicate x10, newer and downward correction, stale/conflict retention, rollback, account/zone/book separation, unknown vs zero, file reopen, invalid date/format, JSON roundtrip. DAV: read methods and conditional GET, unsafe path/ETag, endpoint rejection.
- `swift run booklog-demo`: first inserted/updated; second duplicate/duplicate; 5400 seconds; 2 raw events. No real user data.
- Python ZIP inventory smoke: two synthetic entries, one unsafe traversal warning; no extraction. PASS.

See Evidence logs. Swift Testing runner separately prints 0 tests; XCTest suite is the 12 actual tests. No iOS compile, simulator or device, actual WebDAV network, real reader parsing, performance, backup recovery, sync scheduling, integration or release tests. All remain pending. ZIP inventory is not a full security validator. No claims of production readiness.

## V2 actual data research (not new XCTest or production importer tests)
Executed local Python zipfile/json/collections inspection and aggregate checks on authorized sample, no archive extraction and no output of personal row content or credentials. Verified outer/inner ZIP recognition; unencrypted container entries; manifest version; selected JSON arrays; uniqueness of core source IDs and daily/hourly logical keys; core book references present; daily/hourly non-additivity; optional fields and unknown sentinel; matched book progress and single-book stats. One early probe assumed every book contained read_progress and raised KeyError; corrected probe using optional field access. This is a concrete requirement for decoder fixtures. Main UI aggregates matched at displayed precision, words and speed slightly differed; exact rounding/filter rules unresolved. No real full import, restore, cloud auth, real file decoding, Xcode or device test. Prior 12 XCTest result is historical prototype evidence, not rerun this planning round. Future tests: two snapshots, reimport x10, stale/downward correction, tombstones, unknown schema, missing fields, duplicate paths, ZIP bomb/path traversal, partial hourly coverage, cross-source overlap, book identity conflicts, backup restore, native performance/accessibility. Do not commit sample-derived values, real backups or screenshots.

## V3 executed verification

- Swift 6.2.1 Linux x86_64, `swift test -j 4`: 21 XCTest tests, 0 failures. Includes original 12 tests plus nine adapter/storage tests. Synthetic fixtures exercise ZIP validation, duplicate entries/IDs, orphan references, unsupported version, private flag rejection, metadata allowlist, repeat imports (10 repeats), daily vs hourly, updates/stale/equal/incomparable revisions, logical key collision, persistence, safe diagnostics, note/day queries.
- Real authorized sample: `swift run --skip-build booklog-reeden-check <private-local-backup>`: 12 allowlisted table types, in-memory SQLite import and repeated import verified, summary unchanged, zero new records on repetition. No personal aggregates, backup, database or raw data are included in distributed evidence.
- `swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/BookLogRoot.swift DevHost/BookLogDevApp.swift`: exit 0; syntax-only, NOT Apple framework typecheck/build/UI testing.
- Earlier first real attempt failed on differing timestamp formats; fixed and rerun. No encrypted ZIP, complete source delete, account switching, cross-source dedup, backup restore, WebDAV transport, actual app performance or native appearance acceptance yet. No remote CI.

## V4 final verification
- `BOOKLOG_SCALE=1 swift test -j 4`: 32 XCTest, 0 failures (including 11 additional tests: period/shelf/note/integrity, conditional sync, 304/resource rejection, conflict cursor, profiles/relations, additive enrichment, snapshot/staged recovery, foreign/corrupt rejection, v3 migration, conflict/log codes, scale). See Evidence/swift-test.log. Sync tests use injected mock HTTP responses, not a real TLS server. Transport compiles on Linux; native URLSession behavior pending.
- Synthetic staging performance: 10,000 books + 100,000 daily rows + 50,000 notes; 160,000 inserted, same batch repeated with 160,000 duplicates and zero inserted. Final in-memory run: 8.143s import, 0.483s combined query/integrity, 1.202s repeat, 10.084s total. Does not include ZIP parsing, filesystem latency or iOS UI. Scale is opt-in by env var.
- Real authorized `.red`: local memory-only repeat import, summaries equal, categories/profile queries and integrity passed. Redacted pass receipt only; no sample, real counts or payload in the archive.
- `swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/BookLogRoot.swift DevHost/BookLogDevApp.swift`: exit 0. No Xcode or iOS SDK typecheck, no simulator/device, no screenshot, no IPA; source UI may require fixes. No actual WebDAV server, source directory or background tests. No live database restore or checksum-backed backup. No remote CI.

## V5 final local evidence
Linux x86_64, Swift 6.2.1, no Xcode. `BOOKLOG_SCALE=1 swift test -j 4`: 43 XCTest cases, 0 failures, 0 skipped (including scale). The separate Swift Testing runner's 0-test line is not the XCTest count. New coverage: independent local work/edition identity, rounds/dated manual entries/idempotency, account isolation, invalid dates/day totals and closed round rejection, V3/V4 migration, source refresh preserving manual history, annual paired word/time speed, tag association deduplication, snapshot/manual/cover round-trip, V4 recovery compatibility, FK corruption rejection, wrong preview rejection, non-destructive activation/rollback, explicit HTTPS backup config and per-archive opt-in throttle. Cover test uses a structural synthetic marker-byte fixture; actual JPEG decode is not tested on Linux. Scale: synthetic 10,000 books / 100,000 daily rows / 50,000 notes, import 9.354s, query+integrity 0.452s, repeat 1.156s, total 11.241s; no duplicate inserts. Measures SQLite memory storage, not iPhone UI or full ZIP parsing.

`swift run -j 4 booklog-reeden-check <authorized sample>`: real .red import/repeat, summary parity, shelf/profile/integrity and V5 projection/annual month rollup passed; raw sample and private counts not distributed (PASS lines in Evidence). `swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/*.swift DevHost/BookLogDevApp.swift`: exit 0, syntax only. Native compile, iOS UI/gesture/visual, ImageIO, Security Keychain, iOS file provider and actual HTTPS/DAV not tested. Recovery validation is structural, not cryptographic authentication. No CI/IPA/signing/release. Contract 404 and feat/book absent, so no integration test or merge-ready claim.

## V6 final local evidence
Linux x86_64 Swift 6.2.1. `BOOKLOG_SCALE=1 swift test -j 4`: 54 XCTest tests, 0 failures, 0 skips (11 added over V5; separate Swift Testing runner reports 0 tests). Added correction/deletion within closed rounds and stale edits, day cap excluding original entry, local work/edition and source ownership, conflict keep/accept/replay/restore/stale/mismatched-account/logical collision, authorization cache namespace and old-config decode, personal note CRUD/search/restore, V5 snapshot migration and canceled import. V3/V4 migration tests adapted to synthesize older schemas by removing V6 tables too. Scale actual synthetic 10,000 books / 100,000 daily records / 50,000 notes: 8.208 s first import, 0.462 s queries/integrity, 1.270 s repeat, 10.187 s total; no added rows on repetition. Linux memory database, not iPhone performance.

`swift run -j 4 booklog-reeden-check <authorized .red>`: actual local sample repeat, source-work projection and annual rollup, profiles, shelves, integrity passed; only redacted PASS lines distributed. `swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/*.swift DevHost/BookLogDevApp.swift DevHost/UITests/*.swift`: exit 0. Xcode 26, Apple SDK typecheck, simulator and device not available. Two XCUITest source cases added and parsed, not executed. No real DAV, Keychain or file provider test; cancellation test is pre-canceled task, not arbitrary network interruption. Restore uses schema validation and safe isolated selection, not a cryptographic manifest. No remote CI, signing or release. See Evidence for actual final logs. Source may need Apple SDK fixes.

## V7 verification — 2026-12-24
Environment Linux x86_64, Swift 6.2.1, no Xcode/iOS SDK. `BOOKLOG_SCALE=1 swift test -j 4`: 62 executed, 0 skipped, 0 failures (includes 8 new cases). See Evidence/swift-test.log. New tests: filter consistency incl duplicated tag edges; option query/pagination/account isolation; smart shelf CRUD and stale edit; v6 migration and v7 restore; aggregate report excludes names/IDs; portable archive roundtrip + receipt exclusion; corrupted/truncated/trailing/bad magic rejection; privacy/deletion sync refusal preserves source totals and receipt. Scale 10,000 books / 100,000 daily / 50,000 notes; import 8.282s; queries+integrity 0.550s; repeat 1.257s, no new rows. Synthetic memory DB only, not iOS latency.

`swift run -j 4 booklog-reeden-check <authorized original .red>`: exit 0, real in-memory repeat/projection/annual rollup/new filtered daily/hourly and saved shelf validation PASS. See redacted marker log; no user sample/DB/counts exported. `swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/*.swift DevHost/BookLogDevApp.swift DevHost/UITests/*.swift`: exit 0. Does NOT typecheck SwiftUI or run UI tests. Third XCUITest case added for smart shelf and nested filter navigation; all three pending Xcode 26. Real server, actual Reeden cloud sync, Apple file provider, Keychain, Liquid Glass, native build/test and integration not verified. No remote CI invoked.

## V8 final verification (2026-12-24)
- Environment: Linux x86_64, Swift 6.2.1; no Xcode or Apple SDK. Full command `BOOKLOG_SCALE=1 swift test -j 4` returned success: 67 tests, 0 failures, 0 skipped. Five new tests cover character identity/account/book scope, unresolved endpoints, direction/self edges and bounded focus, layout completeness/fallback, poster nil/zero/manual separation, synthetic DevHost fixture/query. Prior import/restore/SQL/scale regressions pass.
- Synthetic 10,000 books / 100,000 daily / 50,000 notes: import 8.817s, queries+integrity 0.507s, repeat 1.629s, total 11.253s; repeat inserted zero. Memory SQLite benchmark, not iOS performance.
- `swift run -j 4 booklog-reeden-check <authorized backup>` successful: graph people/edge identities compared with allowlisted metadata across books, unresolved reference count reconciled, bounded focus verified; annual poster numeric model and repeat import/filtered metrics PASS. Real backup remains outside package; redacted markers only.
- `swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/*.swift DevHost/BookLogDevApp.swift DevHost/UITests/*.swift` succeeded. Syntax only. Five XCUITest source cases; two new seeded cases (character focus, annual poster/home preset). Neither these nor native ImageRenderer/ShareLink, liquid glass, navigation, file provider, Keychain, actual server or devices were executed.

## V9 — 2026-12-24 actual verification
Environment: Linux x86_64, Swift 6.2.1, no Apple SDK/Xcode. `BOOKLOG_SCALE=1 swift test -j 4`: 74 XCTest passed, 0 failures, 0 skips. Seven additions cover explicit consent/revoke/channel isolation, day/timezone/DST/clock rollback expiry, invalid version/oversize/symlink/tampered value rejection, suspend, source daily/manual zone/account isolation and data minimization, missing vs zero, archive switch and backup consent exclusion. Synthetic scale: 10,000 books, 100,000 daily records, 50,000 notes; import 8.866s, queries/integrity 0.460s, repeat 1.289s, no added duplicates. Not iPhone benchmark.

Real sample via `booklog-reeden-check`: PASS, independent latest seven populated source dates' summary totals and distinct positive-reading books; source/manual kept separate. Prior V5/V7/V8 checks also PASS. Only aggregate PASS markers retained. `swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/*.swift DevHost/BookLogDevApp.swift DevHost/DevReadingShortcuts.swift DevHost/WidgetPrototype/*.swift DevHost/UITests/*.swift`: PASS (parse, not typecheck). Six UI test sources unrun, including isolated consent/revoke case. Native compile, actual file protection/backup exclusion, App Intents metadata/discovery, device authentication, WidgetKit refresh/redaction and real WebDAV not executed; no remote CI. Evidence/swift-test.log, Evidence/reeden-check-redacted.log, Evidence/ios-parse.log.


## V9 final reviewed checkpoint
Final reviewed rerun: `BOOKLOG_SCALE=1 swift test --skip-build -j 4` after successful build, 75 XCTest, 0 failures, 0 skips (16.485s). Includes strict unexpected-field rejection and re-enable clearing. Initial full run interrupted by time limit; not counted as passing. Scale 10k books/100k daily/50k notes: import 13.151s, query/integrity 0.473s, repeat 1.349s; no duplicates. Real-file checker on reviewed binary PASS, iOS syntax parse PASS; no Apple SDK typecheck. Six UI source cases unrun.

## V10 actual test report
Environment: Swift 6.2.1, Linux x86_64, no Xcode/Apple SDK. `BOOKLOG_SCALE=1 swift test -j 4`: 83 executed, zero failures (8 new XCTest cases; final full run). Synthetic scale test 10,000 books / 100,000 reading rows / 50,000 notes passed. Directory tests: direct same-origin children only, traversal/encoded separator/foreign origin/query rejection, collection and failed propstat exclusion, XML namespace/DTD/malformed/nested scalar/size rejection, conflicting duplicate detection, authenticated one-request discovery, no PUT or infinite-depth requests. Connection scope: same endpoint/path/account/password retains, changed inputs isolate. Local files: chunked exact length read, oversize/known symlink/directory/nonfile rejection. `swift run -j 4 booklog-reeden-check <authorized backup>`: actual in-memory repeat import, statistics, shelves, profiles, graph, digest PASS. Redacted markers only. `swiftc -frontend -parse -target arm64-apple-ios17.0 ...`: syntax PASS, not SDK compile. No live server, real native UI/Keychain/file provider/widget/intent, no host integration. No tests claimed for these.


## V11 — current checkpoint
V11 final regression BOOKLOG_SCALE=1 swift test --skip-build -j 4 --skip LiveDAVLoopbackTests: 87 executed / 0 failures. Separate actual TLS loopback: 1 executed / 0 failures, six read-only requests. Initial untrusted failure and intermediate 302 classification failure were diagnosed and not counted as passes; disposable trust bundle restored. Actual backup in-memory check passed, only redacted PASS markers shipped. iOS syntax check passed, seven native UI cases unrun. Native script Linux preflight blocked as intended. See FINAL_READINESS.md.

## V12 · 2026-12-24 · cfbae821b948b5d705f7f3cc6148bbc60d2452b0

Swift 6.1.2，Linux x86_64，SQLite 及 zlib 开发库，工作目录 `ios/Modules/BookLog`。只使用合成数据。

```sh
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/booksagent -j 4 --skip LiveDAVLoopbackTests
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/*.swift Sources/BookLogCore/*.swift DevHost/*.swift DevHost/UITests/*.swift
git diff --check origin/feat/book-prototype..HEAD
```

- 首项实际执行 95 项 XCTest，0 失败。独立真实 HTTPS 回环需要受信任的临时合成证书，因此不计在 95 项中，单独由总控执行。此次未测试真实 Reeden 或私人数据库。
- 16 万行合成规模回归包含 1 万本书、10 万条日记录、5 万条笔记。最终一次导入 6.898 秒，查询和完整性检查 0.384 秒，重复导入 0.996 秒。这是 Linux 测量，不能推断手机性能。
- 新增核心用例覆盖同号错库拒绝与文件字节保持、未知触发器、符号链接、活跃 WAL 重开、EPUB 解析及回滚、手工和来源月报隔离、闰日、重读位置、旧编辑冲突、收藏和旧快照恢复。
- iOS 目标 Swift 解析及 Git 空白检查通过。无 Xcode、模拟器或真机，未运行 9 项 DevHost UI 测试、Apple SDK 类型检查、原生导航、玻璃效果、Keychain 或文件提供器。Mac 上继续使用 Tools/verify_native.sh。

## V12.1 · 2026-12-24 · 在线书目检索

功能提交 `8702e8c806b8ca5765238ac595a333929188a2d2` 在 ios/Modules/BookLog 运行下列命令。

```sh
swift test --filter OpenLibraryTests --scratch-path /tmp/booksagent -j 4
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/booksagent -j 4 --skip LiveDAVLoopbackTests
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/*.swift Sources/BookLogCore/*.swift DevHost/*.swift DevHost/UITests/*.swift
```

定向 3/3，完整 98/98（含定向及 16 万行规模），零失败。合成测试覆盖 URL 编码、无凭据、ISBN 校验、未知字段、版本匹配、重复、超大与异常响应、取消写入前无副作用、HTTP 429 与重定向失败。公开 GET 两次仅有意验证服务响应结构。Swift 语法通过。独立 TLS 不计入上述数量。未进行 Xcode 编译或真实 iOS 交互。

## V12.2 · 2026-12-24 · 授权同步、阅读历史与多窗口

代码 `95d941c7df028aa7f7fe48e9b062ee12dbc12692`。Windows 上的临时 Linux x86_64 环境，Swift 6.1.2。仅使用合成数据。从 `ios/Modules/BookLog` 执行。

```sh
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/*.swift Sources/BookLogCore/*.swift DevHost/*.swift DevHost/UITests/*.swift
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/books2 -j 3 --skip LiveDAVLoopbackTests
git diff --check 0580fc1..HEAD
```

- iOS 源码语法解析通过，Linux XCTest 114 项通过，0 失败。规模用例覆盖 10,000 本书、100,000 条日记录和 50,000 条笔记，导入、查询、完整性及重复导入合计 6.894 秒。此数据只反映本次环境。
- 新增无活动库的快照检查及外库拒绝、脱敏诊断、条件请求重试、保护状态变更、过期及笔记冲突、手工历史与书签、同档案双窗口切换及撤权、取消和限流。
- 此命令明确排除独立 HTTPS 回环，由总控在隔离环境单独执行并记录。没有访问私人书库、真实 DAV 账号或未经授权的来源。DevHost 10 个 UI 测试已写入源码，未在 Xcode 或模拟器执行。iOS SDK 类型检查、Keychain、锁屏与系统快捷指令、实际 iPad 多窗口联动、视觉验收仍待完成。

## V12.3 · 2026-12-24 · 阅读日历、重读与档案保护

最后源码 `0d3bda6fe0fe7add244673cccc972e061fd0f197`，临时 Linux x86_64 环境，Swift 6.1.2，合成数据。以下命令从 `ios/Modules/BookLog` 执行。

```sh
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/*.swift Sources/BookLogCore/*.swift DevHost/*.swift DevHost/UITests/*.swift
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/books3 -j 3 --skip LiveDAVLoopbackTests
for i in {1..20}; do
  /tmp/books3/debug/BookLogPackageTests.xctest BookLogCoreTests.ArchiveProtectionTests/testConcurrentRestoreFromSameArchiveHasOneWinnerAndNoOrphanCopy || exit 1
done
git diff --check 12a3760..HEAD
```

- iOS 源码语法解析及 Git 差异检查通过。Linux XCTest **127 项通过，0 失败**。最终规模测试导入 10,000 本书、100,000 条日记录和 50,000 条笔记，完整流程 8.498 秒，仅反映本次测试环境。
- 新增 13 项核心用例，包含 6 项档案保护、3 项版本冲突及 4 项日历与轮次。额外独立执行并发恢复 20 次，每次均只有一份恢复选择生效，原库未改变，没有遗留失败一方的恢复副本。额外次数不计入 127。
- DevHost 13 个 UI 用例中新增日历进入当日补录、重新打开最近轮次、临时分享取消清理。仅在明确测试启动参数下使用合成档案。未执行 Xcode 构建、原生 UI 用例、模拟器截图、设备锁屏、真实 WebDAV、文件提供器和系统分享。独立 HTTPS 回环交由总控隔离执行，未计入本次模块指令。

## V12.3.1 · 2026-12-24 · Reeden 本地检查器

源码 `c7fc77e3e26027668b850d22384ee087fa50a254`。基于 `c6904c722d767073b087a7c3f75fc1ac48fc1171` 复现合成包首次写入 5 条、重复 5 条后退出码 1。原检查要求至少有一个分类，样例合法地省略了可选分类表。修复后同一输入退出码 0，所有后续检查均实际执行。

在模块目录使用 Swift 6.1.2 与 Linux x86_64 执行以下命令。

```sh
swift build --scratch-path /tmp/books3 -j 3 --product booklog-reeden-check
/tmp/books3/debug/booklog-reeden-check DevHost/Fixtures/synthetic-ui.red
python3 -B Tools/verify_reeden_check.py /tmp/books3/debug/booklog-reeden-check
swift run --scratch-path /tmp/books3 -j 3 booklog-demo
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/*.swift Sources/BookLogCore/*.swift DevHost/*.swift DevHost/UITests/*.swift
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/books3 -j 3 --skip LiveDAVLoopbackTests
```

- 合成 CLI 13 项通过，5 个有效样例和 8 个拒绝样例。包含缺省分类、空表、空分类、507 本书分页、三年日/小时与闰日记录。缺表、重复 ID、孤立日记录、缺失分类 ID、私密书籍、已删除书籍、非法闰日和损坏文件均拒绝。输出未发现合成私有标记或临时文件路径。
- Demo 汇总 5,400 秒和 2 个原始事件。iOS 语法解析通过。XCTest 127 项通过，规模流程 8.837 秒。CLI 样例不计入 XCTest。未读取真实备份。独立 HTTPS 回环由总控另行记录，原生 SDK 与设备验证仍待执行。

## V12.4 · 2026-12-24 · 授权前台检查与备份核对

源码 `a951681bbdd7b43258e2fa9dfae86badcf2804a1`。下列命令在模块目录执行，临时 Linux x86_64、Swift 6.1.2、系统 SQLite、合成数据。

```sh
swift build --scratch-path /tmp/books4 -j 3 --product booklog-reeden-check
/tmp/books4/debug/booklog-reeden-check DevHost/Fixtures/synthetic-ui.red
python3 -B Tools/verify_reeden_check.py /tmp/books4/debug/booklog-reeden-check
swift run --scratch-path /tmp/books4 -j 3 booklog-demo
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/*.swift Sources/BookLogCore/*.swift DevHost/*.swift DevHost/UITests/*.swift
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/books4 -j 3 --skip LiveDAVLoopbackTests
for i in {1..20}; do
  for name in BookArchiveSessionTests/testHostPauseCancelsOnlyAutomaticOwnerAndLeavesManualChecksAlone ReedenTests/testDownloadProgressAndForcedCancellationBeforeCommit ReedenTests/testLateResponseCannotOverrideAnInterveningChangeOrAcknowledgement; do
    /tmp/books4/debug/BookLogPackageTests.xctest BookLogCoreTests.$name || exit 1
  done
done
git diff --check e21e345..HEAD
```

- Linux XCTest 137 项通过，0 失败。本轮新增 10 项，覆盖旧连接默认权限、宿主暂停、手动不受影响、预览跨账号或跨连接失效、写入前取消、不同书库、同编号不同 ISBN、服务器 200 和 304 迟到、手工全量读取、回执键脱敏。上方三种取消与并发场景额外各执行 20 次，60 次均只执行一个指定测试且无失败。
- 合成规模 10,000 本书、100,000 条日记录、50,000 条笔记。最后一次总体 7.777 秒，仅作该环境记录。CLI 的原始 UI 样例首次导入 5 条、重复 5 条。13 个独立 CLI 样例全部通过，其中 5 份成功、8 份按预期拒绝。Demo 汇总 5,400 秒和 2 个原始事件。
- Swift iOS 17 源码解析和 Git 差异检查通过。Linux 不能执行 iOS SDK 类型检查。DevHost 新增宿主暂停下本地导入入口及诊断导航检查，合计 14 个原生用例未执行。Apple CryptoKit、Keychain、设备锁屏与真实 WebDAV 授权均未实测。HTTPS 回环单独交总控运行，未计入这里的数字。

## V12.5 · 2026-12-24 · 独立授权的后台读取

源码 `b7783ff4996ca69d1b2f3d97ff43ac0e3dfdfcf2`。临时 Linux x86_64、Swift 6.1.2，使用合成数据。在 `ios/Modules/BookLog` 执行。首次检查时 Swift 动态库尚未完成部署，等待后重新解析通过。系统开发包尚未装好时先使用总控已验证的 /usr/local SQLite 头文件和库。等待 /usr/include/sqlite3.h 的独立预检在超时后退出，后续系统开发包与 Python 亦已就绪。下方实际测试将全部 SwiftPM 产物置于模块专用临时目录。

```sh
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/*.swift Sources/BookLogCore/*.swift DevHost/*.swift DevHost/UITests/*.swift Tests/BookLogCoreTests/*.swift
swift test --scratch-path /tmp/books5/early -j 3 -Xcc -I/usr/local/include -Xlinker -L/usr/local/lib --filter ReedenTests.testBackground
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/books5/early -j 3 -Xcc -I/usr/local/include -Xlinker -L/usr/local/lib --skip LiveDAVLoopbackTests
/tmp/books5/early/debug/booklog-reeden-check DevHost/Fixtures/synthetic-ui.red
/tmp/books5/early/debug/booklog-demo
python3 -B Tools/verify_reeden_check.py /tmp/books5/early/debug/booklog-reeden-check
for i in {1..20}; do
  for name in testBackgroundTimeoutHostAndConsentCancellationProtectImport testBackgroundRollbackAtCommitForImportAnd304 testBackgroundRevokedThenReauthorizedCannotCommitLateResponse; do
    /tmp/books5/early/debug/BookLogPackageTests.xctest BookLogCoreTests.ReedenTests/$name || exit 1
  done
done
git diff --check 30b958c..HEAD
```

- Linux XCTest 150 项全部通过，包含新增 13 项后台专项。模拟前台任务争用、独立授权、同范围重复授予、读取期间锁定、重新授权、选择切换、提交前取消、200 与 304 回执、503 不重试、50,001 行预算、旧记录与同修订冲突、私密来源及摘要保护。另对超时与取消、事务回滚、撤权重授三项分别执行 20 次，指定用例 60 次全部通过。未连接用户账号。
- 常规规模流程含 10,000 本书、100,000 条日记录和 50,000 条笔记，总计 9.632 秒。该数字仅代表本环境，前台沿用原有容量。原始 CLI 合成备份首次写入和重复均 5 条，13 份离线样本按预期成功 5 份、拒绝 8 份。Demo 汇总 5,400 秒、原始事件 2 条。
- iOS 17 语法解析和 Git 差异检查通过。DevHost 新增后台授权帮助与默认无外部连接场景，合计 15 个原生用例未执行。Apple SDK 类型检查、设备 Keychain、锁屏及系统任务到期、真实网络与账户仍待验。HTTPS 回环另由总控执行，未计入模块数字。

## V12.6 · 2026-12-24 · 设备间文件同步与恢复

源码 `dbc77252e844c0c0f688be1fb5d4b4851f9d028a`。临时 Linux x86_64、Swift 6.1.2、SQLite 和系统 OpenSSL 3。测试只使用合成记录。下列命令从 `ios/Modules/BookLog` 执行。

```sh
swift build --scratch-path /tmp/books6 -j 3 --product booklog-reeden-check
/tmp/books6/debug/booklog-reeden-check DevHost/Fixtures/synthetic-ui.red
python3 -B Tools/verify_reeden_check.py /tmp/books6/debug/booklog-reeden-check
swift run --scratch-path /tmp/books6 -j 3 booklog-demo
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/*.swift Sources/BookLogCore/*.swift DevHost/*.swift DevHost/UITests/*.swift Tests/BookLogCoreTests/*.swift
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/books6 -j 3 --skip LiveDAVLoopbackTests
for i in {1..10}; do
  for name in testIndependentProcessReopensPeerAndReturnsOnlyChanges testInvalidDayAggregateRollsBackEveryWriteAndRecoveryCopy testLostFileCanBeSavedAgainWithoutAdvancingOrRecoveringDeletedText; do
    /tmp/books6/debug/BookLogPackageTests.xctest BookLogCoreTests.BookExchangeTests/$name || exit 1
  done
done
git diff --check 714adac..HEAD
```

- Linux XCTest 164 项通过，0 失败。新增设备间同步专项 14 项，其中 1 项仅在 Linux 启动独立子进程。该用例让对端分别在两个新进程中打开自己的合成数据库，通过磁盘上的同步文件完成 4 轮交接，首次接收后回传一项新增，末轮回传零项。
- 覆盖双向更新、双份笔记、逐条确认删除、保留本机后回传、来源与其他账号排除、不同配对、轮次和重放保护、替换数据库、指纹一致性、断开、损坏文件、无效引用、每日总量回滚、并行重读、隐私保护、回执剔除和恢复前一份档案。再次验证已发文件可原样补存，内容变化后拒绝补存旧版本。本轮对进程往返、超限回滚和补存分别额外执行 10 次，30 次全部通过。
- CLI 合成样例 13 项通过，5 个成功和 8 个预期拒绝。原始样例 5 行写入、5 行重复。Demo 汇总 5,400 秒。常规规模测试导入 10,000 本书、100,000 条日记录和 50,000 条笔记，总流程 9.634 秒。规模数字不代表同步文件容量或真机性能。
- iOS 17 源码语法解析通过。DevHost 共 16 个原生用例，其中新增取消创建首个同步文件后仍未配对。未执行 Xcode 编译、原生界面、锁屏、文件提供器、低磁盘、两台真实设备、真实 WebDAV 及系统后台任务验证。HTTPS 回环单独交总控执行，未计入上述数字。

## V12.6.1 · 2026-12-24 · 同步文件的可选密码保护

验证 `55367fdc305e8ca2df8e7848834d05350748c414`，目录 `ios/Modules/BookLog`，Swift 6.1.2、Linux x86_64、合成数据。

```sh
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogCore/*.swift Sources/BookLogUI/*.swift DevHost/*.swift DevHost/UITests/*.swift Tests/BookLogCoreTests/*.swift Tests/BookLogUITests/*.swift
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/books6 -j 3 --skip LiveDAVLoopbackTests
python3 -B Tools/verify_reeden_check.py /tmp/books6/debug/booklog-reeden-check
for i in {1..15}; do
  /tmp/books6/debug/BookLogPackageTests.xctest BookLogUITests.ExchangeProtectionTests/testCancelledDetachedOperationDiscardsLateOutput || exit 1
done
swiftc -typecheck -swift-version 6 -I /tmp/books6/debug/Modules -Xcc -fmodule-map-file=Sources/BookLogSQLite/module.modulemap -Xcc -fmodule-map-file=Sources/CZlib/module.modulemap Sources/BookLogUI/BookLogExchangeProtection.swift
```

- 170 项 XCTest 通过，0 失败。新增 6 项覆盖密码边界与 NFC 确认、拒绝未保护或超限输出、输入与解锁后容量、取消后晚返回、两端失败重试和预览不推进游标、档案变更使草稿失效。取消用例额外 15 次均通过。
- 合成规模流程 10,000 本书、100,000 条日记录、50,000 条笔记共 11.757 秒。离线 CLI 13 项通过，5 项合法、8 项预期拒绝。未访问私人服务。HTTPS 回环交总控另验。
- iOS 语法解析通过。Linux Swift 6 严格类型检查仅验证保护适配器非 SwiftUI 部分。合成测试用固定字节回调验证调用和保护边界，真实加密算法、用途隔离及宿主注入需由总控单独验证。未运行 Xcode 构建、原生 UI、锁屏、文件提供器、真机跨端和后台调度验收。

## V12.7 · 2026-12-24 · 已配对自建书库的自动增量交换

源码 `d9da5fc27c16a1819f6e5036fd001bebf66eec2a`，工作目录 `ios/Modules/BookLog`，Swift 6.1.2、Linux x86_64，全部使用合成档案。没有访问真实账号。

```sh
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogCore/*.swift Sources/BookLogUI/*.swift DevHost/*.swift DevHost/UITests/*.swift Tests/BookLogCoreTests/*.swift Tests/BookLogUITests/*.swift
swift test --scratch-path /tmp/r7books -j 3 --filter BookCloudTests
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r7books -j 3 --skip LiveDAVLoopbackTests
python3 -B Tools/verify_reeden_check.py /tmp/r7books/debug/booklog-reeden-check
swiftc -typecheck -swift-version 6 -I /tmp/r7books/debug/Modules -Xcc -fmodule-map-file=Sources/BookLogSQLite/module.modulemap -Xcc -fmodule-map-file=Sources/CZlib/module.modulemap Sources/BookLogUI/BookLogCloud.swift
for i in {1..4}; do
  /tmp/r7books/debug/BookLogPackageTests.xctest BookLogUITests.BookCloudTests || exit 1
done
git diff --check 684b285..HEAD
```

- 183 项 XCTest，0 失败。云同步新增 13 项双端回归，额外 4 轮共 52 项均通过。独立签收及状态保存在双方各自的临时 SQLite 文件中。每次适配器调用重新打开现有档案。
- 覆盖缺失档案、未配对、只有首轮、绑定错配、双向增量和空包、丢失 PUT、重复读回、前驱被替换、待发笔记被删除、并行笔记手动保留两份、双方删除、提交前撤权、合并后回复前取消、重新配对、切换档案、隐私保护、重新授权及授权摘要失效。
- CLI 13 项通过，5 项合法、8 项拒绝。规模回归导入 10,000 本书、100,000 条日记录、50,000 条笔记，含检查与重复导入共 21.194 秒，当时有并行测试。该值不代表真机性能或网络速度。
- iOS 语法解析通过，Swift 6 严格类型检查仅覆盖 BookLogCloud 的 Linux 可用分支。增加独立宿主不出现云入口的原生用例，17 项原生界面用例均未运行。无 Apple SDK 类型检查、后台真机、文件服务和长期存储实测。HTTPS 回环、真实加密和云端条件写由总控单独验证。

## V12.7.1 · 2026-12-24 · 自动合并前的本机空间检查

验证 `7722b5e39ba27b7fb961eaf55dbf6562c8ab5db4`，在 `ios/Modules/BookLog` 使用 Swift 6.1.2 的 Linux 测试宿主。

```sh
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogCore/*.swift Sources/BookLogUI/*.swift DevHost/*.swift DevHost/UITests/*.swift Tests/BookLogCoreTests/*.swift Tests/BookLogUITests/*.swift
swift test --scratch-path /tmp/r7books -j 3 --filter BookCloudTests
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r7books -j 3 --skip LiveDAVLoopbackTests
python3 -B Tools/verify_reeden_check.py /tmp/r7books/debug/booklog-reeden-check
python3 -B Tools/verify_privacy_resources.py /tmp/r7books/debug
```

- 186 项 XCTest，0 失败。16 项云同步专项单独运行通过。新增三项覆盖可用空间不足和无法读取容量、增量与库页预算，以及连续 9 个空轮次及其逐次重发和读回。两端均无新增恢复副本。空间不足或无法核验时，原摘要、轮次、业务数据和副本清单均未变化，恢复容量后同一文件重试成功并记录 1 份副本。
- 13 项 CLI 通过。万本合成档案、十万条日记录及五万条笔记规模回归总流程 8.684 秒。没有充满真实磁盘，容量异常由测试输入提供。
- 两个 SwiftPM 输出中的隐私清单与源码逐字节相同，理由列表匹配。另用合成目录分别模拟文件被修改和缺失，验证脚本均拒绝。iOS 语法解析通过，Xcode 编译、归档与隐私报告、系统存储竞争和原生 UI 尚未验证。HTTPS 与云调度仍交总控验证。

## V12.8 · 2026-12-24 · 独立备份保护、重读核对与授权复查

覆盖 `6afb076454fc77578bc0a014aac502a39ab56409`。Swift 6.1.2，Linux x86_64，目录 `ios/Modules/BookLog`。只使用临时合成档案和注入的响应。

```sh
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogCore/*.swift Sources/BookLogUI/*.swift DevHost/*.swift DevHost/UITests/*.swift Tests/BookLogCoreTests/*.swift Tests/BookLogUITests/*.swift
swift test --scratch-path /tmp/r8books -j 3 --filter ProtectedBackupTests
swift test --scratch-path /tmp/r8books -j 3 --filter BookExchangeTests
swift test --scratch-path /tmp/r8books -j 3 --filter ReedenTests
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r8books -j 3 --skip LiveDAVLoopbackTests
python3 -B Tools/verify_reeden_check.py /tmp/r8books/debug/booklog-reeden-check
python3 -B Tools/verify_privacy_resources.py /tmp/r8books/debug
git diff --check 2299b7f..HEAD
```

- 196 项 XCTest，0 失败。定向运行包含 4 项受保护备份、16 项文件交换和 58 项 Reeden 用例。全套含 17 项云收发用例。13 项 CLI 通过，两份 SwiftPM 隐私资源与源文件一致。
- 错误密码、用途错误、损坏与超限输入不会激活新档案。通过固定回调测试封装边界，用真实合成 BOOKLOG1 数据走恢复校验与独立启用，验证原档案保留、回执不继承、其他账号隐私保护与过期分享拒绝。模块没有自行实现密码算法。
- 同一轮次两端分别登记 110 秒和 220 秒，人工核对日期和书签后两端均为 330 秒，合并前副本仍保留 110 秒。覆盖同日重复风险、起始日不一致、过期核对、云端冻结和重新授权后往返。
- 旧版连接手动读取通过，未建立档案绑定不发自动请求。前台重试前撤权、写入过程撤权、后台 200 与 304 提交前授权变化均未推进原有内容。合成规模导入 10,000 本书、100,000 条日记录和 50,000 条笔记，含查询、检查及重复导入共 18.634 秒。
- iOS 语法解析通过。Apple SDK 类型检查、系统钥匙串、原生界面、真实系统分享、锁屏和大型档案压力未验。宿主负责实际外层加密和 HTTPS 回环，不计入本报告。

## V12.9 · 2026-12-24 · 大书库增量、旧配对保护与恢复空间

覆盖 `79a5f7688b02a50799a0f0a5ef7620988c756fdf`，Linux x86_64、Swift 6.1.2、SwiftPM Debug，运行目录 `ios/Modules/BookLog`。仅使用临时合成数据、模拟请求与注入的容量结果。

```sh
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogCore/*.swift Sources/BookLogUI/*.swift DevHost/*.swift DevHost/UITests/*.swift Tests/BookLogCoreTests/*.swift Tests/BookLogUITests/*.swift
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r9books -j 3 --filter BookCloudTests
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r9books -j 3 --filter ReedenTests
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r9books -j 3 --filter ArchiveProtectionTests --filter BookExchangeTests --filter ProtectedBackupTests
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r9books -j 3 --skip LiveDAVLoopbackTests
python3 -B Tools/verify_reeden_check.py /tmp/r9books/debug/booklog-reeden-check
python3 -B Tools/verify_privacy_resources.py /tmp/r9books/debug
git diff --check 1dd26f7..HEAD
```

- 207 项 XCTest，0 失败，耗时 26.343 秒。CLI 通过 13 项，含 5 份有效样本、8 份正确拒绝样本。两份隐私清单与 SwiftPM 资源一致，iOS 语法解析和差异检查通过。
- 云收发最终 22 项，覆盖断开失败不通知、成功后只通知一次、旧首轮文件和隐私异常后重放拒绝、空回合遇本地删除、跨批次变更及无副本增长。Reeden 61 项，覆盖自动前后台蜂窝限制、手动独立访问、进行中撤权与网络策略变化。
- 恢复、双向文件和保护备份定向 29 项，覆盖导出、解锁暂存、切换前容量不足、符号链接跳过、历史副本和原档案保留、空间恢复后沿用相同手工预览。合成规模导入 10,000 本书、100,000 条日记录和 50,000 条笔记，含查询、完整性检查及重复导入共 7.712 秒。

### 双端规模观测

同一台 WSL 环境，`testLargePairingAndNoChangeRoundTrips`，初始 3,000 本自建作品和 3,000 条笔记，两个独立 SQLite 档案。表内为单次实测秒数，非设备延迟承诺。最后一列的系统负载和缓存可能不同。读回自己的封包耗时未呈稳定改善。

| 操作 | 优化前定向 750d3e1 | 优化后定向 fee394e | 完整回归 79a5f76 |
| --- | ---: | ---: | ---: |
| 初配 | 3.501 | 1.477 | 1.189 |
| 预留 | 0.686 | 0.302 | 0.235 |
| 重试及上传前验证 | 1.153 | 0.075 | 0.064 |
| 读回自己的封包 | 0.036 | 0.042 | 0.035 |
| 空回合收发 | 1.876 | 0.270 | 0.232 |
| 单条修改及上传前验证 | 2.460 | 0.384 | 0.261 |
| 对端应用及回复 | 1.907 | 0.619 | 0.399 |

未在此处执行 `LiveDAVLoopbackTests`，由宿主统一安排。外层加密、Apple SDK 类型检查、18 项 DevHost XCUITest、系统后台与锁屏、Keychain、真实蜂窝切换、大文件内存和空间压力、真机双端尚须独立验收。

## V12.10 · 2026-12-24 · 长笔记分轮、保存中断恢复与 Reeden 拒绝访问保护

覆盖 `d51d6bc8e17bcd449df32890b58265cf3f90e840`，Swift 6.1.2 Linux x86_64，工作目录 `ios/Modules/BookLog`。临时合成数据与模拟传输，不联系第三方账号。

```sh
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogCore/*.swift Sources/BookLogUI/*.swift DevHost/*.swift DevHost/UITests/*.swift Tests/BookLogCoreTests/*.swift Tests/BookLogUITests/*.swift
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r10books -j 3 --filter BookExchangeTests --filter BookCloudTests
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r10books -j 3 --filter BookCloudTests/testLargeNotes --filter BookCloudTests/testEscapedNotes
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r10books -j 3 --filter BookCloudTests/testInterrupted --filter BookCloudTests/testPendingSave --filter BookCloudTests/testForegroundSuccessful
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r10books -j 3 --filter ReedenTests
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r10books -j 3 --skip LiveDAVLoopbackTests
python3 -B Tools/verify_reeden_check.py /tmp/r10books/debug/booklog-reeden-check
python3 -B Tools/verify_privacy_resources.py /tmp/r10books/debug
git diff --check a9b8363..HEAD
```

- 全量离线 217 项，0 失败，共 56.618 秒。CLI 13 项通过，两份 SwiftPM 隐私资源一致，iOS 语法解析与差异检查通过。10,000 本书、100,000 条日记录、50,000 条笔记合成导入、查询、完整性检查和重复导入耗时 8.520 秒。
- 首次专项使用 265 条各 128 KiB 的合成笔记，等待时修改一条、删除一条。三次传输原文分别为 16,670,450、16,670,622、1,181,541 字节，接收端最终 264 条，首轮补存一致。仅三次实际接受新内容产生副本。另有 JSON 转义膨胀、云端删除冻结及本机 50,000 行边界测试。全套回归同用例耗时 22.364 秒，三包分别为 16,670,449、16,670,620、1,181,542 字节。每次按新生成的随机标识排序，分组后标题字节数可能略有不同。各时间为 Debug 单次观测。
- 保存中断专项 4 项通过。外层测试字节为合成替身，用来验证原外层和明文均需一致。真实加密及 HTTPS 回环由宿主测试。Reeden 64 项通过，覆盖后台 401、前台 403、错误及正确 304、撤权重授和临时 503。
- 新增第 19 项 DevHost 原生界面测试，仅完成语法检查。Apple SDK、系统分享、真实锁屏后台、蜂窝切换、低内存和真实授权仍待验收。

## V12.11 · 2026-12-24 · 大书库分轮、双机核对与冲突筛选

覆盖 `2575724cae616557f7a6cfd818c1f6f99f8d9ef5`。Swift 6.1.2 Linux x86_64，SwiftPM Debug，工作目录 `ios/Modules/BookLog`。仅操作临时合成数据。

```sh
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogCore/*.swift Sources/BookLogUI/*.swift DevHost/*.swift DevHost/UITests/*.swift Tests/BookLogCoreTests/*.swift Tests/BookLogUITests/*.swift
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r11books -j 3 --filter BookExchangeTests --filter BookCloudTests/testLargePairing --filter BookCloudTests/testPending --filter BookCloudTests/testEscapedNotes
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r11books -j 3 --filter BookCloudTests/testStructuralBatch
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r11books -j 3 --filter BookCloudTests/testManualReceipt --filter BookCloudTests/testOlderManual --filter BookCloudTests/testVerifyingAnOutgoing --filter BookCloudTests/testMailbox --filter BookCloudTests/testInterrupted
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r11books -j 3 --filter BookExchangeTests/testReviewFilters --filter BookExchangeTests/testBatchLimits
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r11books -j 3 --filter BookExchangeTests/testTwoValidLibraries --filter BookExchangeTests/testBatchLimits
BOOKLOG_SCALE=1 swift test --scratch-path /tmp/r11books -j 3 --skip LiveDAVLoopbackTests
python3 -B Tools/verify_reeden_check.py /tmp/r11books/debug/booklog-reeden-check
python3 -B Tools/verify_privacy_resources.py /tmp/r11books/debug
git diff --check 092a769..HEAD
```

- 最终离线 XCTest 共 224 项，0 失败，耗时 139.438 秒。13 项 CLI、两份 SwiftPM 隐私资源、iOS 语法与差异检查通过。10,000 本书、100,000 条日记录和 50,000 条笔记合成规模导入、查询、完整性及重导耗时 7.064 秒。
- 双端 4,200 本自建作品、4,200 个版本、两轮阅读及手工时长、位置、收藏和笔记。三次传递原文为 16,777,027、16,776,263、1,669,361 字节。首轮保存被打断后重开数据库并复验，第二轮修改待发版本并验证重发字节未变，最终两端收敛，重读时长为 120 秒。单独运行 30.002 秒，完整回归内 46.515 秒。长笔记 265 条双端用例共 48.815 秒。时间仅为本环境单次观测，完整回归中包含多次往返、复验和副本创建。
- 15,500 个长标识和 4,500 项新增的纯预算用例本轮选择 684 项，延后 3,816 项，编码后回执 16,406,759 字节。两份合成数据库中，甲端 3,000 本作品，乙端 157 个版本和 15,700 条长标识记录，各自能生成合法文件。合并将耗尽未来回执空间，确认拒绝后乙端时长仍为 15,700 秒，无新配对或恢复副本。
- 文件方向核对拒绝换序和篡改，已删除笔记仅提示过期，不复现旧内容。手工文件不标记云端读回。筛选、分页和隐藏决定不会改变整轮确认总数，已与实际写入结果对照。
- 本模块不执行宿主统一负责的 HTTPS 回环。未运行 Apple SDK 类型检查、20 项 DevHost 原生界面用例、真实后台限时、文件供应商或设备压力测试。

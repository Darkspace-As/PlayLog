# Development log

## 2026-12-24 / BOOK-B00-B01
User authorized B. Read-only GitHub checks found integration HEAD 3529fbe899ba8052b5ba6f64b752bb1b5ea92e94, exact feat/book lookup empty, MODULE_CONTRACT.md 404. No formal branch, remote writes, PR, CI or release. Local isolated prototype is not a checkout of the repository.

Implemented native SQLite synthetic daily snapshot ingestion, actor serialization, transactional rollback, raw event outcomes, versioned correction, account/book/day/zone boundaries, missing vs zero, HTTPS-only read request builder, synthetic demo and local ZIP inventory. Six module docs prepared. Swift test 12 passed; CLI and inventory synthetic smoke passed. No iOS UI, real DAV requests or Reeden parsing. See TEST_REPORT.

## 2026-12-24 / BOOK-R02
User confirmed Reeden and provided UI references and a backup. Locally inspected nested ZIP and relevant JSON schemas and computed aggregate comparisons without exporting rows, identifiers, notes or secret values. Main reading-time, day, distinct-book, completion and note counts reconcile; words and speed differ slightly from screenshot. Daily/hourly overlap and incomplete hourly coverage confirmed. A matched book confirmed basis-point progress and metadata; missing fields and negative word-count sentinel observed. No live DAV, full parser, DB import, iOS compile or source implementation changes in this planning round. Original sample remains outside deliverable. Updated six planning documents in separate local folder. Repo read-only recheck: integration HEAD unchanged, exact feat/book empty, contract 404. No repository writes, PR, CI or release.

## V3 BOOK-B02A / BOOK-UI01 (2026-12-24)

Isolated source copy from B prototype; V2 documentation retained with V3 addenda. Added CZlib system dependency, BackupZIP.swift, ReedenBackup.swift, ReedenStore.swift, real-sample memory-only CLI, nine synthetic adapter/storage tests; source-only native BookLogUI and independent XcodeGen DevHost. Actual first real sample import failed on heterogeneous timestamp encodings; fixed safe revision comparison and reran real sample successfully. Added private/deletion flags rejection, explicit import account warning, capped sanitized diagnostic codes and share output. One local import account in UI. Existing prototype regression retained. All 21 XCTest tests passed; real sample import twice passed with no duplicate inserts or changed summary; iOS source parse passed but no Xcode SDK, typecheck, simulator, screenshots or device validation. No real sample data retained in source bundle. Remote integration ref remains 3529fbe899ba8052b5ba6f64b752bb1b5ea92e94; contract fetch 404, exact feat/book query empty. No Git working tree/remote commit, CI, signing or release.

## 2026-12-24 · V4 isolated increment
Rechecked integration HEAD 17c6eaa2786b09fcf62d55198266b401e663dd28; contract and controller handoff unavailable; exact feat/book empty. Copied V3 source into isolated V4 directory without build outputs. Added SQLite migration, query surfaces, safe conditional backup sync, source additive enrichment, online snapshot and read-only staged recovery, log code mapping, paginated conflict query. Expanded SwiftUI roots/detail paths and floating glass control, goals and heatmap, six palettes, source-specific backup sync entry. Ran final 32 XCTest with 160,000 synthetic staging rows; real backup in-memory import/statistics repeat and source queries PASS; iOS source syntax parse PASS, no Xcode typecheck. Private data excluded. No remote changes, branch creation, CI, signing or release.

## 2026-12-24 · V5 isolated increment
Continued authorized B scope from exact V4 local source; no Git checkout or worktree of upstream, no remote mutation. At beginning/end integration HEAD 17c6eaa2786b09fcf62d55198266b401e663dd28, MODULE_CONTRACT.md returned 404, exact feat/book lookup empty. Added PersonalLibrary.swift (schema V5), AnnualReview.swift, ArchiveRecovery.swift, ForegroundSync.swift, PersonalCover.swift and native ConnectionKeychain/CoverImage sources. Existing Reeden imports project source work/edition within transaction; manual rounds and records separate. Recovery checks schema/foreign keys/source references, V4/V5 compatibility, previews and uses a local archive selector instead of overwriting original. Native source adds work/edition/round and manual-entry forms, yearly statistics, list/grid, local cover editor, archive preview/activation/selection, opt-in Keychain foreground refresh and revoke. Bound cover decoding in native source and protected archive reload from stale results. All 43 XCTest passed including 160,000-row synthetic scale (final import 9.354s, query/integrity 0.452s, repeat 1.156s). Real authorized sample memory-only check passed including annual month rollup and normalized projection; no sample or aggregate output included. Swift iOS source parse only. No native SDK typecheck, simulator, device, live DAV, remote CI, signing, IPA or PR. Not merge-ready; see HANDOFF.

## V6 · editing, review, and sync safety (2026-12-24)
- Confirmed integration HEAD 17c6eaa2786b09fcf62d55198266b401e663dd28 at start and end; MODULE_CONTRACT.md returned 404; exact feat/book search empty. Isolated copy of V5, no remote writes or shared project changes.
- Added V6 conflict decisions and work-scoped personal notes schema. Implemented guarded local work/edition update and manual entry correction/delete, including historical closed-round bounds; full prior-value CAS and daily cap checks. Notes are local-only, searchable and revisioned; imported notes untouched.
- Extracted shared canonical source row validator; added source identity change protection and cancellation checks before and within import transactions. Supported exact same-ID conflict decisions preserve both candidate values, resolve with transaction, invalidate receipt, and prevent identical rejected replay; unresolved identity or unshown metadata stays pending. Do not treat that as complete conflict handling.
- Added randomly scoped connection receipt IDs, uncached unsaved requests and receipt resets on save/revoke. No real server tested. Existing V4/V5 snapshots supported; new tables backed up/restored independently.
- Extended native forms and detail pages; source- and personal-note paths, conflict comparison and confirmation, manual correction/delete. Added DevHost XCUITest target with two source tests, fresh temporary archive per launch, external connections disabled. No Apple framework compilation/test execution on Linux.
- Ran initial legacy regression, new core tests, full scale and real private in-memory sample; 54 XCTest passed, native parse exit 0. See TEST_REPORT. No signing, CI, release, private backup or database included.

## 2026-12-24 · V7 isolated development
- Start rechecked integration HEAD 17c6eaa2786b09fcf62d55198266b401e663dd28; contract 404 and exact feat/book empty. Continued from isolated V6 source; no formal branch, remote write, CI, build/release or shared edits.
- New `SmartShelves.swift`, `StatisticsFilters.swift`, `PortableBackup.swift`; schema v7, old schema compatibility, filter predicate and exact tag matching, CRC32 streaming format and archive coordinator integration, diagnostic code `SYNC_PRIVACY_UNSUPPORTED`. `BookLogRoot.swift` adds native saved shelf editor/management and nested searchable facets, aggregate `ShareLink`, portable backup UI. New SmartShelvesTests and PortableBackupTests plus privacy sync and UI navigation cases. No direct changes to external Reeden data.
- Actual final run `BOOKLOG_SCALE=1 swift test -j 4`: 62 tests passed, 0 failures. Synthetic scale: import 8.282s, queries+integrity 0.550s, repeat 1.257s. Actual in-memory Reeden sample check incl new filtered stats and smart shelf PASS; only aggregate-free markers packaged. Syntax-only Apple target parse exit 0; third UI case source only, no Xcode/device. User data remains outside bundle.

## 2026-12-24 · V8 isolated development
- Verified upstream integration HEAD 17c6eaa2786b09fcf62d55198266b401e663dd28 and contract 404, feat/book empty at both start and finish. Continued from the exact V7 ZIP in a separate local directory; no remote writes, CI, signing or distribution. Schema v7 unchanged.
- Added CharacterNetwork.swift, ReadingAppearance.swift, CharacterNetworkPage.swift and AnnualPosterPage.swift. Character graph uses stable scoped identities, explicit direction/self-edge preservation, alias search, bounded neighbor focus and unresolved-reference count. Added typed aggregate poster data, native memory-only PNG/share source and three poster styles. Added three home presets and three-item source continue-reading preview to BookLogRoot; preserve old sections and six palettes.
- Added CharacterNetworkTests (5 cases) and extended actual sample check. DevHost-only deterministic synthetic backup, optional seeded test mode, isolated test preferences/database, two additional XCUITest source cases. No actual private content in fixture or evidence.
- `BOOKLOG_SCALE=1 swift test -j 4`: 67 tests, 0 failures/skips. Synthetic scale 8.817s import, 0.507s queries/integrity, 1.629s repeat; 160000 synthetic rows. Actual Reeden sample graph/aggregate/repeat and prior checks PASS, redacted markers only. iOS target source parser PASS, no Apple typecheck/actual native UI. See TEST_REPORT and HANDOFF.

## V9 — 2026-12-24
- Started from delivered V8 archive in an isolated local directory. GitHub integration ref 17c6eaa2786b09fcf62d55198266b401e663dd28 observed twice; exact feat/book lookup empty; contract 404. No upstream branch or commit, no CI.
- Added ReadingDigest.swift, ReadingDigestTests.swift, independent DevReadingShortcuts.swift, WidgetPrototype/BookLogTodayWidget.swift and host integration proposal. Extended BookLogRoot optional channel/reload callback and nested automation settings; archive switch/recovery revokes consent before selection, privacy rejection disables snapshot; isolated UI-test flag added. Updated ReedenCheck with direct recent-day verification. No database schema change or removal of previous feature files.
- First baseline 67 tests executed, one scale skipped; first six new tests passed. Full regression after seventh test: 74/74, zero failures/skips, including scale. Actual Reeden cross-check PASS; only sanitized markers packaged. Native source syntax parse PASS; no Apple SDK compilation or actual shortcut/widget rendering. Widget source explicitly not included in independent project spec. No credentials/real data in archive.
- Design choices: two-hour TTL and same local date/zone, source-only aggregate with separate manual values, no lock-screen widget, no background registration, explicit opt-in. Native cached timeline revocation cannot be immediate; host wiring separate.


## V9 final reviewed checkpoint
V9 review fixed a missing host helper found during source audit and added strict JSON field validation + automatic publication blocking after revocation failure. Initial full run interrupted by tool time limit after compilation; complete skip-build rerun 75 tests passed. Real sample check rerun on reviewed binary, no private payload output.

## V10 — 2026-12-24 local isolated checkpoint
- Based on V9 reviewed source archive, not a Git branch. Added `DAVBackupDirectory.swift` and bounded PROPFIND handling, path validation, native selection sheet; stable receipt scope for identical saved endpoint/path/user/secret (changed config receives fresh scope), input edits clear prior credential/confirmation as applicable. Added `BoundedLocalFile.swift` for chunked import, cover and CLI read. Kept V7 database schema and existing V9 features.
- Added 8 XCTest cases (directory parser + transport shape, receipt scope, bounded file read), ran all 83 incl scale, zero failures; actual private backup in-memory checks PASS, no personal counts in evidence. iOS syntax parse PASS only. No native SDK or live server. No GitHub changes, CI, builds for distribution or release.


## V11 — current checkpoint
V11: migrated schema V8; durable hold, receipt invalidation, UI gate, explicit old-local review, new empty archive and hidden held preview; 4 new privacy/recovery tests, 1 real HTTPS loopback test, 1 XCUITest source. Fixed actual 302 error classification. 87 core tests + 1 loopback passed. Real file check redacted. Linux native parse only. No repo change.

## V12 · 2026-12-24 · feat/book-prototype

| 提交 | 改动和验证 |
|---|---|
| `d2a036c5008076beb4feddcfbc84dc01b4323c16` | 接续 V11 原始源码和测试，未改游戏、影视、公共项目及 CI |
| `17088019c3d6c734afe5750badce807410cb1217` | 包名 BookLog、模块 BookLogSQLite，设置/首页切换入口、局部色彩及场景切换。初测 86 通过，规模和 TLS 另跑 |
| `03652af7c5edd0bc171e0a5fe7bfb8308ecbb578` | 修复错误数据库先改写 WAL 的问题。对照内存生成的同版本结构，拒绝错库及符号链接。新增 3 项测试 |
| `b167400c31bc2204fba979fa911d3f0560a1144f` | DevHost 包依赖、EPUB 资料预览和原子保存、ISBN 搜索、自建作品空状态。2 项 EPUB 测试通过 |
| `c63f672fd610a11d1e4344c060668c06490a8dad` | 独立月度回顾，闰日和来源隔离用例通过 |
| `4c73f394ffd93065e97356110447e45c23854d8b` | V9 按作品收藏、按轮次页码/章节位置、兼容恢复、旧版迁移和写入冲突。95 项核心用例通过 |
| `cfbae821b948b5d705f7f3cc6148bbc60d2452b0` | 隐藏根暂停预览、避免自动重复刷新，补充两个 DevHost UI 测试。复测 95 通过，原生测试待运行 |

详见 [测试报告](TEST_REPORT.md)。总控分别核查真实推送及集成 SHA。未执行远端 CI、签名或发行。

## V12.1 · 2026-12-24 · 在线书目检索

在 `ebb66e1a9f0752fc8bdcd16de3ce9b227a3ff17a` 上提交 `8702e8c806b8ca5765238ac595a333929188a2d2`。书架增加独立在线入口，不复用本地搜索框。用户点击查询后才发送选定字段。搜索服务无档案依赖，只返回有稳定版本 ID 的候选。版本 ISBN 不从作品聚合字段推断。确认后在单事务写入自建作品与版本，已有版本不覆盖。沿用仅内存、拒绝重定向的有界传输，DAV 默认超时保持原值。

## V12.2 · 2026-12-24 · 授权同步、阅读历史与多窗口

起点 `0580fc149efc2e6802823f8d2878299503611f50`，保留既有数据格式和模块根签名。

- `ea945c97ebafe2c9961cd1df9b42025263162063` 增加无活动数据库的静态快照暂存校验，实例 API 委托同一路径。
- `8ae91369dced830fd5040845f1b71d15237dc34e` 完成授权同步、临时错误重试、冲突及日志防护，含上一提交的 105 项回归通过。
- `649c2097171a69e1ea62d258a16d6454489d3136` 增加在读轮次和手工历史，108 项回归通过。
- `41f69eea820db2440008649b415a65c9fcef3826` 共享同档案窗口会话，协调同步与摘要授权，113 项回归通过。
- `95d941c7df028aa7f7fe48e9b062ee12dbc12692` 来源保护和确认后使旧窗口失效，114 项回归通过。运行命令与未验项见 [测试报告](TEST_REPORT.md)。

## V12.3 · 2026-12-24 · 阅读日历、重读与档案保护

本轮基于 `12a376033516ff5df53a3826d7e8d2e10fdeeaff`，只改模块和 `docs/book`。

- `154f0102837c1f38ab2001ab3accfeccf272cce6` 恢复预览绑定当前选择，拒绝链接和异常轮次。书籍版本识别、冲突检索、来源隐私检查、日历、已结束轮次和最近轮次纠正形成可测试核心。125 项测试通过。
- `e50319c797a8c0b67faf3d0d9ae115da0def1997` 用进程内同步锁串行化档案指针比对与原子写入。临时分享副本独立管理，文件内任一账号处于隐私保护时禁止新建分享副本。
- `0d3bda6fe0fe7add244673cccc972e061fd0f197` 新增日历、年度阅读统计分栏、已结束轮次筛选和撤销本次结束，连接冲突与分享界面。新增 3 个原生 UI 用例。曾有一次增量编译因同时修改测试文件而中断，停止修改后完整重跑。最终 Linux 127 项测试通过，另重复并发恢复 20 次。详见 [测试报告](TEST_REPORT.md)。

## V12.3.1 · 2026-12-24 · Reeden 本地检查器

`c7fc77e3e26027668b850d22384ee087fa50a254` 修复检查器对非空分类和固定年份的假设，增加 13 个离线 CLI 样例。首次导入、重复导入、分类、作品、日期和海报核对更严格，原有完整性、统计筛选、智能书架、人物图谱及摘要检查保留。127 项 XCTest 通过。见[测试报告](TEST_REPORT.md)。

## V12.4 · 2026-12-24 · 授权前台检查与备份核对

本轮起点 `e21e3455d9485a928748fbece444c89710017c16`。保留既有阅读器接入、四页结构、档案和原生宿主合同。

- `c7ed40c7441e05544e925a09d3c09b0efa4d50b0` 加入本地导入计划、跨连接过期保护、远端 200 和 304 二次核对、授权暂停及传输进度。复核发现同一书籍 ID 的不同 ISBN 也可能错误关联日记录，本地和远端均增加保护。回执键移除明文对象路径。
- `a951681bbdd7b43258e2fa9dfae86badcf2804a1` 为宿主提供自动检查开关，连接页增加前台周期授权、手动重新核对、进度和最近成功结果。原生测试宿主可模拟暂停且不接触用户连接。
- 137 项核心测试、13 项离线 CLI 和额外 60 次重复测试通过。原生构建与真实授权待验证。详见[测试报告](TEST_REPORT.md)。

## V12.5 · 2026-12-24 · 独立授权的后台读取

本轮起点 `30b958c25ebee275815434fc9f0348fb3ae85182`。继续使用原有账号、摘要、SQLite V9 与 BOOKLOG1。只改书籍模块和 `docs/book`。

- `89f2df6a2769526f42345cdff0a88c0d37a70f17` 在现有同步管线中区分后台提交。增加 Keychain 授权代次、档案文件身份核验、非创建式数据库打开、期限和预算限制、与前台任务互斥、取消、旧回执验证和摘要保护。13 项新增后台用例覆盖 200、304、跨窗口撤权、重授、锁屏、旧摘要、选择切换、增量修正和隐私状态。
- `b7783ff4996ca69d1b2f3d97ff43ac0e3dfdfcf2` 暴露总控调用的主线程入口、授权通知和宿主能力环境值。保存连接时不自动授予后台权限。用户通过连接页明确确认或关闭。旧版前台设置的保存不会丢失已确认的独立后台授权。新增原生帮助用例和无授权入口检查。
- 150 项核心回归、额外重复 60 次、13 项离线 CLI 合成用例、Demo 和 iOS 语法解析通过。原生宿主、系统调度和真实凭据仍需设备验证。详见[测试报告](TEST_REPORT.md)。

## V12.6 · 2026-12-24 · 设备间文件同步与恢复

初始 `714adac0e5b14b0eba8427aa6f347c268b42fd5f`，限于书籍独立模块和 `docs/book`。

- `ed82538e6d744a30ad1f4e79b72d1ae679bdae33` 完成 BOOKLOGSYNC1、配对轮次回执、双向差异、重放防护、冲突和删除确认、补存、隐私过滤与恢复副本。本轮第一批 8 项双端验证通过后增加跨进程、旧文件和并发确认检查。补存功能完成后全量 162 项检查通过。
- `3ec5eb88e85d4099b75fd91a4f0d2c7332e45a3d` 在预览阶段提前阻止两端独立开启同编号轮次的误合并，另查隐私保护清除配对后旧预览不可提交。
- `dbc77252e844c0c0f688be1fb5d4b4851f9d028a` 增加系统文件收发、轮次状态、差异详情、逐项选择、首次信任、撤销配对、恢复入口、帮助与诊断事件。增加原生取消导出用例。最终回归证据及未验项见[测试报告](TEST_REPORT.md)。

## V12.6.1 · 2026-12-24 · 同步文件的可选密码保护

基于 `a28e153cdb0392dd4ed56939b5315c3e33cf6e8d`，在 `55367fdc305e8ca2df8e7848834d05350748c414` 增加可选宿主接口、独立的 BookLogUITests 目标和只读草稿预检。导出文件的内容与本机轮次草稿分离。默认加密时仅把成功封装的字节交给系统。密码输入和耗时处理完成后再次检查档案与轮次。测试命令及未验项见[测试报告](TEST_REPORT.md)。

## V12.7 · 2026-12-24 · 已配对自建书库的自动增量交换

从 `684b285b1d3d720ab6fb383090417a65572756bf` 延续书籍手动交换。`cd73b2c501a23fc88f9f5443e0b7f56d05ed0325` 加入云信箱本地收发、读回状态、实时授权检查和宿主接口。`d9da5fc27c16a1819f6e5036fd001bebf66eec2a` 将重发限制在原始授权下，并让手动完成的新轮次使旧云绑定失效。首轮冲突测试把手工配对阶段产生的恢复副本误算为自动处理产生的副本。改为比较操作前后的全量副本清单后通过。完整命令见[测试报告](TEST_REPORT.md)。

## V12.7.1 · 2026-12-24 · 自动合并前的本机空间检查

`7722b5e39ba27b7fb961eaf55dbf6562c8ab5db4` 覆核 V12.7 的数据写入路径，确认空回执不会触发 SQLite 完整副本。有实际变更时，备份和整理仍会占用额外空间。加入写入前本机预算检查、当前配对自动副本计数及档案入口，避免以固定份数阻断正常同步。沿用原有事务回滚和恢复机制。新增隐私资源验证脚本及[测试证据](TEST_REPORT.md)。

## V12.8 · 2026-12-24 · 独立备份保护、重读核对与授权复查

基于 `2299b7f57e1b1d21a0ed333cb082f45ae5c6d5fb`。在 `37fd45c16d78eb32d622c7b1aa48b6b1c79f2203` 接入独立用途的备份保护，在 `235de7d9570ee946e36a78b19b7118fe79b5ccad` 增加并行重读核对并补齐两项云收发诊断码显示。`6802f09c99673f47d5a9a4961ae9bed74ca75f65` 完成前台授权绑定和后台提交前检查，`6afb076454fc77578bc0a014aac502a39ab56409` 增加从云端冲突、手工确认到重新授权后的往返回归。一次定向构建因编译期间编辑了 SwiftUI 源文件中断，停止编辑后重跑成功。见[测试报告](TEST_REPORT.md)。

## V12.9 · 2026-12-24 · 大书库增量、旧配对保护与恢复空间

从 `1dd26f712b418725becd1e490a5032c35bdad3c7` 继续，沿用 `feat/book-prototype` 独立工作树。

| 提交 | 本轮实现 | 验证 |
| --- | --- | --- |
| `750d3e19b632c76dcb843de690c911f2ec31f7f4` | 旧配对指纹、主线程成功通知和双端规模样本 | 20 项云收发 |
| `fee394e43c60754148ec9848cd0f5d77c783aa2c` | 空回合、重试、回包校验及界面失效范围优化 | 22 项云收发 |
| `8fbe3aaca4c7f84c8d0c700d9d78c6558465c97e` | 连接级蜂窝偏好、手动读取复查与轻量刷新 | 61 项 Reeden |
| `79a5f7688b02a50799a0f0a5ef7620988c756fdf` | 恢复和手工合并空间保护、主文件清单和重试 | 29 项定向、207 项全套离线 XCTest |

[测试报告](TEST_REPORT.md)记录可复现的命令和未验收事项。未访问私人服务、未写用户档案、未触发 CI。

## V12.10 · 2026-12-24 · 长笔记分轮、保存中断恢复与 Reeden 拒绝访问保护

从 `a9b8363195be892304fc8e8ddccf1a93a761a0f7` 延续，独立 `feat/book-prototype` 工作树。

| 提交 | 实现 | 结果 |
| --- | --- | --- |
| `e8553f2ca9ab8ea2c2b985b49bb40f3b4561d686` | 流式核对笔记、精确编码预算和待发数 | 39 项既有文件与云测试、2 项新增规模与转义测试 |
| `bffe51d70a7e839a9486d27df0b28a9f43060f64` | 文件保存中断本地核对和显式恢复 | 4 项专项，含进程重开数据库、后续编辑、拒绝旧文件和丢弃 |
| `20963d8687ec1deffc6c5f98baa7c9cb93c64f4b` | Reeden 拒绝访问自动暂停与手动恢复 | 64 项 ReedenTests |
| `d51d6bc8e17bcd449df32890b58265cf3f90e840` | 合并前总行数预算 | 217 项全套离线 XCTest |

[测试报告](TEST_REPORT.md)列出命令和未验收事项。仅操作临时合成档案，未执行推送、CI 或发行。

## V12.11 · 2026-12-24 · 大书库分轮、双机核对与冲突筛选

从 `092a769d6f74a4d1e1e8c4ffe99432115531585c` 继续，独立 `feat/book-prototype` 工作树。

| 提交 | 变更 | 证据 |
| --- | --- | --- |
| `5b7b3de6e4fd974a0f62a65f9178835d50950cea` | 大型结构化资料跨轮发送、父项与历史保护 | 22 项既有定向用例、4,200 本作品和 4,200 个版本双端专项通过 |
| `9d9af5547ec6d8a7952cd8ff21db6be8d3c6ca5e` | 登记后的只读文件核对 | 6 项定向用例通过，新增第 20 项 DevHost 界面用例 |
| `aae3e7709b831c6688788cc777a7703897cbd857` | 冲突筛选、整轮确认和回执键预算 | 2 项专项与 223 项完整离线测试通过 |
| `2575724cae616557f7a6cfd818c1f6f99f8d9ef5` | 合并前检查未来回执大小 | 两项容量专项、`224` 项完整离线测试通过 |

本轮使用临时合成档案，命令及限制见[测试记录](TEST_REPORT.md)。未触发 CI、推送或发行。

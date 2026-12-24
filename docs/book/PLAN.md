# BookLog B: complete reading management center

User approved B, 2026-12-24. Contract not available; prototype work only until verified contract SHA. Own module source and docs/book; no game, film, shell, shared project or workflow changes.

## Product
Four independent tabs: Reading (continue, recent, sync), Library (works, editions, chapters, status, search), Archive (timeline, stats, calendar, notes), Me (connections, themes, backup, switcher). Native SwiftUI and accessibility, iOS 17 provisional. No integrated reader or AI assistant in B.

## Phases
- B00: confirm reader identity/version; two sanitized sample snapshots and official field mapping; establish authorized source coverage.
- B01: independent Swift Package, SQLite migration, raw events, deterministic import, isolated dev host; small vertical slice once contract exists.
- B02: real backup decoder and read-only WebDAV, authenticated transport, bounded download and XML parsing, cursor, staging and rollback, source-aware deduplication. Foreground refresh first; background only through approved host capability.
- B03: works/authors/editions/ISBN/assets/chapters, identity mappings, reading runs, actual sessions and progress snapshots; library UI and safe reader deep link.
- B04: calendar, heatmap, stats, annual reports; session intervals and source daily totals never blindly combined; missing values stay unknown.
- B05: notes, highlights, lists, themes, shortcuts and widgets; host extension/entitlements require coordination.
- B06: consistent backup/restore, offline, migration, performance, accessibility and real device tests.
- B07: root factory and lifecycle per actual contract, small PR to integration/multi-app; no main merge or remote CI/release without separate authorization.

## Storage
Prototype uses native SQLite C API to avoid external dependencies pending contract; production evaluate GRDB MIT vs native wrapper. Separate application-support directory, account/source namespace, Keychain, transaction and migration; use SQLite online backup and validated staged restore. Planned tables works, authors, editions, assets, chapters, runs, sessions, progress, notes, collections, source accounts, external IDs, raw events, cursors, conflicts and import batches. Prototype implements only books, daily, raw_events and user_version. No real reader schema assumed. Record original timezone; revisions are synthetic, not guessed from wall-clock or ETag. Explicit policy for cross-source overlap and missing data before real adapter.

# V2 / BOOK-R02: real Reeden backup evidence and UI reference refinement

B remains the authorized product scope. Proposed priority additions are importing existing character/relationship data and preserving custom outline and original annotations. A full reader, AI assistant, and private reader settings are excluded. Native host integration is gated by controller contract. The four-tab structure is a proposed independent BookLog design, not a copy of another app.

## Product and pages
- Reading: sync status, current books, resume in Reeden, configurable daily goals, activity calendar, recent notes, quick manual logging as fallback. Missing is not zero. Do not turn check-in into reading time.
- Library: virtualized list, cover grid and folder mosaic; external categories separate from personal status and local collections. Bulk classification, search title/author/tag/ISBN, custom filters, source/version matching, duplicates review, counts and unfiled states. Support Chinese TXT/EPUB first and retain other file formats as metadata.
- Book detail: cover/header, metadata and source, current locator vs verified read chapters, overview/statistics/calendar/timeline, notes/reviews, directory and characters. Source ID deep links; missing cover/text/outline placeholders. Show read round only when evidence exists. No content download from unauthorized sources.
- Archive: day/week/month/year/all ranges, reading seconds/days, distinct works and source books, completions vs reread count, notes, words and weighted speed, daily/accumulated trend, hourly distribution with coverage, heatmap, ranking, tag/author summaries with overlap labels, finished books and shareable local report. Notes have prominent subpage and can be optional home component.
- Me: import and source accounts, read-only DAV, sync receipt and conflict inbox, tags/categories/authors/lists, appearance, privacy, data and backup, shortcuts/widgets (host consent where extension or entitlement required), switcher.
- Original design tokens: paper/ink, muted purple, green, neutral, dark mode and dynamic type. Native independent navigation. No game components or copied proprietary assets. Use lazy loading and resized cover cache.

## Storage contract
Use independent SQLite initially; evaluate GRDB only after toolchain agreement. Separate work, edition, asset and external source book ID; do not collapse source rows into works on title alone. Source account + reader identity + external row ID namespace. Preserve categories, tags, mappings, annotation kinds and source locator. Tables: works, editions, authors, assets, source_books, categories, tags, collections and joins, read_runs, reading_sessions, daily_totals, hourly_totals, progress_snapshots, annotations, reviews, characters, character_relations, custom_outline, external_ids, import_batches, sync_cursors, sync_conflicts, projected_event_receipts. Preserve optional/sentinel values as unknown. Raw retention only for allowlisted relevant fields; exclude private chat/settings/secrets. Personal edits stored separately from imported projection. Mark deleted only with verified tombstone policy; absence in a partial file is not deletion.

## Stages and gates
- R02 (current): local schema inspection of authorized backup v1, cross-check UI and aggregate invariants; no actual user rows in fixtures or repo. Add field map and privacy rules.
- B01: contract SHA and worktree check, source isolation, independent package and DevHost, migrations, book identity and local UI vertical slice. If blocked, continue independent prototypes only. First PR after local native verification and controller clearance.
- B02a: .red and metadata ZIP decoder, bounded nested ZIP validation, manifest/version checks, allowlist, optional fields, safe JSON decoding, staging preview, transactions and deterministic import. Synthetic two-snapshot fixtures; real sample tested locally only. Export validation receipts without identifiers. Use daily as authoritative for same-source total, hourly as breakdown not additive; partial hourly coverage shown.
- B02b: read-only DAV transport, auth in Keychain, scoped listing, response-size limits, no insecure TLS override, conditional requests, stable metadata generation check, retry/backoff, staged cursor commit, revoke. Cloud layout and encryption require authorized sample. First support manually refreshed and launch refresh, background best effort only. Never write source reader storage.
- B03: categories/tags/list and grid, source IDs and reviewable dedup, detail, progress locators, completion/abandonment, round model, manual record fallback. Preserve Reeden custom folders rather than deriving status. Cover retrieval only from authorized files or permitted public metadata. Optional local TXT/EPUB directory parsing when file access granted.
- B04: day/week/month/year/all metrics, coverage-aware heatmaps, trends, goal progress, rankings, tags/authors, completion shelf and annual recap. Define distinct-work vs source-book and per-calendar-day vs active-day average. Aggregate words/time before speed calculation. No additive cross-tag totals.
- B05: notes/bookmarks/highlights and reviews, full-text search and filters, source-specific jump, characters and relationship preservation (interactive graph proposed extension), independent themes, shortcuts/widgets after host capability approval.
- B06: versioned independent backup, restore preview/checksum/rollback, migrations, offline, corruption and performance tests; 10k books / 100k records / 50k notes synthetic targets, actual iOS simulator and device tests. Repeated backups must not inflate history. Privacy review.
- B07: root factory, host switch capability, lifecycle isolation, deep-link routing, independent backup descriptor, no root project changes by BookLog. Incremental PR to integration/multi-app, no main, remote CI, signing or release without explicit authority.

## V3 accepted UX direction (2026-12-24)

Product-family quality, not a shared business template: BookLog has four native root tabs, its own data, themes and navigation. iOS 26 uses native SwiftUI controls and `glassEffect(.regular.interactive(), in: Capsule())` for selective actions; iOS 17–25 uses native material; reduced transparency uses an opaque surface. No custom imitation glass, no forced five-tab PlayLog structure. Consistent 16pt content padding, 20pt cards, semantic colors, type hierarchy, native symbols, meaningful empty/error states. Only top-level tabs show bottom navigation; deep pages use native back gestures, actual state restoration to be validated. All interactions must remain usable with Dynamic Type, VoiceOver and light/dark mode. Keep feature pages concise, move usage explanations into Settings > Help & diagnostics > FAQ; diagnostic records and redacted share output show fixed error codes, timestamps and counts, never credentials, book titles, excerpts, private paths or raw errors. Critical warnings remain inline when needed.

V3 slice: Reeden v1 .red preview/confirm, independent staging SQLite, source-account keys, native home/library/archive/settings, book detail > daily history > day detail, notes list > note detail, settings > help > diagnostics > entry. Basic system/light/dark appearance. Subsequent work: normalized editions/works, full source field mapping, private visibility/deletions, account selection, safe backup/restore, source conflict review, metadata search and artwork, real WebDAV authorization, richer charts, intelligent shelves, rereading, character graph, theme options, App Intents/widgets after shell capability review. Final visual verification requires Xcode 26/iOS 26 device/simulator; no claims from Linux parse.

## V4 concentrated increment
- B02b: explicit same-library confirmation, HTTPS GET of selected `.red` file, ephemeral session, no redirect, bounded streaming, Basic auth in memory, ETag committed atomically with rows; invalidate receipt on conflicts or missing tag. No guessed Reeden sync layout, no live server or background scheduler claim.
- B03: paginated title/author/ISBN/tag search, source categories, observed-progress/finished/explicit-zero/notes filters, time/title/recency sort; source profile, review (recognized JSON content only), custom outline and character relations; floating Apple glass link to Reeden. Keep source category distinct from completion.
- B04: date-bounded stats (source calendar dates), positive days, daily totals, separate hours/coverage, top 30, goals and heatmap UI. Word speed denominators, annual report and tag/author distribution remain open. No synthetic exact sessions.
- B05: six accent palettes, light/dark/system, queryable notes, help/logs and read-only conflict details. No production UI claims before Xcode/device verification.
- B06: SQLite online snapshot, clear/vacuum sync receipts, read-only schema/integrity checks, staged recovery into new isolated file. Do not replace the active DB. Full backup format/checksum, atomic active recovery and UI still open.
- B07: contract 404 at both checks; observed integration SHA 17c6eaa2786b09fcf62d55198266b401e663dd28 is not an approved contract baseline. No branch/push/CI/release. Next: live source verification, native build, normalized works/editions, manual and round history, privacy/delete semantics and complete app features.

## V5 concentrated increment (supersedes V4 pending items where listed)
- B01/B03: schema V5 backfills one source-scoped work and edition per Reeden book in the same import transaction; local works, versions, explicit reading rounds, dated manual entries with zone, words and basis-point progress. No inferred historical rounds or same-title merge. Local cover JPEG thumbnails stored by work and included in snapshot; native list/grid source and cover editor. Remaining: local record correction/deletion and source merge review, richer editable shelves, authorized metadata search, actual chapter/reader resources, source round import and private/deleted handling.
- B02b: validated persisted `.red` connection settings and per-archive foreground throttle tested; Keychain and foreground lifecycle source, revoke removes stored connection and ETags. Real server, source cloud tree, independent source accounts, background scheduling and retry/backoff beyond foreground throttle remain open. Auto refresh only reads the explicitly configured file; it cannot force Reeden to produce a new backup.
- B04: annual period overview, months, book/author/tag ranking, paired words/time speed and coverage; tag links deduplicated and overlapping tag buckets not added; manual total separately shown. Remaining report sharing/exports and advanced filters.
- B05: original UX principles unchanged. Personal reading forms and cover/edition screens follow native nested routes. Six accent palettes retained; full layout themes, annotation editing, graph interactions, widgets/shortcuts pending host coordination and native validation.
- B06: V4/V5 standalone snapshot recovery with exact schema/foreign-key checks, independent staging preview, validated archive activation via local pointer, selectable original/recovered archives. No destructive overwrite. Remaining portable manifest/checksum format, tamper/authenticity review, real iOS file-provider and failure tests, retention management.
- B07: controller contract still 404; observed integration head 17c6eaa2786b09fcf62d55198266b401e663dd28; feat/book exact search empty. No formal base approved. First merge only after official contract, file ownership/branch/worktree/CI check, Apple SDK compile and required native regression; no final main merge, signing, CI or distribution without separate authorization.

## V6 stability and editing checkpoint
- B03: local work/edition editing and manual entry correction/deletion, including closed rounds within their original dates. Compare the entire previous record before mutation; source-owned metadata cannot be changed by local editors. Keep source and manual totals separate.
- B05: independent work-scoped notes, quotes, reviews, Chinese substring search, pagination, detail/edit/delete pages. Preserve source annotations. V6 personal notes are included in independent snapshots; no source writeback.
- B02/B06: exact conflict review and transactional resolution for supported same-ID daily/hourly and visible book changes; persist both versions and the user's choice, suppress only that exact replay, reject reassigned book/date/hour identity. Changed or unmatched identity, undisplayed metadata and unsupported tables stay pending. Cancellation checkpoints roll back import before commit. Saved connection ETags have opaque per-authorization scopes; unsaved requests never use a cached ETag; re-saving resets receipts. Legacy Keychain entries without scope need re-saving for persistent caching.
- B06: V4/V5/V6 snapshot recovery, local synthetic test host without external connections, two XCUITest source cases for four roots/deep navigation and local work editing. These are not executed native tests. Remaining: actual Reeden source-tree transport and second sample; privacy/deletion/round-history semantics, explicit cross-source matching, report export and richer themes, widgets/shortcuts, portable manifest/checksum, actual native and controller integration gates.

## V7 implementation / next gates
- B03 saved smart shelves store account-specific rule (name, query, status, sort, category), dynamically query source books; create/edit/delete with stale-edit rejection. Local works stay separate; manual static collections and cross-source matching remain open.
- B04 consistent combination of date range, author, format, category ID and tag ID; all time buckets, counts, ranking share the same source predicate, tags deduplicated via EXISTS. Filter options searchable and paginated. Annual share text is aggregate-only, not an image poster.
- B06 portable backup v1: BOOKLOG1 magic, bounded JSON manifest, byte length, CRC32, standalone SQLite payload, bounded streaming export/verify, no receipt/credentials. Restore still isolated and validates schema/FKs before activation. CRC32 is accidental-corruption detection only; no encryption/authenticity. Retain legacy V4–V6 recovery. Private/deletion source flags reject entire import/sync, preserve prior archive, and show dedicated diagnostics; no automatic hiding/deletion until verified semantics.
- Next gates: real Reeden authorized updated backup/live sync, round and privacy semantics; native visual/typecheck and file provider; advanced theme layout, relationship graph, App Intents/widgets coordinated with host; contract and branch handoff. No public configuration change.

## V8 implementation and next gates
- B03/B05: read-only character network keyed by source account, book and character ID; no same-name merging, unknown/foreign endpoints excluded and counted. Direct neighbors preserve all directed relationship records, cap visual diagram to six; text expansion/selection remains available. Retain existing relationship list. No inferred plot or character graph editing.
- B04: aggregate-only immutable annual poster projection, 12 monthly slots with missing/zero distinction and separate manual total; three local poster styles, explicit native PNG share source. Image export and accessibility/visual review require Xcode/device.
- B05: three native home ordering presets using booklog.home.layout; all sections preserved, six existing palettes retained. Source progress/recent query feeds three-book continue-reading preview. Standalone test-only fixture + fresh database/defaults; graph, poster, layout UI cases added.
- Remaining: static/local collections, reviewed cross-source matching, cover acquisition, verified actual Reeden cloud synchronization and update/private/delete/round semantics; native SDK compilation/test/device validation, production App Intents/widgets/background capabilities coordinated by controller, approved contract/branch/PR. No schema or public project change this round. B07 blocked.

## V9 — automation increment and remaining integration gates
- Retain V8 features and schema; publish only aggregate daily metrics through explicit consent. Limit freshness to local day and two hours; manual time is separate and limited to the chosen local zone. Invalidate on switching/restoring archives; unknown/private source behavior remains blocked.
- Standalone read-only App Intent and settings subpage; widget source-only until controller approves shared container/entitlements. No background task registration or real Reeden cloud assumption. See DevHost/WidgetPrototype/README.md for precise handoff.
- Next gates: source-private/deletion semantics and real authorized cloud sync; source rounds sample; native SwiftUI/Shortcuts metadata and runtime tests, file-protection and accessibility; controller contract and approved module registration. A widget timeline is best-effort and may stay cached after revoke. Do not call merge-ready before verification.


## V9 final reviewed checkpoint
V9 reviewed: aggregate-only automation channel and standalone App Intent source are implemented; widget prototype needs controller-approved app group/target. Continue with actual source synchronization semantics and native validation. Unrecognized source privacy/deletion states remain blocked.

## V10 execution / remaining gates
- B02-B: bounded depth-one DAV discovery for exported `.red` files, explicit user selection, same-origin and path validation, unchanged credentials preserve receipt scope. No new source protocol inferred.
- B06: bounded chunked file reads and transport-shape regression; existing recovery/scale retained. No schema migration.
- Remaining: actual Reeden authorized endpoint and data layout, changed backups with private/deleted/round semantics, host integration contract, Xcode build/typecheck/UI tests, genuine device/file-provider/Keychain/WidgetKit/App Intents validation. No remote writes or production shell changes until approved baseline.


## V11 — current checkpoint
V11 prioritizes closing implementation risks: persistent source privacy hold and isolated new archive; actual synthetic HTTPS transport verified; Mac verification entrypoint. Remaining external gates and ownership in FINAL_READINESS.md. No claim of automatic Reeden live cloud sync or actual per-book deletion/reread mapping.

## V12 · 2026-12-24 宿主合同与本地阅读

依据总控合同 663a19e 继续已有源码，主体目标是让本机独立阅读记录不依赖任何外部账号。自建书籍可从系统选择器读取 EPUB 资料，确认后保存版本，开启阅读轮次，独立设置页码和章节，按实际记录查看月报。账号授权、导出及恢复继续保留在本模块。
下一阶段在 Apple SDK 上核验 DevHost 和真实宿主，重点检查深层返回、切换后表单、前台任务取消、动态字体及隐私保护。另需验证实际授权的 .red 更新、来源私密/删除/历史轮次语义。公开书目在线搜索、跨源去重确认、外挂小组件权限与后台调度仍待解决。

## V12.1 · 2026-12-24 · 在线书目检索

B03 在线书目第一阶段完成。下一阶段需用 Apple SDK 校验取消、重试、限流提示、弱网以及标题或 ISBN 的版本核对。发布前复核服务条款、应用登记和维护者联系方式。暂不批量补全旧书库。

## V12.2 · 2026-12-24 · 授权同步、阅读历史与多窗口

B02 仅使用用户明确选定的 HTTPS WebDAV 备份对象。目录读取、一次同步、保存连接、同档案前台刷新和撤权分别控制。临时网络故障仅允许相同 GET 再试一次。断网、限流和授权失败后保留本地记录，由用户主动重试或等待下一次已授权前台刷新。

B03/B04 在读轮次、全书架手工历史、月报明细和记录详情已衔接。轮次书签不推断时长或历史进度。B05/B06 新增同目录窗口间的档案、摘要和同步协调。B07 交给宿主接入原生快捷指令和组合备份验证，模块不导入宿主代码。下一步在 iPhone、iPad 多窗口和实际授权服务验证。

## V12.3 · 2026-12-24 · 阅读日历、重读与档案保护

本阶段继续既有四页结构和 SQLite V9。B02 核对同来源 ID 与不同有效 ISBN 的冲突，B03/B04 在书架和档案中补全轮次纠错、日历和年报钻取，B06 加固恢复与分享临时文件。涉及真实服务、锁屏文件保护、动态字体、iPad 多场景和原生分享的验收仍需设备。后续需结合真实授权样本核实来源的版本标记、轮次编号及覆盖行为，不推断未记录的阅读时长。

## V12.4 · 2026-12-24 · 授权前台检查与备份核对

B02 以用户明确选定的 `.red` 为采集单位。进入时刷新与持续前台检查分别授权。周期仅在当前窗口活动时计算，同档案多窗口共享请求和时间间隔。前台定时读取不提供后台调度、其他阅读器沙盒扫描或读书行为推断。

B06 先只读比较本地备份，确认时复核档案版本。远端读取前保留同类检查点，出现档案变化时由用户重试或等待下一次已授权检查。B07 在宿主用独立环境值暂停自动访问。下一阶段需要在双窗口、设备锁定、低电量、实际 WebDAV 服务、切换档案及组合恢复中复核授权，确认书库身份和服务协议后再考虑其他来源。

## V12.5 · 2026-12-24 · 独立授权的后台读取

B02 增加可选后台检查。仅宿主提供后台调度能力时展示授权入口。保留“本次读取”“记住连接”“进入应用时检查”“持续前台检查”原有选择。授权用户可单独开启或关闭后台读取。B05 通过已有同步状态、脱敏日志及帮助页面展示后台检查结果。B06/B07 由宿主负责注册、排程、检查模块启用和总暂停、转发到期取消。下一步在锁屏、解锁、双窗口、替换档案、移动网络与低电量条件下验证，确认超限反馈与手动同步可用。

## V12.6 · 2026-12-24 · 设备间文件同步与恢复

B02/B06 为自建书库增加用户发起的双端文件交换。首包和每次回传分别进行校验、预览和确认。Reeden、WebDAV、应用账号和系统调度继续独立。当前只支持一份档案配对一个对端，避免混用多个接收方的变更状态。用户可以切换独立恢复档案或断开配对。下一步验证 iPhone 与 iPad 之间的系统文件选择、授权取消、云端文件未下载、切换窗口及低空间失败。当前不引入文件夹常驻授权，不开启新远端写入。

## V12.6.1 · 2026-12-24 · 同步文件的可选密码保护

阶段 `55367fdc305e8ca2df8e7848834d05350748c414` 已将宿主提供的文件保护直接接入收发。后续在 Apple 设备校验默认加密、新旧版本互通、错密重试、后台取消及第三方文件提供器取消。独立备份的格式和访问范围未变。

## V12.7 · 2026-12-24 · 已配对自建书库的自动增量交换

在 `d9da5fc27c16a1819f6e5036fd001bebf66eec2a` 完成已配对设备的自动收发本机逻辑。后续优先验证两台 Apple 设备的锁屏、网络恢复和条件写竞争，测量连续非空合并的备份空间增长，评估由用户选择和确认的恢复副本管理。当前保留全部成功合并前的独立副本。

## V12.7.1 · 2026-12-24 · 自动合并前的本机空间检查

`7722b5e39ba27b7fb961eaf55dbf6562c8ab5db4` 已按实际库页和本次增量估算恢复副本空间。继续验证 iPhone、iPad 在存储压力和并发写入下的失败恢复，核对归档内的两个资源包与 Xcode 隐私报告。保留所有历史副本，后续副本管理需显式交由用户控制。

## V12.8 · 2026-12-24 · 独立备份保护、重读核对与授权复查

完成独立备份的宿主保护、同次重读人工核对、前台档案绑定和后台提交前授权检查。后续重点核验 Apple 设备上 64 MB 边界的内存峰值、分享时切后台、Keychain 锁定及双端重读的真实交互。未扩展 Reeden 写入权限。

## V12.9 · 2026-12-24 · 大书库增量、旧配对保护与恢复空间

1. 已完成旧配对失效和宿主事件接入点，保留本地文件兼容。手工断开不发送远程撤权请求。
2. 已缩短无变化回包和重试校验，保留删除冻结与本机事务检查。后续用真机 Instruments 分析大书库首次配对、内存峰值和电量，保留作用域验证。
3. 已补 Reeden 自动蜂窝策略、手动撤权复核和本机副本大小。后续在设备上验证从 Wi-Fi 切换到蜂窝、系统后台到期与容量突然变化。

## V12.10 · 2026-12-24 · 长笔记分轮、保存中断恢复与 Reeden 拒绝访问保护

1. 已将长笔记按既有轮次拆分，保留阅读历史原子性和删除人工核对要求。下一步优先做两台设备的内存峰值、续传与后台超时实测。
2. 已补手工保存中断后的核对、确认与放弃。后续验证系统文件供应商在锁屏、空间耗尽与杀进程时的真实回调。
3. 已补单连接授权被拒后的自动暂停。后续在授权服务验证 401、403、后台重调度，以及服务器修复权限后手动核对。独立 Reeden 连接仍只读。

## V12.11 · 2026-12-24 · 大书库分轮、双机核对与冲突筛选

1. 大型书库已支持作品、版本、收藏和笔记分轮，按版本保留记录关系，优先发送跨版本的历史修订。下一步在两台设备测量超大书库投影、核对界面和短后台任务的耗时与内存。
2. 双机核对已区分本机发送、发送后修改与本机接收。旧端发送记录使用有序标识及内容指纹，缺失依据时保留未知。继续在真实文件供应商验证恢复和重试。
3. 冲突核对支持按类型和决定状态筛选。后续在动态字体与 iPad 分屏下检查长标题、分页、重复选择和删除确认可访问性。

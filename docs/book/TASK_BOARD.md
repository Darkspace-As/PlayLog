# BookLog task board

| ID | State | Evidence / blocker |
|---|---|---|
| B00-01 | done (snapshot) | integration HEAD 3529fbe899ba8052b5ba6f64b752bb1b5ea92e94; exact feat/book search empty; contract 404 |
| B00-02 | partial | official Reeden docs reviewed; actual reader identity and real sample pending |
| B00-03 | done (prototype) | ZIP metadata inventory synthetic smoke |
| B01-01 | done (prototype) | Swift Package, SQLite version 1, daily snapshot import |
| B01-02 | done (prototype) | 9 storage XCTest cases, 3 DAV request tests |
| B01-03 | blocked | formal branch and iOS dev host need contract/Xcode |
| B02-01 | partial | HTTPS PROPFIND/GET builder; no transport or server verification |
| B02-02 | blocked | actual backup/schema/field mapping and authorized account test |
| B03–B07 | planned | product, UI, stats, notes, backups, integration; see PLAN |

## V2 updates (supersede earlier reader/sample status)
| ID | State | Acceptance |
|---|---|---|
| R02-01 | done, local analysis | Reader identity, manifest, JSON table inventory, no raw rows exported |
| R02-02 | done, local analysis | Main metrics agree with UI; word/speed discrepancy recorded; daily/hourly overlap proven |
| R02-03 | partial | Progress scale confirmed for a matched book; round table empty, timestamp/deletion/ratings/cover mapping pending |
| B01-03 | blocked | Controller contract still unavailable; no feat/book |
| B02a | next | Allowlisted bounded .red decoder, synthetic fixtures, staging/dedup, no secrets |
| B02b | blocked on live sample | Authorized read-only DAV layout/auth/version behavior, no upload |
| B03 | planned | Source-preserving large library, chapters, details, reading rounds |
| B04 | planned | Stats with coverage and clear denominators |
| B05 | planned | Notes/reviews/characters, themes, shortcuts/widgets |
| B06-B07 | planned | Independent backup, native test and controller integration |

## V3 actual state

| Task | State | Evidence / next |
|---|---|---|
| B01 core and independent host | Linux core built; host source pending native validation | Package.swift, DevHost/project.yml, BookLogRoot.swift |
| B02-A Reeden .red adapter | Local vertical slice passed | ZIP reader, selected fields from 12 tables, in-memory real sample, repeated import, 21 total XCTest tests |
| B02-A full normalization | Open | private visibility, source deletions, account selection, notes locator, serialized reviews, round history, covers, complete chapter data, transactional recovery and conflict UI |
| B02-B live WebDAV | Blocked on real source verification | prior request builder only; no authentication, network transport or background schedule |
| B03 native UI | Source/parse only | four roots, library search, real DB query, nested records and notes; Xcode compile/device visual validation pending |
| B04 richer stats | Partial source | overall metrics and recent daily bars; periods, heatmap, rankings, goals, speed, annual report still pending |
| B05 appearance/help | Source/parse only | system/light/dark and native glass action, help and sanitized diagnostics; advanced themes/widgets pending |
| B06 backup and native acceptance | Open | no BookLog backup/restore yet, no full performance/real device acceptance |
| B07 integration | Blocked | contract not available; no feat/book or remote changes |

## V4 current state (supersedes V3)
| Task | State | Evidence / next |
|---|---|---|
| B01 | core migration tested | v3->v4 preserves rows; Swift 6.2.1 Linux; iOS host source only |
| B02-A | real sample vertical slice reverified | allowlist expansion, repeat import, profile/statistics/shelf integrity; privacy and round model open |
| B02-B | selected backup GET source + mocked sync tests | bounded transport and ETag; actual cloud directory/auth, Keychain and background scheduling open |
| B03 | source projection + SwiftUI source | category/filter/search, details, notes, character/outline and Reeden link; cover assets, normalized work/edition, manual add/edit open |
| B04 | statistics core tested, UI parse | date range, rank, hour coverage, goals/heatmap UI; year review, speed and tag/author stats open |
| B05 | partial | six palettes, diagnostics/conflict detail, review UI; widgets/shortcuts, editing and native visuals open |
| B06 | snapshot/staged recovery and scale passed | safe isolated reopening; full manifest/checksum, live swap, iOS performance and native QA open |
| B07 | blocked | no controller contract; integration 17c6eaa; feat/book exact query empty; no remote writes |

## V5 current state (supersedes V4)
| Task | State | Evidence / next |
|---|---|---|
| B01 | V5 migration and source work/edition tests passed | v3/v4 preservation; source-only isolated DevHost; Xcode pending |
| B02-A | actual backup repeat and normalized projection PASS | 12-table allowlist retained; source historical rounds, private/deleted handling pending |
| B02-B | config, throttle, mocked ETag tests passed | Keychain/foreground/revoke source; actual HTTPS server and Reeden live tree pending |
| B03 | personal works/editions/rounds/manual entries + cover data tested | native nested forms, list/grid and local cover UI syntax only; editing/deletion and reviewed source matching pending |
| B04 | annual report aggregation tests passed | months, authors, overlapping tags, paired speed; SwiftUI source only; report export/advanced filters open |
| B05 | partial | diagnostic center and six palettes retained; native validation, annotations editing, graph, widgets/shortcuts remain |
| B06 | snapshot and non-destructive recovery core tests passed | original/recovered switching, wrong preview and broken FK rejection, V4 migration, synthetic scale; real iOS file provider/Keychain/UI and manifest/checksum open |
| B07 | blocked, NOT merge-ready | MODULE_CONTRACT.md 404; integration 17c6eaa; feat/book exact lookup empty; no remote writes; Xcode unavailable |

## V6 current state (supersedes V5)
| Task | State | Evidence / next |
|---|---|---|
| B01 | V6 core migration tested | V3/V4/V5 compatibility; independent DevHost and two UI test cases, Apple SDK unavailable |
| B02-A | real sample repeat PASS | shared bounded row validator, identity-change protection, cancellation checks; private/deleted and historical-round semantics unresolved |
| B02-B | scoped mock DAV PASS | opaque per-connection ETag namespace; unsaved GET uncached; real endpoint/cloud layout/Keychain runtime still pending |
| B03 | local work, edition, record correction/delete core PASS | native source parse only; reviewed cross-source matches and real covers remain |
| B04 | previous report/scale regression PASS | actual report sharing and richer period filters open |
| B05 | local notes/quotes/reviews CRUD/search/restore PASS | source notes unchanged; native UI source only; themes/layout, graph, widget/shortcut pending |
| B06 | 54/54 Linux XCTest, incl scale | V5->V6 migration, conflict decisions retained on restore, cancel before commit; structural snapshot, no checksum manifest; native test source only |
| B07 | BLOCKED, not merge-ready | contract 404; integration 17c6eaa; feat/book absent; no remote writes |

## V7 current state (supersedes V6)
| Task | State | Evidence / next |
|---|---|---|
| B01 | V7 core migration passed | old V3–V6 and V7 recovery coverage; native host source only |
| B02-A | actual sample repeat and filtered calculations PASS | source privacy/deletion still rejected, old archive remains visible; round sample pending |
| B02-B | scoped mock DAV and privacy rejection PASS | live server/cloud layout and host scheduling pending |
| B03 | smart shelf rules CRUD/query/recovery PASS | applies to source books; SwiftUI nested source; static local collections/cross-source match open |
| B04 | filter facets/combined stats/share text PASS | author/format/category/tag exact predicates, no repeated tag sums; native share execution and image poster open |
| B05 | existing notes/themes retained | advanced layouts, relationship graph, shortcuts/widget gates remain |
| B06 | portable manifest/CRC32 recovery PASS; 62/62 Linux XCTest incl scale | corruption/truncation/extra data rejected; no encryption/authentication; native file provider/UI pending |
| B07 | BLOCKED, not merge-ready | observed integration 17c6eaa; contract 404; feat/book absent; no remote writes |

## V8 current state (supersedes V7)
| Task | State | Evidence / next |
|---|---|---|
| B01 | V7 schema retained; native host source only | 67 Linux XCTest, Xcode pending |
| B02-A | actual repeat sample PASS | source historical rounds/private/deletion semantics open |
| B02-B | mock selected `.red` DAV PASS | actual server/cloud layout and host scheduling still pending |
| B03 | continue-reading source preview and prior smart shelf/work CRUD retained | static collections and reviewed cross-source identity matching open |
| B04 | annual poster aggregate model PASS; native PNG render/share source | Apple SDK render/share not executed |
| B05 | character graph scope/direction/limit/search PASS; three home presets PASS | relation visual, accessibility, native theme QA; App Intents/WidgetKit host gate |
| B06 | full 67/67 Linux regression incl scale; seeded UI fixture core PASS | 5 XCUITest source cases; actual Apple build/run, file provider, Keychain, real device pending |
| B07 | BLOCKED, not merge-ready | integration 17c6eaa; MODULE_CONTRACT.md 404 at start/end; feat/book absent; no remote writes |

## V9 current state (supersedes V8)
| Task | State | Evidence / next |
|---|---|---|
| B01 | V7 schema retained, 74/74 Linux XCTest | Xcode native gate remains |
| B02-A | actual sample repeat PASS | source history/private/deletion still unresolved |
| B02-B | selected .red mocked DAV retained | real authorized endpoint/cloud tree and background scheduling open |
| B03–B04 | V8 retained; opt-in daily digest cross-check PASS | actual native UI and static collections/cross-source matching open |
| B05 | seven digest tests PASS; independent AppIntent source; widget source-only | 6 UI test source cases total; native intent discoverability/execution and production extension registration pending |
| B06 | 74/74 incl scale; backup/restore consent isolation PASS | real device file protection, revocation and OS cached widget behavior pending |
| B07 | BLOCKED, not merge-ready | integration 17c6eaa; contract 404; feat/book absent; no remote writes |


## V9 final reviewed checkpoint
V9 final review: 75/75 core XCTest, no schema change. Fixed missing standalone channel helper; strict JSON field whitelist and current-process publication block on revocation failure. Widget, App Intents runtime, actual WebDAV, Apple SDK and integration remain pending.

## V10 current checkpoint
| Task | State | Evidence / next |
|---|---|---|
| B02-A | real sample repeat PASS | BoundedLocalFile, prior schema/coverage; privacy, deletion and historical rounds unresolved |
| B02-B | discovery + unchanged-authorization receipt tests PASS | selected .red object only; actual DAV TLS/auth/server and Reeden cloud layout pending |
| B03–B05 | V9 retained; new native selection sheet source | native build/interaction still required |
| B06 | 83/83 Linux tests incl scale; real sample PASS | no schema change; iOS file provider/Keychain not tested |
| B07 | BLOCKED, not merge-ready | integration 17c6eaa; contract 404; feat/book absent; no remote writes |


## V11 — current checkpoint
V11: B01/B02-A/B03/B04/B05/B06 core regression passed (87 + 1 actual HTTPS). B02-B selected backup transport verified local TLS, real authorized provider pending. B06 V8 privacy hold, recovery preview and empty archive passed. B05 native intent/widget/background and all iOS UI remain unverified/host-dependent. B07 blocked by unpublished contract. See FINAL_READINESS.md.

## V12 · 当前任务

| 编号 | 已实施并验到的范围 | 仍需验证 |
|---|---|---|
| B01 / B07 | 命名隔离、双次结构预检、可选切换回调、局部配色、前台任务与分页 | 真机切换、包联编、深层导航和内存 |
| B02 | 保留只读 .red 选择、授权范围和 15 分钟节流。手动同步后避免立即重复自动下载 | 真实 DAV 权限、文件提供器、来源变化 |
| B03 | 未加密 EPUB 资料预览、ISBN 本地搜索、轮次位置、收藏，保留历史来源记录 | 多种真实 EPUB、跨来源匹配、在线书目 |
| B04 / B05 | 月报按来源与手工分栏，书架空状态修正、原生测试源码 | 海报分享、iPhone/iPad、系统快捷方式、小组件 |
| B06 | schema V9，V3–8 预检升级，V4–9 快照恢复，95 项核心回归 | 设备迁移、文件权限、故障断电及实际大库 |

## V12.1 · 2026-12-24 · 在线书目检索

B03 已交付标题与 ISBN 查询、显式确认、重复保护，3 个新增合成用例通过。B07 仍待真实 iOS 联调与第三方服务上线条件核查。

## V12.2 · 2026-12-24 · 授权同步、阅读历史与多窗口

| 任务 | 已实施 | 待实测 |
|---|---|---|
| B02 | 连接摘要、授权开关、手动与自动刷新、停止、断网反馈、同请求重试、限流、来源笔记冲突审阅 | 真实 DAV 认证、限流策略、Reeden 私有云目录和账号语义 |
| B03/B04 | 在读轮次、跨书检索、分页、当月列表、编辑与删除入口 | 大字体、VoiceOver、不同尺寸和回退交互 |
| B05 | 摘要发布校验窗口、档案、授权代次，切换和来源保护同步刷新窗口 | 真机锁屏、Intent 生命周期和多场景 App 状态 |
| B06/B07 | 独立快照校验、导出日志白名单、保留 BOOKLOG1 与 V9 | 宿主组合备份及真实设备恢复，版本回退和多人档案检查 |

## V12.3 · 2026-12-24 · 阅读日历、重读与档案保护

| 编号 | 本轮实施与回归 | 仍需验证 |
|---|---|---|
| B02 | ISBN-10 与对应 978 版本查重，异版本阻止覆盖，出版社和译者可见，冲突筛选与检索 | 真实来源跨版本命名与不同账号映射 |
| B03 | 已结束轮次检索、重读筛选、最近一轮确认后恢复为在读、补录写事务 | 实机键盘、导航、双窗口编辑 |
| B04 | 日历、按日查看、月内连续阅读、年度手工统计与逐月明细 | VoiceOver、大字模式、iPad、多区域日历和深色显示 |
| B05 | 来源保护期拒绝读取明细和修改轮次，原授权摘要协议保留 | 系统快捷指令和锁屏执行 |
| B06/B07 | 独立恢复并发互斥、拒绝目录链接、恢复结构检查、分享临时文件、127 项 XCTest 与额外 20 次并发验证 | iOS 保护属性、系统分享、真实文件提供器、宿主联编与组合恢复 |

## V12.3.1 · 2026-12-24 · Reeden 本地检查器

B02/B06 已完成按实际数据验证分类和年报，新增合成 CLI 回归 13 项。B07 由宿主接入独立离线命令。未读取私人资料，真实设备和授权服务验收范围不变。

## V12.4 · 2026-12-24 · 授权前台检查与备份核对

| 范围 | 已实现 | 仍待验证 |
|---|---|---|
| B02 授权 | 指定 .red、进入时检查、另选持续前台检查、宿主暂停、跨窗口撤权和手动重新下载 | 真实服务的版本标记、大文件、设备锁定和恢复网络 |
| B02 导入 | 只读差异预览、档案变更后拒绝提交、同编号不同 ISBN 的历史保护、无交集书库检查 | 书库归属没有可靠标识时仍需用户核对。不同账号建议使用独立档案 |
| B05 体验 | 下载和写入进度、最近成功、冲突入口、隐私保护与本地诊断 | iPhone 和 iPad 原生界面、切换与辅助功能 |
| B06/B07 | V9 和 BOOKLOG1 保持兼容，旧授权不自动开周期检查，新增宿主环境值 | 宿主联编、真实备份恢复和授权回归 |

## V12.5 · 2026-12-24 · 独立授权的后台读取

| 范围 | 实现内容 | 仍需验收 |
|---|---|---|
| B02 | 分档案、分连接的独立后台授权。仅一次 GET、共享回执、可取消、时长与体积限制 | 真实 WebDAV 连接、冲突和服务端标记 |
| B05 | 连接页确认与撤权、后台成功和超限日志、前台刷新通知、授权帮助 | 原生导航、大字和 iPad 场景 |
| B06 | 无交互 Keychain、档案身份检查、事务取消、来源隐私与摘要联动 | 锁屏和重新解锁、系统级恢复、能耗与内存 |
| B07 | 宿主调度适配器、授权通知及能力环境值 | Apple SDK 联编、系统调度与后台到期 |

## V12.6 · 2026-12-24 · 设备间文件同步与恢复

| 范围 | 已实现 | 仍需验证 |
|---|---|---|
| B02 双端增量 | 首次发送、接收、轮流回传、保留删除标记、拒绝错配和过期文件、补存原轮文件 | iCloud Drive 或其他用户选定位置的真实文件传递 |
| B03/B05 | 本地作品、版本、轮次、手工记录、书签、收藏、笔记等选择性同步。冲突逐条选择，笔记可保留两份 | 重读编号结构冲突保持两端独立，无法自动判断是否同一轮 |
| B06 恢复 | 写入前保留独立副本，事务校验关联、日期及每日总量。账号隔离、隐私保护、敏感内容排除 | 锁屏、磁盘不足、分享或恢复期间应用退出 |
| B07 验证 | 两个进程、两份独立数据库、四轮实际同步文件往返。宿主与 V9 协议保持不变 | Apple SDK 类型检查、原生界面与真实设备交叉验证 |

## V12.6.1 · 2026-12-24 · 同步文件的可选密码保护

- [x] `55367fdc305e8ca2df8e7848834d05350748c414` 支持手动交换时可选密码保护、密文识别后解锁、明文确认、过期草稿拒绝与取消后丢弃结果。
- [x] 模块离线合成测试和密码规则边界回归。
- [ ] 总控记录宿主真实加密及不同文件用途隔离的结果。Apple 端检验密码输入、后台遮挡、Files 取消与两端接收回传。

## V12.7 · 2026-12-24 · 已配对自建书库的自动增量交换

- [x] `d9da5fc27c16a1819f6e5036fd001bebf66eec2a` 只读建立绑定，复用独立设备配对和手动恢复，保留 Reeden 只读边界。
- [x] 持久化待发轮次，精确核对前驱及读回，自动拒绝删除和冲突。重授权后禁止重发未确认的旧内容。
- [x] 提交前撤权回滚、已合并未回传的恢复、来源隐私、摘要失效及双端回归。
- [ ] 由总控记录密文信箱、条件写与调度联测。Apple 端核验应用切换、断网、锁屏、冲突和空间不足。

## V12.7.1 · 2026-12-24 · 自动合并前的本机空间检查

- [x] `7722b5e39ba27b7fb961eaf55dbf6562c8ab5db4` 自动合并前检查副本、临时文件和本轮数据所需空间。容量不足或不可知时不推进轮次。
- [x] 显示本配对累计自动副本数量与本机档案入口。验证空轮次、读回和重试不生成副本。
- [x] SwiftPM 隐私清单打包和离线验证脚本。
- [ ] 在 Apple 端执行存储压力、真实恢复、Archive 和隐私报告验收。

## V12.8 · 2026-12-24 · 独立备份保护、重读核对与授权复查

- [x] `37fd45c` 加密备份与导入预览，分享前复查档案和隐私状态。
- [x] `235de7d` 已共享版本上并行创建的新轮次可在安全范围内人工确认。云端继续暂停等待处理。
- [x] `6802f09c99673f47d5a9a4961ae9bed74ca75f65` 前台授权绑定文件和连接，前后台自动采集提交前复核授权。
- [ ] 宿主真实加密联测、Apple SDK 编译、两端重读与系统分享、Keychain 锁定及大文件存储压力。

## V12.9 · 2026-12-24 · 大书库增量、旧配对保护与恢复空间

- [x] `750d3e1` 本机断开通知、旧配对身份保护、隐私暂停后重放拒绝和大书库双端样本。
- [x] `fee394e` 空回包一次事务、按发送记录复查重试、静默读回和分批末端变动拒绝。
- [x] `8fbe3aa` 前后台蜂窝策略、手动已保存连接的撤权复核和无变化元数据刷新。
- [x] `79a5f76` 手工合并、独立备份及恢复空间预检，本机档案清单与取消新建 UI 用例。
- [ ] 宿主断开时的授权冻结、蜂窝切换、后台到期、真实密文往返及存储压力。运行 Apple 平台 18 项 XCUITest。

## V12.10 · 2026-12-24 · 长笔记分轮、保存中断恢复与 Reeden 拒绝访问保护

- [x] `e8553f2` 长笔记分轮、待发数提示、跨轮编辑与删除、补存一致性。
- [x] `bffe51d` 仅保留本机文件指纹和轮次元数据，重启后复核、人工确认及明确放弃。
- [x] `20963d8` 已保存的 Reeden 连接遇明确授权拒绝时暂停，校验有效响应后恢复既有许可。
- [x] `d51d6bc` 合并前计入未发送本机记录与保留两份的笔记，避免超过 50,000 行。
- [ ] Apple 设备及真实文件供应商的压力、后台任务和中断恢复验证。执行 19 项原生 UI 测试与双端云同步真实权限验收。

## V12.11 · 2026-12-24 · 大书库分轮、双机核对与冲突筛选

- [x] `5b7b3de` 作品、版本、收藏与阅读历史分组，按父项顺序选择变动，独立预算单包和回执。
- [x] `9d9af55` 已登记文件的双向核对、旧版有序指纹回退、内容变更提示和云端凭据隔离。
- [x] `aae3e77` 冲突筛选与分页，整轮确认统计，长标识回执边界验证。
- [x] `2575724` 合并前核对未来本机记录与回执容量，防止合并后无法回传。
- [ ] Apple 端运行 20 项界面用例。补两机真实密文传递、后台限时与大档案存储压力记录。

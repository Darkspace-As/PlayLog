## V12.11 · 2026-12-24 · 大书库分轮、双机核对与冲突筛选

`feat/book-prototype` 业务源码 `2575724cae616557f7a6cfd818c1f6f99f8d9ef5`。继续使用原 `BookLogRoot`、SQLite V9、BOOKLOGSYNC1 与宿主加密、后台授权合同。没有新宿主注入、网络权限或迁移。

- 自建作品、版本、收藏和个人笔记分轮传递，界面分别显示书库变动与笔记待发数量。同一版本本轮的轮次、时长与位置整体发送。已共享历史的修订和所有删除优先核对。单个必要历史组或回执超限时停止，绝不省略删除。旧端处理大档案仍可能受限，建议两端升级。
- 已登记的文件使用“核对本轮文件”只读检查本机收发方向。已发内容在本地发生变化时提醒勿再次传递。中断保存仍走“核对已保存的文件”，只有确认登记才推进轮次。两者都沿用原加密输入。
- 收到大批变动时可按未处理、已选择、删除、阅读历史或笔记筛选。合并前显示整轮受影响数量，仍有未处理决定时无法提交。删除需要显式确认。
- 预计本机投影最多 50,000 行。单包原文、回执各不超过 16 MiB。合并计算新增、删除及另存笔记后的键空间，超限停止且不发布恢复副本。容量边界详见[实现记录](RESEARCH.md)和[合成测试](TEST_REPORT.md)。

---

## V12.10 · 2026-12-24 · 长笔记分轮、保存中断恢复与 Reeden 拒绝访问保护

`feat/book-prototype` 源码 `d51d6bc8e17bcd449df32890b58265cf3f90e840`。沿用原 `BookLogRoot`、SQLite V9、BOOKLOGSYNC1、BOOKLOG1 和宿主加密回调。宿主无须注册新能力。

- 个人笔记自动分轮，单个交换原文仍最多 16 MiB。每次只登记实际发送的内容。作品、阅读历史和删除必须放在同一轮，超过容量时停止。自建书库投影仍最多 50,000 行。首次双端配对和后续手动回复沿用原来的顺序，接收回传后继续下一批。旧客户端处理不了较大的本地投影时需先升级两端。
- 手工保存中断时，进入“设备间同步”重新选择原文件，确认后才能交给对端。密文需用原密码解锁。没有生成文件或校验失败时可以放弃这次保存，旧文件不再使用。核对期间 `BookLogCloud.step` 等待，授权未额外扩大。历史备份不包含待登记信息。
- 已保存的 Reeden 连接收到 HTTP 401 或 403 后，前后台自动读取均暂停，`BookLogBackgroundRefresh.authorization` 返回 `false`。原授权和手动入口保留。修正权限后手动同步成功只恢复已开启的自动检查，仍沿用 `authorizationDidChange` 通知。锁屏、暂时不可读和无授权的处理顺序不变。
- 下一步对照[测试记录](TEST_REPORT.md)，在 Apple 设备检查文件供应商中断、后台到期、多窗口显示、蜂窝限制和大档案内存压力。保留[研究记录](RESEARCH.md)中的格式与权限边界。

---

## V12.9 · 2026-12-24 · 大书库增量、旧配对保护与恢复空间

`feat/book-prototype` 源码 `79a5f7688b02a50799a0f0a5ef7620988c756fdf`。继续使用原 `BookLogRoot`、SQLite V9、BOOKLOG1、加密备份和换机文件格式。上一节版本的密钥用途和宿主注入方式不变。

- 宿主监听 `BookLogCloud.pairingRevoked`。主线程只在手工断开成功提交后发布，`object` 是根 `databaseURL.standardizedFileURL`，即使操作发生在恢复档案中。收到后应立即停止相应在途任务并冻结旧授权，保留明确清除入口。通知不持久化，重启和每次写入仍要验证绑定。没有向另一台设备或服务器发送撤权请求。
- 在原档案断开后，曾用的首轮文件不能重新配对。另一端也要手动断开，服务器访问凭据需用户另行撤销。备份不会带走本机回执或旧身份标记，切勿在恢复档案中信任未知旧文件。
- 已保存的 Reeden 连接增加“自动检查允许蜂窝网络”。沿用旧连接允许蜂窝的行为，自动授权仍需用户主动开启。手动核对独立可用，撤销已保存连接后，进行中的读取不得在本机落库。
- “我的 → 连接与导入 → 备份与恢复 → 本机档案与切换”可下拉更新主文件大小。容量不足时保留历史副本，用户核对设备储存空间后可重试。手工合并、创建备份、验证备份和启用副本均有预检。见[实现说明](RESEARCH.md)和[本轮测试](TEST_REPORT.md)。

---

## V12.8 · 2026-12-24 · 独立备份保护、重读核对与授权复查

`feat/book-prototype` 继续使用原 `BookLogRoot` 和 SQLite V9。备份 `37fd45c16d78eb32d622c7b1aa48b6b1c79f2203`，重读恢复 `235de7d9570ee946e36a78b19b7118fe79b5ccad`，自动授权复查 `6802f09c99673f47d5a9a4961ae9bed74ca75f65`。

- 宿主给 `\.bookLogBackupProtection` 注入独立 `.bookBackup` 用途的 `BookLogExchangeProtection`。禁止将同步信封提供者当成备份提供者。完整 BOOKLOG1 原文最多 64,000,000 字节，外层增加 60 字节，以 `BookBakLocked/1\n` 开始，后缀 `.bookloglock`。原有明文备份需要独立确认。独立宿主默认无加密提供者。
- 已接入的前台 WebDAV 自动刷新需要与当前档案匹配。旧连接未携带此授权时保留凭据及手动同步，用户核对后可重新开启。后台授权独立保留。两种自动检查在 iOS 落库前均会无交互读取当前连接并复核授权。
- 并行重读默认阻止自动合并。进入“接收同步文件”手工核对，符合条件才能逐项确认同一轮次。手工完成新一轮后需重新配置云端。具体条件见[技术说明](RESEARCH.md)。
- 原生标识 `book.backup.create`、`book.backup.encrypt`、`book.backup.password`、`book.backup.confirm`、`book.backup.submit`、`book.backup.restore`、`book.exchange.sameRound` 与 `book.sync.foregroundConsent`。参见[用户流程](../../ios/Modules/BookLog/README.md)与[测试报告](TEST_REPORT.md)。

---

## V12.7.1 · 2026-12-24 · 自动合并前的本机空间检查

`feat/book-prototype` 源码 `7722b5e39ba27b7fb961eaf55dbf6562c8ab5db4`。四个宿主调用保持不变。宿主收到 `BookLogCloud.StorageIssue` 后提示检查设备储存空间，再由用户重试。磁盘容量与估算结果仅限本机，不要拼入请求或遥测。设备间同步页会显示当前配对累计生成的自动副本数、空间警告和本机档案入口。没有固定份数上限，也不自动清理档案。

SwiftPM 的 BookLogCore、BookLogUI 目标分别加入隐私清单，必须保留资源打包。Linux 输出已核对，Apple 平台仍须检查实际 Archive 和隐私报告。详情见[预算与理由](RESEARCH.md)、[测试报告](TEST_REPORT.md)。下节沿用原宿主合同。

---

## V12.7 · 2026-12-24 · 已配对自建书库的自动增量交换

分支 `feat/book-prototype`。业务实现 `cd73b2c501a23fc88f9f5443e0b7f56d05ed0325`，授权及重试加固 `d9da5fc27c16a1819f6e5036fd001bebf66eec2a`。保留现有根构造参数、SQLite V9、手动收发格式及 BOOKLOG1。既有 Reeden WebDAV 连接无写入权限，也不会自动用于自建书库。

### 给宿主

宿主通过 `.environment(\.bookLogCloudSupported, true)` 显示配置提示。独立 DevHost 默认隐藏。BookLogUI 的 `BookLogCloud` 提供四个主执行器异步方法，传入的 `databaseURL` 始终指向 `BookLog/Database/reeden-staging.sqlite`，模块自行解析活动档案。摘要位于 `BookLog/Automation`。

| 方法 | 宿主使用方式 |
| --- | --- |
| `binding(databaseURL:)` | 用户首次设置时只读校验，要求两端已完成一轮手工往返。将返回的 Data 与授权 UUID 和连接信息一同保存于宿主的受保护凭据项。后续检查复用同一份绑定。 |
| `validate(databaseURL:binding:)` | 轮询前检查档案、来源隐私、配对、人工轮次。返回 false 时暂停旧配置。 |
| `step(databaseURL:binding:incoming:authorize:)` | GET 成功并解密后传入原始数据，只有确认远端不存在才传 nil。结果 nil 表示等待，返回 Data 时应在内存加密。传入可同步抛错的实时授权检查，确认连接仍相同且未过期、未撤权。检查可能在非主线程和 SQLite 事务内执行。 |
| `validateOutgoing(databaseURL:binding:data:)` | 加密完成后，条件 PUT 之前，传入同一份明文。若返回 false 则丢弃待发结果。宿主仍须检查最新授权、任务取消和云版本条件。 |

每次最多一次 GET 与一次条件 PUT。禁止将下载失败当作空文件。冲突、删除、无法确认的前驱或档案变化时，宿主冻结并允许用户取回密文。手动收发新轮次后重新授权。授权变更不可触发后台重绑。读取已送达的包与新授权重发旧内容的差别见[协议说明](RESEARCH.md)。[模块 README](../../ios/Modules/BookLog/README.md)列出恢复操作和磁盘空间注意事项。

### 尚待验收

宿主单独记录实际加密、HTTPS、条件写、调度和撤权检查。模块未测试私人云服务。Apple SDK、真机后台任务、系统文件提供器、低磁盘、两端锁屏与大档案长期同步仍待验证。见[测试报告](TEST_REPORT.md)。

---

## V12.6.1 · 2026-12-24 · 同步文件的可选密码保护

`feat/book-prototype` 源码 `55367fdc305e8ca2df8e7848834d05350748c414`。保留 BookLogRoot 根签名、SQLite V9、BOOKLOG1 和自建书库的内部交换协议。以下 V12.6 明文说明适用于旧文件与无保护能力的独立宿主。

- 宿主通过 BookLogUI 的 `.environment(\.bookLogExchangeProtection, provider)` 注入 `BookLogExchangeProtection(seal:open:recognizes:validPassword:)`。两个数据处理函数接收 Data 与 NFC 密码，允许抛错，须可在非主线程运行。识别和密码规则检查应轻量且无需交互。额外文件开销上限 80 字节。
- 支持的宿主默认加密。关闭后仍须单独确认明文导出。独立 DevHost 不注入，沿用明文确认。加密文件仅能由兼容宿主解锁。旧明文文件仍可按原规则预览。
- 验收入口为“我的 → 连接与导入 → 设备间同步”。可用标识 `book.exchange.encrypt`、`book.exchange.password`、`book.exchange.confirm` 和 `book.exchange.submit`。在两台设备核验首次发送、错误密码重试、明文回传、取消、切到后台和修改档案。只在发送方明确提示保存成功后传递文件。详见[测试报告](TEST_REPORT.md)。

---

## V12.6 · 2026-12-24 · 设备间文件同步与恢复

分支 `feat/book-prototype`。当前源码 `dbc77252e844c0c0f688be1fb5d4b4851f9d028a`。根参数、后台调度接口、V9 和 BOOKLOG1 兼容范围保持不变。原始应用继续自行管理数据库和授权。宿主无需为设备间同步新增系统任务、联网权限或公共文件夹。

1. 我的 → 连接与导入 → 设备间同步。首次选择一端创建文件，待本机确认保存后在另一端接收，核对内容并确认信任。之后两端轮流收发。只交换自建作品和它们的版本、阅读轮次、手工记录、收藏、书签与个人笔记。来源关联内容不交换。文件为未加密的 `.booklogsync`，请使用可信文件位置。
2. 每次接收先预览，所有删除和同时编辑均须逐项决定。笔记冲突可以保留两份。并行创建的不同轮次不按相同编号自动匹配。遇到无法安全合并的历史时两端分别保留，先核对记录。写入前创建的副本可在结果页切换，也可从“备份与恢复 → 本机档案与切换”选择。切换时保留当前档案，独立副本没有旧配对和授权。
3. 若系统已保存文件但本机确认失败，或保存时应用中断，先看本机轮次。没有显示已发送就不要传递该文件，重新生成。若显示等待回传，可在相关记录未变时选择“补存本轮文件”。如涉及记录已变，不会重新导出旧内容。若无法找回文件，先分别备份，再在两端断开重配。断开仅清本机配对，不能撤回已交出的文件。重新配对不会推断此前的删除，需复核对端保留的旧记录。
4. Linux 测试构建额外使用系统 OpenSSL 3。Apple 构建使用 CryptoKit。无正式签名或设备验收。见[测试报告](TEST_REPORT.md)与[协议说明](RESEARCH.md)。

---

## V12.5 · 2026-12-24 · 独立授权的后台读取

分支 `feat/book-prototype`。后台授权与同步核心 `89f2df6a2769526f42345cdff0a88c0d37a70f17`，宿主适配与界面 `b7783ff4996ca69d1b2f3d97ff43ac0e3dfdfcf2`。保留 `BookLogRoot` 构造参数、SQLite V9、便携备份 BOOKLOG1 及原阅读摘要协议。

### 宿主接入

1. 能调度后台任务的宿主，在 BookLog 根注入 `.environment(\.bookLogBackgroundRefreshSupported, true)`。无调度能力时默认隐藏授权选项。自动暂停仍注入 `.environment(\.bookLogAutomaticRefreshAllowed, allowed)`。隐藏窗口继续传入非活动场景状态。
2. 主线程监听 `BookLogBackgroundRefresh.authorizationDidChange`，无账号、路径或密码载荷。检查宿主开关和模块是否启用后，用独立原始档案路径调用 `authorization(databaseURL:)`。true 表示当前档案和连接已授权，false 表示不应调度，nil 表示暂时不能判断。不得把 nil 视为新授权。
3. 系统唤醒时复查宿主限制，调用 `await BookLogBackgroundRefresh.perform(databaseURL: url, readingDigestChannel: channel)`。使用与界面同一份阅读摘要通道。系统任务到期、宿主暂停、停用模块时取消外层 Task。未获得授权时不得主动调用外部服务。
4. 结果 `.updated` 表示有新增、修正或待处理冲突，`.unchanged` 表示无变化。`.skipped` 包含未授权、已有任务及同档案冷却。`.unavailable` 表示设备锁定或暂时无法读取凭据或档案。`.failed` 需核对同步情况。`.cancelled` 包含过期、撤权和主动停止。适配器通知活动窗口刷新，非活动窗口恢复时走既有重新加载逻辑。

### 用户操作

在“我的 → 连接与导入 → WebDAV 备份同步”保存当前授权连接，再单独确认“允许系统后台检查”。系统安排时机，锁屏时不读取，前台和后台共用相同的已授权文件及增量回执。关闭后台选项不撤销连接，撤销整个连接同时移除该项权限。不同档案须分别授权。大备份在前台手动同步。详见[测试报告](TEST_REPORT.md)与[研究记录](RESEARCH.md)。

---

## V12.4 · 2026-12-24 · 授权前台检查与备份核对

分支 `feat/book-prototype`。核心 `c7ed40c7441e05544e925a09d3c09b0efa4d50b0`，界面 `a951681bbdd7b43258e2fa9dfae86badcf2804a1`。保留原 `BookLogRoot` 构造参数、数据库 V9、BOOKLOG1 和阅读摘要接口。只在 BookLog 自己的根上设置 `.environment(\.bookLogAutomaticRefreshAllowed, allowed)`。默认允许模块自行检查授权。宿主暂停时保留连接并允许手动同步。隐藏窗口继续传入非活动 scenePhase。

1. 我的 → 连接与导入 → WebDAV 备份同步。明确确认同一书库、选定有权访问的 HTTPS 备份，首次可只读一次。保存连接后可选择进入时刷新，再开启前台每 15 分钟检查。旧连接不会自动获得持续前台检查权限。
2. 在同步页核对进度、最近尝试、上次成功及冲突。服务器缓存异常时使用“重新下载并核对”。撤销连接会停止该档案的同步，移除本机连接及回执，保留已写入的书架和历史。
3. 通过本地文件导入时先比较变化。档案已变更、窗口隐藏、切换连接或切换档案后重新选择备份。若书库完全无共同书籍，应优先使用单独档案。来源身份不能仅凭 ID 核实。
4. 证据见[测试报告](TEST_REPORT.md)。Apple SDK、真实 Keychain、锁屏、实际账户、跨窗口及原生界面仍待验证。本次未发起远端任务。

---

## V12.3.1 · 2026-12-24 · Reeden 本地检查器

最近的检查器与脚本提交 `c7fc77e3e26027668b850d22384ee087fa50a254`。请用 `python3 -B Tools/verify_reeden_check.py <检查器路径>` 执行 13 个离线用例。无需传入任何个人备份。CLI 和 127 项 XCTest 证据见[测试报告](TEST_REPORT.md)。未改数据库、App 根、宿主或真实导入协议。

---

## V12.3 · 2026-12-24 · 阅读日历、重读与档案保护

分支 `feat/book-prototype` 最新功能提交 `0d3bda6fe0fe7add244673cccc972e061fd0f197`。前一轮的 `BookLogRoot` 参数、BOOKLOG1、V9、摘要接口和目录约定不变。最新入口见[模块 README](../../ios/Modules/BookLog/README.md)。

1. 档案 → 阅读日历 → 选取日期，可查看当天来源排行、手工详情及读完轮次。年度回顾支持切换统计口径，月度详情进入具体月份。
2. 书架 → 已结束轮次 → 最近一轮 → 撤销本次结束。核对历史、书签及统计联动。若是重读，请从版本页开始新的个人轮次。
3. 同一来源 ID 出现不同有效 ISBN 时，复核冲突。新版本不能覆盖旧作品。来源隐私保护会暂停获取历史和记录详情。
4. 恢复预览保留原始选择。两个协调器激活不同预览只允许一份成功。宿主继续维持单写入进程。用户主动创建的未加密分享文件可显式移除。独立校验仍使用 `PortableBackup.unpack` 及 `ReedenStore.stageSnapshot`，调用方管理其隔离目录。
5. [测试报告](TEST_REPORT.md) 已记录可执行命令和证据。原生设备、真实授权及组合恢复验收仍由总控协调。

---

## V12.2 · 2026-12-24 · 授权同步、阅读历史与多窗口

当前源代码 `95d941c7df028aa7f7fe48e9b062ee12dbc12692`，分支 `feat/book-prototype`。不改变 `BookLogRoot` 参数与 V9 数据。模块的 [README](../../ios/Modules/BookLog/README.md) 提供实际入口。

1. 宿主独立校验便携包时，先用 `PortableBackup.unpack` 在专属临时目录提取，再用 `ReedenStore.stageSnapshot(from:directory:)` 对单文件复制件做只读校验。调用方清理临时目录，禁止直接替换活动库。
2. 同一档案的所有场景传入相同原始数据库 URL 和相同的 `ReadingDigestChannel` 专属目录。模块隐藏时继续传入 inactive。快捷指令只读取有效摘要，宿主负责启用状态及设备权限。不要将 Widget 或 App Intent 设为摘要写入者。
3. 窗口间共享每档案的前台节流。用户改变服务器、凭据或目标备份时先撤销连接。如更换书库，新建独立本机档案。保护状态变化会关闭旧窗口中的旧详情与预览，重新加载当前档案。
4. 原生验收覆盖双窗口先后切换、摘要撤权和重授、来源转私密、窗口失活取消、备份预览与历史跨月检索。详见 [测试报告](TEST_REPORT.md)。

---

# Handoff

Scope B, BookLog only. Current observed integration SHA 3529fbe899ba8052b5ba6f64b752bb1b5ea92e94 is NOT the approved contract baseline. Contract 404 at check. feat/book not found. This archive is an isolated prototype, not a git commit or official source checkout. No remote modifications.

Next session: recheck repository, contract and exact SHA from controller, branch ownership/history, PRs, tags, workflow triggers and independent worktree. Create feat/book only from approved SHA. Confirm directory names then copy reviewed prototype and docs into owned paths; do not blindly overwrite any existing files. Do not modify public host/config or other apps. Review Swift tools and SQLite wrapper compatibility on macOS before integration. Commit only authorized scope and check workflow triggers before push. PR target integration/multi-app.

Blocked: user reader identity/version, sanitized sample, real format mapping, actual iOS build and contract. Native SQLite prototype has only daily snapshots and raw JSON, no session model, cross-source aggregation, backup/restore, actual authentication/transport, XML parsing or user-facing UI. DevHost not implemented. No private data, credentials or real account fixtures. Do not claim automatic Reeden support until sample and read-only live checks pass.

## V2 superseding status
User confirmed Reeden. Real .red backup structure and selected statistics validated locally; this is schema research only, not a production decoder. Do not request original sample again if still accessible, and do not place it or screenshots/identifiers in repo. See RESEARCH for schema and PLAN for priorities. Next build B02a with synthetic fixture, strict allowlist, safe nested ZIP and optional field handling; compare real sample locally with aggregate-only receipts. Need a second test snapshot and nonempty reread history to validate merge/deletion semantics; actual cloud provider/path still unknown. No need for credentials in chat. Recheck actual controller baseline and native environment before creating branch/DevHost. No public files changed, no CI, release, signing or main merge.

## V3 handoff

Use this source-only bundle as isolated pre-contract work, not as a Git baseline. Integration HEAD observed 3529fbe899ba8052b5ba6f64b752bb1b5ea92e94, not approved contract SHA. MODULE_CONTRACT.md 404, feat/book exact search empty. No remote changes. On authorized contract, verify paths, ancestry, workflow trigger restrictions and independent worktree before applying the reviewed changes. Do not push until permitted without remote CI; never copy real backup, notes, screenshots or database. Core tests passed Linux; run Xcode 26 compile/UI tests before claiming native visuals. Next: account-selection and privacy/deletion semantics; full normalization, conflict review, real WebDAV verification; native compile/preview and interaction regression. Do not ship the development @main in the production shell.

## V4 handoff
Use V4 source-only archive, not V3. New observed integration HEAD 17c6eaa2786b09fcf62d55198266b401e663dd28, not approved baseline; MODULE_CONTRACT.md 404, feat/book exact search empty. Recheck official contract and worktree before any formal branch; no shared changes. Preserve v3->v4 migration and additive enrichment tests. Current API `BackupSynchronizer` only user-selected `.red` GET; never present this as actual Reeden live cloud directory sync. Need real authorized sync layout and second changed backup; Keychain/consent/revocation/background scheduling and multiple-source UI pending. Stage recovery is not a restore into the active database; avoid manually copying live WAL files. Test Xcode and genuine native glass/nav before device claim. Prioritize normalized work/edition, manual entry, repeat rounds, privacy/deletion, conflict resolution, covers and complete statistics, then integration. Do not upload private sample, evidence with real counts, or credentials.

## V5 handoff — current source checkpoint, NOT approved for total merge
Use V5 source archive, preserve V4 as checkpoint. Rechecked integration HEAD 17c6eaa2786b09fcf62d55198266b401e663dd28; MODULE_CONTRACT.md 404; exact feat/book search empty. No formal base SHA, no upstream working tree or commit/PR. Do not treat this local source as the controller contract. After controller publishes exact contract and ownership, check repo/worktree/branch/PR/workflows then place reviewed module and docs only in approved directories, target integration/multi-app. Do not touch game/film/host/public configs or trigger CI/signing/distribution. DevHost @main is separate, never embed it in production.

Core V5 validated: import and repeat on actual backup (in memory), source projections, manual rounds independent of source history, V3/V4 migration, annual aggregation/coverage, bounded cover payload, archive recovery and switch-back, config/throttle, previous mock DAV and scale. Apple native UI source parse only. Highest gates: Xcode 26 SDK typecheck/build and actual navigation/Liquid Glass/Keychain/file-provider validation, verified live authorized .red endpoint/actual Reeden cloud sync layout and update behavior, private/deleted and historical-round handling, complete conflict/record editing and remaining user-facing B-scope, formal shell contract and integration regression. No private input, notes, screenshots, real database, credentials or raw personal counts in the bundle. Never claim merge-ready before those relevant gates pass; controller and user separately authorize integration/CI/release.

## V6 handoff — current checkpoint, NOT merge-ready
Use V6 instead of earlier source bundles. Start/end remote check: integration HEAD 17c6eaa2786b09fcf62d55198266b401e663dd28, MODULE_CONTRACT.md 404, exact feat/book search empty. Still no formal base, remote changes, worktree/PR, CI or distribution. Controller must provide the real contract and exact SHA, module path ownership and capabilities. Native root entry is `BookLogRoot(databaseURL:allowExternalConnections:)` in BookLogUI; not an implementation of the unpublished shell interface. Host supplies a dedicated BookLog database URL; test-only flag disables external connection load/save/revoke/network. Keep standalone DevHost @main and UITests separate from product host. Review all changes, check existing branch/PR/worktree/workflow triggers, then transfer only approved module files and docs/book; do not add Evidence or user sample without review. PR target integration/multi-app.

V6 source includes editing, personal notes, conflict resolution for limited same-ID visible fields, identity-change protection, cancellation checks, per-connection ETag scope, V4/V5/V6 restore and a native UI test target. Linux 54/54 tests incl synthetic scale; real authorized backup in-memory repeat PASS; Apple UI syntax parse only, no native UI or Keychain tests. Two XCUITest source cases not run; run them and confirm actual accessibility labels/tab hiding/navigation, then add fixture-based import, conflict, editing and recovery UI coverage. Test mode uses disposable database + disabled external connections, no real data. Remaining blockers: actual Reeden cloud update/layout and authorized live read, second sample with round/deletion/private semantics, unsupported conflicts, portable backup checksum, cross-source identities, host-dependent shortcuts/widgets, native compile/visual/device tests, and formal contract/branch. Do not mark total merge-ready yet. No private file or account data in archive.

## V7 handoff — latest source checkpoint, NOT merge-ready
Use V7 rather than V6. Start remote check integration HEAD 17c6eaa2786b09fcf62d55198266b401e663dd28; formal MODULE_CONTRACT.md 404; exact feat/book empty. No formal base, upstream commit/PR, remote CI or distribution. User authorized isolated development; controller must publish actual contract and SHA before branch creation. Native root stays `BookLogRoot(databaseURL:allowExternalConnections:)`; never embed DevHost @main in product host. Confirm path ownership, ancestry, worktree, PRs and workflow triggers, then transfer reviewed module + docs only. Never transfer original user backup, private evidence, secrets or DB; PR target integration/multi-app.

V7 includes v7 migration/smart shelves, source-specific facets, annual aggregate share text, CRC32 portable archive, explicit unsupported source privacy/deletion warnings. Legacy V4–V6 standalone SQLite recovery retained. Portable archive unencrypted and not authenticated; only accidental-corruption checksum. Prior data stays on privacy rejection, not auto-hidden/deleted. 62 Linux tests incl scale, actual backup in-memory repeat and filtered totals PASS, syntax-only iOS parse. Three UI cases unexecuted. Remaining gates: genuine authorized live Reeden sync and update/round/deletion/private semantics; native SDK build/UI, Keychain and file-provider testing, device visual Liquid Glass; optional static booklists, relationship graph, full theme layouts, report poster, host shortcuts/widgets; formal contract/branch/PR and integration regression. Do not mark total merge-ready without these required verifications.

## V8 handoff — latest checkpoint, NOT merge-ready
Use V8 instead of V7. Integration HEAD 17c6eaa2786b09fcf62d55198266b401e663dd28; contract 404 and exact feat/book empty at start/end. No remote writes or upstream branch/commit/PR. Standalone root signature unchanged; controller to approve exact base, module paths, lifecycle/switch/backup capability interface and extension ownership. Once published, verify ownership/ancestry/PR/worktree/workflows, transfer reviewed BookLog package and docs/book only, keep DevHost @main and synthetic fixtures out of product target. Do not import private evidence. PR to integration/multi-app; no remote CI/signing/release without separate authorization.
V8 uses existing v7 schema. Graph preserves scoped IDs/direction and bounds the visual focus; prior relationship list remains. Aggregate-only annual image poster source and home presets added. Test-only synthetic fixture and isolated preference storage added to standalone host; five UI test source cases not run. 67/67 Linux XCTest including scale, actual backup in-memory graph and annual projection PASS; iOS syntax parse only. Actual Apple SDK compile, native liquid glass/nav/render/share, Keychain, file provider, real authorized Reeden live data and source privacy/deletion/reread semantics remain unverified. Previous archive may remain visible on privacy rejection. App Intents, WidgetKit, background scheduling and production entitlements require controller capability agreement. Do not claim ready for total merge without actual required gates.

## V9 handoff — pre-contract, NOT merge-ready
- Continue from the V9 source archive and its evidence, not V8. Contract fetch 404; observed integration SHA 17c6eaa2786b09fcf62d55198266b401e663dd28 at start/end, exact feat/book absent. No remote changes/CI/IPA. Do not invent or rebase onto a formal contract.
- Root keeps `databaseURL` and `allowExternalConnections` defaults and adds optional `readingDigestChannel: ReadingDigestChannel?` and `onReadingDigestChange: @MainActor () -> Void`; module-owned optional hook, not production contract. No channel: disabled UI, no file IO. Dedicated local DevHost shortcut channel only; test mode uses disposable explicit test channel, never normal DB/digest. DevHost app entry point remains isolated.
- See DevHost/WidgetPrototype/README.md for controller decisions: shared directory, extension target + sole widget entry, entitlement + Info.plist key, native verification, callback for timeline reload. This template isn't registered. Production App Intents and background scheduler need explicit approval/metadata and lifecycle contract. Never share SQLite, Keychain or full payload with extensions.
- Accept only opt-in summary values; confirm OS lock/backup exclusion and stale/widget cached display, restore consent not transferred, native system shortcut discovery/authorization and no cross-archive data. If disk revoke fails, surface failure, and do not claim instant widget clearing. Old source archive may remain visible after unsupported privacy state. Real Reeden live sync, native full test, controller baseline and PR remain blockers; no merge authorization or claim.


## V9 final reviewed checkpoint
Use BookLog-V9-reviewed.zip (reviewed checkpoint) instead of the earlier V9 archive. Host channel helper fixed; strict field whitelist test added. Final 75 core tests pass. Channel is optional; widget source remains unregistered. Production app group, widget/intent registration, background policy and controller contract still require explicit agreement. No private data transfer. NOT merge-ready.

## V10 current handoff — not merge-ready
Use V10 source-only archive over V9. Integration HEAD at both checks: 17c6eaa2786b09fcf62d55198266b401e663dd28; MODULE_CONTRACT.md returned 404, feat/book absent. No remote modifications, checkout, commit or PR. Root `BookLogRoot(databaseURL:allowExternalConnections:readingDigestChannel:onReadingDigestChange:)` remains a local API, NOT an implementation of a published contract. V7 schema unchanged.

Controller checklist: (1) publish contract, exact base SHA and module paths; (2) verify ancestry, existing PRs/branches, worktree and CI triggers; (3) place only reviewed owned module code and docs, never real backup or secret, exclude DevHost @main from production; (4) configure host database path, module-switch capability and App Group/intent/widget permissions only with approval; (5) run Xcode 26 typecheck/build/XCTest and navigation/glass/file-provider/Keychain/real-device checks, including directory picker select/cancel/error and editing credentials without reusing old authorization; (6) authorized live DAV verification with selected backup and updated sample, no assumed Reeden cloud tree; (7) assess unsupported private/deleted/round source semantics, then reviewed module PR to integration/multi-app. Do not declare total merge ready until relevant gates pass. No CI/signing/release without separate authorization.


## V11 — current checkpoint
V11 supersedes previous status. Use BookLog-V11-handoff.zip as source-only review candidate. See FINAL_READINESS.md for exact test evidence, boundaries and owner-specific gates. Integration HEAD 17c6eaa, contract 404, feat/book absent at both checks; do not create branch until controller publishes approved SHA. Do not claim merge-ready.

## V12 · 2026-12-24 · 当前接续点

沿用 `feat/book-prototype`，以最后功能提交 `cfbae821b948b5d705f7f3cc6148bbc60d2452b0` 为准。总控基线 `663a19e09f001c22f4b0e5a4c9026f57d798c628`。V11 归档及证据保留。

- 从本地包 BookLog 链接 BookLogUI。传入 `BookLogRoot(databaseURL: URL.applicationSupportDirectory.appending(path: "BookLog/Database/reeden-staging.sqlite"), presentSwitcher: present)`。切换回调在阅读页、我的、保护与故障页可用。按场景保留 tab。宿主隐藏根需下发 inactive。独立 DevHost、合成夹具、Widget 原型和 CLI 不进入宿主目标。
- 独立偏好 booklog.*，Keychain 服务 app.darkspace.booklog.webdav.v1，账号按本机档案隔离。只有主动保存并开启自动刷新才前台读取所选 .red，15 分钟防抖。未注册后台调度。摘要通道默认缺省。
- 书架 → 自建书籍与版本 → 新建书籍可选择 EPUB 并核对资料。作品与版本 → 收藏作品，具体版本 → 在读轮次 → 记录页码或章节。独立月报位于档案。我的 → 连接与导入 → 备份与恢复，原档案保留，恢复切换独立副本。V9 备份不可交给旧版应用打开，升级前保留原版快照。
- [测试报告](TEST_REPORT.md) 和 [任务看板](TASK_BOARD.md) 记录验证范围。所有推送和集成由总控在复查最新远端分支及触发条件后操作。不应把 Linux 核心通过视作原生或真实来源验收完成。

## V12.1 · 2026-12-24 · 在线书目检索

最新功能 `8702e8c806b8ca5765238ac595a333929188a2d2`。书架 → 在线查找书籍 → 输入书名或 ISBN → 查询 Open Library → 选择版本 → 核对资料 → 确认添加作品与版本。若关闭外部连接，此入口不显示。服务异常仍可打开自建书籍和 EPUB 预览。既有作品不被替换。手工修改版本标签且不保留 ISBN 后无法保证再次识别同一版本。

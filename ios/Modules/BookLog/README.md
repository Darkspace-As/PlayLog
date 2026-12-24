# BookLog · 阅读档案

当前源码包含独立书架、用户主动发起的 Open Library 标题与 ISBN 检索、EPUB 资料预览、阅读轮次、页码与章节、收藏、个人笔记、Reeden 备份导入、授权 WebDAV 读取、月报和年报。BookLogUI 提供宿主切换回调，独立开发宿主仍可使用。SQLite V9，便携备份 BOOKLOG1。运行入口及验证限制见[最新交接](../../../docs/book/HANDOFF.md)和[测试报告](../../../docs/book/TEST_REPORT.md)。

## 设备间传输和保存中断

- 两台设备轮流收发。作品、版本、阅读历史、收藏和笔记较多时会自动分轮。收到对端回传后再发送下一批。同一版本的阅读历史变动保持完整，必要历史组或回执超限时请先保留独立备份。每次只登记本轮已发送的内容，期间的本机修改会重新核对。每个同步原文最多 16 MiB，自建书库投影最多 50,000 行。
- 已登记过的文件可在“设备间同步 → 核对本轮文件”确认本机发出或接收方向。该操作不导入文件，不能证明另一台设备已收到。若提示本地内容已变，请勿再次传递旧文件。
- 接收时可按未处理、已选择、删除、阅读历史或笔记筛选。最后的确认数量覆盖整轮，检查已同意删除的条数后再提交。
- 如果保存后应用退出，请先在“我的 → 连接与导入 → 设备间同步”核对原文件。加密文件使用原密码。核对成功并确认登记后再交给另一台设备。如果没有生成文件或内容已经变化，请放弃这次保存，重新生成。放弃不会移除外部文件，旧文件不要再传递。
- 已保存的 Reeden 连接遇到服务器拒绝授权时会暂停自动检查。核对服务器权限后点“立即同步”。手动同步成功只恢复已经授权的自动检查。

## 本机档案与设备配对

- 在“我的 → 连接与导入 → 备份与恢复 → 本机档案与切换”查看当前档案、创建日期和主文件大小。下拉可刷新清单。主文件大小不含写入日志和缓存。
- 创建独立备份、恢复和接收有变动的文件都需要额外空间。提示空间不足时，在系统设置中检查设备储存空间。历史副本始终保留，不会自动清理。
- “断开本机配对”只在当前档案生效。另一台设备也需要主动断开，服务器权限需另行撤销。已分享的文件无法收回，恢复到新档案时只导入可信的新配对文件。

## 阅读与同步

- 从阅读首页或书架进入“在读轮次”，按版本继续记录章节、页码或阅读时长。档案的“手工阅读历史”支持按书名、版本或日期查询，月度回顾可进入当月明细。
- 在“我的 → 连接与导入 → WebDAV 备份同步”选择自己有权读取的 HTTPS 目录和 `.red` 文件。可单次读取，也可保存在本机并单独开启前台刷新。进入时刷新和前台每 15 分钟检查分别控制。关闭“自动检查允许蜂窝网络”后，前台和后台自动检查都会遵守此偏好。仍可主动发起手动同步，系统网络设置照常生效。宿主暂停自动检查时仍可手动同步。旧版自动授权缺少档案身份时，请先核对服务器和文件，再重新打开前台自动刷新。更换服务器前请先撤销连接，其他书库建议另建档案。
- 宿主支持时，保存连接后可单独开启“允许系统后台检查”。默认关闭，系统安排时间。设备锁定时跳过，超限时请在前台同步。关闭该选项保留手动同步和已导入书架，更换连接或恢复副本需重新授权。
- 本地导入会先显示预计新增、更新、冲突和跳过的条目。档案有变动时需重新核对。
- 同步页显示传输和核对进度、最近成功时间、冲突和脱敏日志。服务端误报无变化时可选择“重新下载并核对”。断网时仍可查阅本地记录。来源出现未支持的隐私或删除状态会暂停展示，用户可新建档案或确认撤销连接后查看保留副本。
- 宿主提供快捷指令时，可显式开启本地阅读汇总。档案切换撤销摘要授权。系统交互和真实服务的验收范围见[测试报告](../../../docs/book/TEST_REPORT.md)。

## 在两台设备间同步自建书库

1. 进入“我的 → 连接与导入 → 设备间同步”。先在一端创建首个同步文件。等应用确认保存后，将 `.booklogsync` 文件交给另一台可信设备。宿主支持时默认加密。请使用至少 12 个字符的密码，并与文件分开传递。密码无法找回。独立开发宿主和手动关闭加密时，导出前需确认明文风险。
2. 在接收端打开“接收同步文件”。加密文件需在支持该格式的宿主中输入密码。解锁后逐项核对变动和删除。旧版明文同步文件仍可读取。冲突可选择保留本机或采用对端，笔记还可保留两份。首次连接需确认信任来源。
3. 接收完成后从该设备生成回传文件。两端轮流发送，后续只传差异。没有改动也可回传。只覆盖自建作品、版本及其阅读轮次、手工记录、书签、收藏与笔记。Reeden 相关记录和账号均不交换。
4. 合并写入前会生成独立副本，可以在结果页切换，或从“备份与恢复 → 本机档案与切换”找到。等待回传时丢失文件可尝试补存。若原记录已变更，先保留两端备份，再分别断开配对并重新连接。详见[数据边界与恢复](../../../docs/book/RESEARCH.md)。

### 两端分别开始了同一次重读

自动处理遇到轮次冲突时会暂停。取回文件后，进入“设备间同步 → 接收同步文件”。在“需确认”里核对书名、版本、阅读起止日期、两端的记录日期和时长。只有确属同次阅读才点“确认是同一次阅读”，书签不同时还需单独选择。合并后两端保留同一个轮次标识及双方的记录。手动处理后请重新配置云权限。若日期重叠、版本或状态不符，请分别保留两份档案，核对历史后再决定。

## 已配对书库的加密云同步

支持此功能的宿主可在两端各自授权，独立开发宿主保留手动收发。先完成上面的手工往返，让两台设备都达到第 2 轮。再从应用切换器进入“加密云同步”，两端选择同一个专用信箱。Reeden 备份仍然只读。不要将来源备份与此信箱共用。

- “已预留发送轮次”说明本机已准备好这轮内容。读回相同文件能确认已保存到云端，收到合法下一轮才表示对端已回传。没有改动时也可能回传空增量，让对端继续发送。
- 笔记冲突、待确认删除和异常轮次会停止自动处理。需要决定如何合并时，先暂停两端，在宿主取回加密文件，再从 BookLog 的“接收同步文件”核对。若有本机删除待送出，用手动收发让对端逐项确认。手动收发新轮次后需重新配置云端授权。
- 如云端已是旧轮次，保留远端文件和双方档案，核对配对后再为同步选择新的空信箱。未读回且原记录已变动时不会自动重建旧内容。若原记录未变，可通过“补存本轮文件”手动恢复。不要在同一轮同时操作手工收发和云同步。
- 每次实际合并前都会保留独立的本机档案。“设备间同步”会显示当前配对累计生成的自动副本数，可直接查看本机档案。没有业务变动的收件、重发和云端读回不会生成副本。空间不足或无法判断时暂缓自动合并，请在系统设置检查并释放设备储存空间，然后回到应用切换器重试。详细边界和未验证项目见[模块交接](../../../docs/book/HANDOFF.md)。

## 创建与恢复独立备份

1. 在“我的 → 连接与导入 → 备份与恢复”创建备份。宿主提供保护能力时默认加密。请设置至少 12 个字符的密码并重复输入。妥善保存密码，遗失后无法找回。
2. 点击“导出加密备份”另存 `.bookloglock`。若创建后档案已改变，请重新生成。独立加密备份支持最大 64,000,000 字节的完整 BOOKLOG1 文件。失败时不会降级为明文导出。
3. 无保护能力的独立宿主或更大档案仍可单独确认创建 `.booklogbackup`。明文包含私人阅读数据，请仅放在可信位置。
4. 选择备份文件，必要时解锁，核对预览后再启用。恢复会生成独立档案，保留原档案，不继承旧配对和同步授权。移除临时文件不会删除已经另存的副本。

## 按日期回看和纠正记录

- 档案 → 阅读日历。按原始日期查看 Reeden 日记录、手工补录与读完轮次。符号和辅助功能标签标明数据来源。点日期可查看当天书籍、补录和读完轮次。月内连续阅读按各来源正时长分别计算。
- 书架 → 已结束轮次。可按书名或版本查找，按读完、重读完成或弃读筛选。最近一轮误结束时，可确认“撤销本次结束”继续原轮次。真正重读时，从版本页另开轮次。
- 档案 → 年度回顾 → 月度详情。分别查看两类时长、阅读天数、读完和重读次数。点月份可进入月度回顾及阅读日历。
- 同一来源书籍编号出现不同有效 ISBN 时，远端同步整批停止。含关联历史的本地备份需分档导入，单独的书目信息可核对冲突。相互对应的 ISBN-10 与 978 开头的 ISBN-13 按同一版本处理。
- 恢复确认前若其他窗口已切换档案，请重新预览。

## 离线检查导入流程

从本模块目录运行，使用仓库内合成备份及程序临时创建的正反样例。检查器使用内存数据库，验证实际分类、作品、日记录、小时记录、年报、人物关系和摘要。无分类的合法备份也可通过。

```sh
swift build --product booklog-reeden-check
python3 -B Tools/verify_reeden_check.py "$(swift build --show-bin-path)/booklog-reeden-check"
```

命令行会输出汇总数值。不要把私人备份、命令输出或本机路径提交到仓库。

以下为原始历史检查点。

# BookLog V11 — isolated handoff candidate

Current authoritative status: [Final readiness / controller handoff](../../../docs/book/FINAL_READINESS.md). This is source-only, not an installable release or approved merge. Schema V8; privacy hold and isolated new archive; 87 core tests plus 1 actual synthetic TLS test passed. Real Reeden file read in memory, previous statistics/identity features verified. Native iOS SDK compilation and real cloud sync are not verified. `Tools/verify_native.sh` prepares local simulator checks on Mac; widget/background integration needs the controller. See the current V11 sections in the six development documents. Earlier sections below are historical.

---

# BookLog V10 — isolated pre-contract source checkpoint

Independent native iOS reading archive, not an installable release. Retains V8 functionality and V7 database schema: authorized Reeden backup import, work/edition/rounds, personal notes, conflict review, selected .red WebDAV read-only sync, smart shelves, statistics facets, backups, four native roots, six palettes, three layouts, character graph, annual poster and native iOS 26 Liquid Glass with system-material fallback.

## V9 increment
- `ReadingDigest`: opt-in, versioned, aggregate-only local snapshot. Date bucket/zone, generation and expiry timestamps, source seconds/words/book count and separately scoped manual seconds. Absent values stay unknown; never add hourly/source/manual totals together. Day buckets are source dates, not reconstructed sessions. A snapshot is fresh for at most two hours and only within its original local day/zone.
- `ReadingDigestChannel`: atomic bounded JSON, validated on read, disabled by default, no private titles/IDs/notes/credentials. The host chooses a module-owned directory. Switch/restore disables consent before the pointer changes; failures suspend the data, privacy-state rejection disables it. On iOS, dedicated directory excluded from backup and file complete-protection source; actual OS behavior not yet tested. If disk revocation fails, report failure; a cached value may remain until TTL/OS refresh.
- SwiftUI settings subpage `我的 → 快捷指令与阅读摘要` for explicit opt-in, refresh, revoke and last generation/expiry. The root accepts an optional digest channel and notification callback; no channel means no automation setting. This is not the controller's unpublished shell contract.
- `DevHost/DevReadingShortcuts.swift`: read-only AppIntent and AppShortcutsProvider in the independent app target, requiring local device authentication. It does not start Reeden, write the database or trigger syncing; it returns a recent authorized aggregate or a clear unavailable status. iOS compilation/Shortcuts discovery/execution unverified.
- `DevHost/WidgetPrototype`: small/medium WidgetKit display source and explicit integration proposal; not registered, no shared container/entitlements/production widget target. Cached timelines are not instantly revocable; do not promise real-time refresh or lock-screen privacy. No BGTaskScheduler registered.
- Eight new core tests and one isolated native UI test source. No schema change. No external data access from the intent/widget. All previous V8 functions retained.

## Verification
- `BOOKLOG_SCALE=1 swift test --skip-build -j 4` (after initial compilation): 75/75 XCTest on Swift 6.2.1 Linux including 160,000 synthetic rows. `swift test -j 4 --filter ReadingDigestTests` first six tests passed; archive-switch/backup test added for full regression. See Evidence/swift-test.log.
- `swift run -j 4 booklog-reeden-check /path/to/authorized.red`: actual in-memory repeat import and previous checks + last seven recorded source days' digest seconds/words/distinct books independently compared to input. Evidence/reeden-check-redacted.log contains PASS markers only; no real data included.
- `swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/BookLogUI/*.swift DevHost/BookLogDevApp.swift DevHost/DevReadingShortcuts.swift DevHost/WidgetPrototype/*.swift DevHost/UITests/*.swift`: syntax only, not Apple SDK typecheck. Six XCUITest source cases unrun. Widget source is excluded from the project spec.
- On authorized macOS/Xcode 26: `cd DevHost && xcodegen generate`; `xcodebuild -showdestinations -scheme BookLogDev`; `xcodebuild -scheme BookLogDev -destination 'platform=iOS Simulator,id=<verified simulator UUID>' test`. Verify native glass/navigation, App Intents metadata extraction/Shortcuts action and device authentication, consent/revocation, file protection, graph/poster/share, file provider and Keychain. Widget/production entitlements require controller approval separately.
- `python Tools/create_ui_fixture.py` recreates the synthetic test fixture. UI-test automation flag uses a disposable channel alongside the temporary test archive; normal data never used by tests. No real reader backup is included.

## Integration boundary
Integration head observed `17c6eaa2786b09fcf62d55198266b401e663dd28`; MODULE_CONTRACT.md returned 404; exact feat/book search empty at start/end. No remote writes, PR, CI, signing or distribution. Controller must publish exact contract SHA, ownership and extension capabilities; do not register DevHost @main in production. Formal transfer still needs independent branch/worktree and CI trigger audit. See docs/book/HANDOFF.md and DevHost/WidgetPrototype/README.md.

Selected .red backup GET/foreground refresh only; actual Reeden live cloud tree, source deletion/private and round semantics, native compile/device verification, real authorized DAV, widgets/background permissions and controller contract remain gates. Old archive can remain visible after unsupported privacy rejection; digest is disabled as a separate precaution. No live cloud or native validation claim. NOT merge-ready. No private backup, notes, screenshots, credentials or real database included.

## Final reviewed checkpoint
Fixed the standalone host's missing digest-channel resolver (test storage remains isolated), rejected unexpected JSON fields, and blocked automatic summary publication in the current process if revocation fails. The first full run was interrupted by the execution time limit after compilation; the complete rerun with `--skip-build` passed all 75 tests including scale. Reeden real-file check was rerun on the reviewed executable. Apple SDK typechecking remains unperformed. Widget timelines may display cached values until the OS refreshes them; no immediate revocation guarantee.

# V10 — WebDAV directory discovery and import reliability (current checkpoint)

V10 retains all V9 functionality and V7 database schema. It adds explicitly authorized, non-recursive WebDAV `.red` backup discovery (`PROPFIND Depth: 1`), safe same-origin direct-child validation, a native backup selection sheet, consent reset after changes to connection inputs, and preservation of conditional GET receipts for an unchanged saved endpoint/object/credential identity. Network response parsing is bounded to 2 MiB and 5,000 response entries; DTDs/entities, malformed XML, conflicting duplicates and out-of-scope paths are rejected or excluded. No arbitrary traversal, downloads on selection, upload, deletion or redirect. `BoundedLocalFile` reads selected files in chunks with size checks and rejects known symlinks/nonregular files; used by backup import, cover loading and the real-file verification CLI. File-provider/native runtime remains unverified.

Verification: `BOOKLOG_SCALE=1 swift test -j 4` 83/83 Linux XCTest, including 8 new cases; `swift run -j 4 booklog-reeden-check <authorized-backup>` PASS; iOS target syntax parse PASS (not SDK typecheck). See Evidence and docs/book. No production WebDAV connection or real Reeden cloud layout tested; discovery handles exported .red backup objects only. Integration HEAD 17c6eaa2786b09fcf62d55198266b401e663dd28; MODULE_CONTRACT.md 404 and feat/book absent at start/end. No remote edits, CI, release or signing. NOT merge-ready.

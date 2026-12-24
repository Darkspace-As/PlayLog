# Sources and evidence (2026-12-24)

Candidate Reeden not confirmed as user's iEDEN. Public docs:
- https://docs.reeden.app/sync_content : reading statistics, progress, notes and library are synced metadata.
- https://docs.reeden.app/sync_webdav : supported WebDAV configuration.
- https://docs.reeden.app/sync : own cloud sync needs premium entitlement; check actual installed version.
- https://docs.reeden.app/backup : complete ZIP backup and metadata backups; exclude private files and disable account/password sync for test sample.
- https://docs.reeden.app/book_statistics : per-book stats, daily/monthly history, chapters, historical reading cycles in UI; does not establish exported field format.
- https://docs.reeden.app/url_scheme : reeden://open_book?id=... and note links; ID can be copied through menu. URL scheme opens a book, not a read API.
- https://developer.apple.com/documentation/backgroundtasks/bgapprefreshtask : background refresh is system scheduled, requires host capability.
- https://developer.apple.com/documentation/Foundation/NSURL : user-granted security scoped file access.

No verified public third-party reading API or binary schema; no claim that WebDAV metadata can yet be decoded, especially if encrypted. iCloud private containers not accessible without entitlement. Real sample only with permission. No private sandbox access or credentials in git.

Next evidence: actual App Store link, version, test-book ZIP before/after a known reading interval, sanitized inventory, optional read-only test DAV folder. Preserve exact timestamps and original fields in local analysis; no real reading history in repository. Compare user-visible stats to exported fields, detect snapshots vs sessions vs cumulative totals, identify supported IDs, deletion semantics, revisions and encryption. Reject unknown formats. Only after format and permission evidence create real adapter.

Other candidates from plan (not re-audited this round): Openreads (Flutter), KOReader (Lua/SQLite), Readium (Swift), BookWyrm (federated web), Open Library, Google Books. License/dependency review before reuse; no copied third-party code in this prototype.

# V2 verified format (local user-authorized inspection; no personal values retained)
Reeden identity confirmed by user and backup manifest. Outer ZIP extension .red, manifest format `reeden_full_backup`, version 1; contains `metadata.zip` with JSON tables. Sample has no book body or actual cover files. `ai_chats.json` and configuration tables are not BookLog data. Some tables have fields capable of holding credentials; official backup docs describe normal exclusion/encryption, but importer must never rely on absence of secret values. Do not inspect or log those values, import AI/chat/config tables, or copy archive wholesale.

| File | Observed fields / mapping | Rule |
|---|---|---|
| book.json | id, title, author, type, isbn, hash, publisher, translator, series, reviews, category_id, read_progress, section_num, word_count, last_read_* locators, read_start_time, read_finish_time, abandoned_time, read_round_no, rating, cover_url, cover_thumb, update_at | Optional fields observed. Progress raw range 0..10000 and matching UI supports basis points; missing unknown. Negative total words unknown. Rating scale candidate tenths of star, validate. Cover fields opaque resource IDs, not image URLs. Keep raw positions. Finish date separate from percent and custom category. |
| read_record.json | id, book_id, date, read_seconds, word_count, update_at, create_at | Daily aggregates, not individual sessions. Source-local date and naive timestamps preserved; no invented time zone. Unique row ID and book/date logical key observed in sample. |
| read_record_hourly.json | id, book_id, date, hour, read_seconds, word_count, update_at, create_at | Hour 0..23; overlaps daily records with incomplete coverage. Never add daily and hourly. |
| book_notes.json | id, book_id, section_index, section_name, paragraph_index, start_index, end_paragraph_index, end_index, description, comment, type, style_type, style_color_type | Keep annotation kind, locator, timestamps and optional fields; bookmarks not all text highlights. |
| category.json / book_tag.json / book_tag_relation.json / tag_group.json | id and relation keys | Preserve custom categories and tags, many-to-many tags. |
| book_list.json / book_list_relation.json | list ID, book ID, ordering, metadata | Preserve list membership and order; validate orphan IDs. |
| book_character.json / book_character_relation.json | book_id, name, aliases, color, comment, from_role_id, to_role_id, relation_type | Preserve original links; optional graph UI. |
| custom_outline.json | book_id, action, char_offset, title | Custom outline edits, not complete TOC. |
| book_read_round.json / book_record_merge.json | arrays empty in inspected sample | No field schema or historical round semantics inferred. |
| author.json | id, name, aliases, intro, translated_name, country | Supplement source book author string; not sole identity source. |

Some book fields contain serialized JSON: `reviews` list of review objects; `last_read_locator` object with spine/offset/quote/legacy; `roles` list of character-like objects. Parse separately under bounded size/depth; preserve distinctions and avoid duplicate character records. Do not export personal text or sample values. Verify additional sample for updates, deletions, round history and rating. Cover resources absent from current sample; use placeholder until separately authorized asset mapping is verified.

Official docs checked: https://docs.reeden.app/sync_content ; https://docs.reeden.app/backup ; https://docs.reeden.app/sync ; https://docs.reeden.app/sync_webdav ; https://docs.reeden.app/url_scheme ; https://docs.reeden.app/statistics . Sync metadata includes stats, but live remote layout and entitlement are not yet validated. A cloud backup is not necessarily refreshed on every read; ordinary automatic protection backups may occur on merge only. No private Reeden Cloud API assumed. Prefer an authorized scoped read-only DAV copy or test directory; no credentials in chat or repo. Reeden deep links open source books/notes, not a data API.

## V3 implementation evidence and constraints

User confirmed actual reader identity as Reeden in V2. A Swift ZIP32 central-directory reader validates selected stored/deflate entries, lengths, CRC and local headers, does not extract files to disk, enforces bounded archive/entry/allowlisted decompression limits, rejects duplicate paths and unsupported encryption or ZIP64/multi-disk layouts. Explicit table/field allowlist; chat/settings/credential files not read by adapter. Twelve selected table types imported into an account-keyed staging database. Real sample shows naive local timestamps and fractional ISO-8601 timestamps with offsets; compare local with local or absolute with absolute, preserve conflicts for incomparable timestamps. Daily and hourly records have distinct keys and are not summed. No implicit deletions, and nonzero private/deleted flags rejected until supported. Optional absent fields not inferred. Actual sample lacks real content/cover resources. Note locators, serialized reviews and round history remain further mapping tasks. Source privacy and deletion behavior are not generalized from one sample.

Apple native visual API reference: https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views and https://developer.apple.com/documentation/swiftui/view/glasseffect(_:in:). Standard TabView and NavigationStack, no custom tab overlay. Liquid Glass needs the iOS 26 SDK and runtime; visual evidence remains pending.

## V4 additional mapping
Locally inspected only metadata key names/types; actual review payload is a JSON string with list elements containing content and time metadata; one unparseable value was observed. Added allowlisted description/reviews, publication date, locator, file version/size, character sex, outline anchors and source book-list rating. No cover path or remote URI ingestion. Same-revision enrichment permits only an exact subset of prior canonical payload plus explicitly new keys; any changed prior value remains conflict. Note kind and relation type are strings in sample. Custom outline is not a complete chapter list. Daily aggregates remain primary; hourly records used separately. No direct source DB access, no cloud assumptions or user data exported. Real backup statistics/queries validated locally; cloud transport mock only.

## V5 interpretation rules
No new external source or schema is presumed. A one-to-one source work/edition projection preserves identity, but is not automatic work deduplication. Manual reading rounds have explicit user dates/status and are not attributed to Reeden historical runs. Manual records retain local reporting date and IANA time-zone identifier; they do not fabricate precise start/stop timestamps or get added to source totals. Annual reading speed is computed only over rows with both positive duration and known word count, and exposes coverage seconds. Repeated book/tag association rows are deduplicated before aggregation; distinct tags may overlap. The real sample still has no actual artwork; user-selected local thumbnails are a separate asset. No cloud source tree, round table schema, official reading API, or deletion semantics were newly verified.

Foreground refresh is an opt-in trigger on the host's active scene, using the already validated `.red` endpoint; it does not imply background polling or that Reeden uploads a new .red after each session. Credentials and path/settings are Keychain-only, scoped by archive in the native source; no device Keychain test. Archive selection is a local pointer to an original or generated UUID folder, not a transfer of active WAL files. User-supplied snapshot structure is checked, not cryptographically authenticated.

## V6 verification and conservative decisions
No additional reader interface or live cloud schema was verified. Reuse the actual V1 backup schema validated in V2-V5. Row validation is shared by import and conflict review; daily/hourly identity is fixed to source book + day/hour. A newer source revision cannot silently move an existing row to another logical identity. Explicit conflict acceptance is limited to same-ID rows and fields that the review displays (title/author/progress and daily/hourly timing/words, timestamp); more complex relations and unknown/reassigned identities stay pending. Both candidate versions are retained locally and exact rejected replay is recognized; no conflict payload enters diagnostics. This is not a general cross-source merge engine. Local user notes have independent ownership and revision checks, never mutate Reeden notes.

DAV ETags are validators for the selected resource/authorization context, not global version IDs; saved configuration has a randomly generated opaque UUID scope, manual unsaved requests do not use or store ETags, re-saving/revoking clears receipts. Keychain scope generation and conditional request logic are locally tested; the Apple Keychain and live TLS transport are not. The remote .red still needs to be generated and refreshed by an authorized process. Existing backups export no connection receipts or credentials. No current access to Reeden cloud directory was established.

## V7 implementation research and constraints
Existing authorized sample independently verifies daily/hourly filter totals by joining book identity to exact author; smart shelf results match direct query. No new live Reeden service or sync layout verified. Tag relations may repeat: EXISTS avoids multiplying reading statistics. File-type and category/tag filters use current source metadata (not historical classifications at date of reading). Unknown source totals remain nil. Share text includes year and numeric statistics only; no titles, author/tag names, notes, external IDs. Portable format uses explicit version and CRC32 length/checksum, not an encrypted or authenticated container; never disclose as secure against tampering. Private/deletion flags remain unsupported and explicitly stop import/sync; previously imported archive is retained and may still contain old visible records. Need second authorized changed backup and nonempty round sample to establish semantics. No external metadata API or host extension added this round.

## V8 character graph and poster interpretation
Use existing verified `book_character` and `book_character_relation` allowlisted rows: endpoint IDs, not names; relations constrained to the same source account and book. Count unresolved references rather than linking to similarly named characters. Preserve direction, self-links and multiple relations per pair. Source relation records are not proof of story order, and no new character or relation is inferred. Actual sample compared in memory against the raw allowlisted IDs and valid endpoints; only redacted PASS markers retained. Native graph is a bounded focused representation, not a global force-directed layout. Original list provides accessible full context.
AnnualPosterData accepts numeric aggregates only; missing monthly rows remain nil, zero remains zero, and separate manual time is not added to source totals. No titles, IDs, names or notes appear in this data type. Native PNG implementation uses ImageRenderer / CoreTransferable / ShareLink, not executed on Linux. No new source service, live cloud layout, round/private semantics or host extension permissions were confirmed. Apple SDK tests still required.

## V9 Apple system automation review
- Apple App Intents `perform` and `ReturnsValue<String>`: https://developer.apple.com/documentation/appintents/returning-results-and-dialogues-from-an-app-intent ; authentication: https://developer.apple.com/documentation/appintents/intentauthenticationpolicy . A read-only shortcut can provide a recent authorized local snapshot as its value, not a cross-app data API. `openAppWhenRun` is a backward-compatible property deprecated in newer SDKs; kept in the independent iOS 17 host source pending native validation.
- WidgetKit TimelineProvider: https://developer.apple.com/documentation/widgetkit/timelineprovider ; Timeline: https://developer.apple.com/documentation/widgetkit/timeline . Host prepares data in an explicitly approved shared container; OS controls refresh and may delay expiry and revocation. No access to other apps' sandboxes. No fabricated app group or extension privileges.
- V9 schema emits numeric metrics/date/zone only. No title, note, ID, credentials, database path, raw JSON or source API. Not encrypted as a portable artifact; it is short-lived local protected data, outside the portable backup. Actual iOS protection/backup exclusion and system extension behavior require native testing. Real sample cross-check verified seven latest populated date buckets without exporting values.


## V9 final reviewed checkpoint
Apple official App Intents authentication policy: https://developer.apple.com/documentation/appintents/intentauthenticationpolicy/requireslocaldeviceauthentication . Widget timelines and refresh: https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date/ . Sensitive display guidance: https://developer.apple.com/documentation/WidgetKit/Creating-a-Widget-Extension . Cached views can survive revocation until the OS refreshes; no immediate revocation guarantee.

## V10 WebDAV capability boundary
Directory discovery uses DAV multistatus XML, HTTP 207, depth 1 and successful property status for resource type. The parser accepts only UTF-8, disables external entity resolution, rejects declarations and malformed nested scalar content, bounds bytes/depth/entry count, and reconstructs download requests from validated direct-child names rather than trusting server hrefs. Absolute hrefs must use the same HTTPS host and effective port, and no credentials/query/fragment; relative absolute-path hrefs must remain below the explicitly selected directory. Only `.red` regular resources are candidates. Filename display does not establish archive validity, data ownership or current freshness. Actual server compatibility and Reeden cloud data layout still unverified.


## V11 — current checkpoint
V11 local TLS experiment confirms actual URLSession handling: untrusted test cert rejected, trusted disposable container run verified read-only PROPFIND/GET/304 and redirect/401/limit. Corrected 302 classification. No claim about live Reeden cloud storage schema. Unknown privacy/delete/round semantics still require authorized representative samples. Source hold is conservative whole-archive protection, not proof of deletion.

## V12 · EPUB 和数据隔离

- 根据 [W3C EPUB 3.3 容器与包文档](https://www.w3.org/TR/epub-33/)，只检查本次授权的 ZIP32、mimetype、META-INF/container.xml 和唯一的包文档。提取首个可用 dc:title、dc:creator、dc:publisher 和明确标为 urn:isbn 的标识。字段仅作为用户可改的候选，未作出版物真伪或 ISBN 校验位认证。拒绝有加密描述、多包文档、DTD、异常路径或过大元数据的输入。正文、目录和图片不解包，不绕过访问权限。
- v11 的数据打开顺序会在判断 user_version 前修改错误库的日志模式。v12 先以只读连接比较 application_id、user_version 和完整 sqlite_master 定义，再对实际句柄重复核验，最后启用 WAL 与迁移。自建合成交换库同样受检。未授权的外部表、索引或触发器会导致保守拒绝。预检用于防止误接库，无法证明归档真实性。
- 收藏以账号和作品为键，位置以账号和轮次为键。手工页码不能推算真实阅读时长，来源日汇总不和手工记录相加。月度重读数仅统计编号大于 1 且已明确读完的轮次。

## V12.1 · 2026-12-24 · 在线书目检索

依据 [Open Library Search API](https://openlibrary.org/dev/docs/api/search)、[作品与版本](https://openlibrary.org/dev/docs/api/books)、[使用规则与限流](https://openlibrary.org/developers/api)。采用面向使用者的低频查询，固定 HTTPS /search.json，指定有限字段，最多十个结果。作品作者与版本的出版社、ISBN 分开读取。以标题 Pride and Prejudice 和公开 ISBN 9780141439518 各发起一次 GET，观察到作品下的 editions.docs 版本与 ISBN；未保存完整响应。

不提供批量查询、自动补全或后台书架上传。内存中只保留当前页面结果，不持久化查询历史。请求间隔至少两秒，同一时间一个请求，HTTP 429 后暂停一分钟。未申请提高额度，未捏造联系信息。正式发行前应由维护者复核应用登记、联系信息、元数据使用与流量政策。

## V12.2 · 2026-12-24 · 授权同步、阅读历史与多窗口

- 模拟 DAV 故障复现了有条件 GET 的连接中断。只重试同一读取请求，不重试解析或数据库写入。超时、连接丢失和 HTTP 502/503/504 等待一秒后最多再试一次。HTTP 429 触发同档案 60 秒客户端冷却，不代表服务端允许频率。离线、证书错误、重定向、权限不足、格式异常均不自动重发。
- 同一来源笔记只允许核对可展示的正文与想法。作品、定位信息或其它未知字段变化时仍保留冲突，无法确认身份不得覆盖。过旧版本不可覆盖更新版本。导入和解除保护在 SQLite 写事务内检查保护状态或令牌。
- 同一 iPad 的两个场景各有独立视图状态。单独检查数据库名无法识别切换后又返回原档案的情形。新会话分别检查档案指针、窗口代次和摘要操作代次。在同一进程的主线程协调写入，Intent 等外部读取者仅消费已授权的有限期摘要。未建立跨进程写入协议。

## V12.3 · 2026-12-24 · 阅读日历、重读与档案保护

- 日期桶保留记录原始日期。Reeden 每日行是来源时长口径，小时行只用于独立分解。手工时间和来源时间可能重叠，日历和图表分开显示。读完日期单独出现时，阅读时长保持未知。连续阅读以各自正时长为条件，统计局限于所选月份。时区名称保留在明细中。
- 重读沿用已批准的同版本轮次号口径，完成且轮次号大于一计为重读完成。此前的弃读也会占用一个轮次号。撤销结束校验当前最新轮次和原始状态，保留该轮次的 ID、书签与补录。跨窗口创建轮次、结束及补录均在同一个写事务中校验和提交。
- 使用既有 ISBN 校验后比较 10 位和 978 开头的等价编码。979 没有对应的 10 位码。不同有效编码可能对应不同出版版本，不能自动覆盖同一来源 ID 的现有作品。缺失或无效 ISBN 不参与等价判断。授权来源本身的可靠性仍需独立确认。
- 原子写入只能保证指针文件替换完整。两个独立协调器可能先后通过同一旧选择的检查，因此只在最终比对与写入期间使用进程内同步锁。预览和副本校验继续并行。宿主需保持单写入进程，扩展仅读取授权摘要。
- 便携备份仍是 BOOKLOG1。新生成的临时目录和文件分别使用 0700 与 0600 权限，iOS 代码配置完整文件保护。保护属性、设备锁定和共享扩展读取顺序未在真实设备上验证。正常释放临时分享对象时清理本地副本，应用异常终止后的剩余临时文件依赖系统清理。

## V12.3.1 · 2026-12-24 · Reeden 本地检查器

ReedenBackup 只要求 book、read_record 两张表存在。分类可省略，也可为空。检查器从预览独立汇总每个声明的分类 ID 及其关联书数，逐一与 SQLite 投影比对。分类存在但没有关联书籍时预期书数为零。作品投影逐个核验来源 ID 并遍历所有页。年报按来源日记录和小时记录涉及的年份逐年核对，月时长、字数、正时长天数和海报与预览比对。完全没有记录日期时用当前公历年验证空报表。字段缺失与数值零分别显示。

## V12.4 · 2026-12-24 · 授权前台检查与备份核对

- 只比较行数会漏掉同一行的修正。先在只读事务内按导入规则计算预计变化，确认时在写事务内比对连接实例、账号、SQLite 的 PRAGMA data_version 和 sqlite3_total_changes，再核对实际分类。前者发现其他连接的写入，后者发现同一连接的操作。无关本地写入也可能要求重新预览。合成双连接及下载期间改动用例覆盖 200、304 两条路径。
- 备份中共享的书籍 ID 只能帮助发现明显错选，不能证明两个书库归属相同。远端没有共同来源书籍，或同编号出现不同有效 ISBN 时，整批拒绝。单独的本地书目冲突仍可人工核对。若受影响的书籍还有关联记录，无法将其安全归入旧版，须单独建档。未识别 ISBN 仍保持未知。
- HTTP 条件读取只针对已授权对象。收到合法 304 时在写事务中核对原回执和检查点。强制重读省略 If-None-Match，拒绝无条件 304。失败时旧回执保留，成功导入本地变化时取消后续复用。Apple 侧路径与本次授权 UUID 交由 CryptoKit SHA256 生成回执键。Linux 测试构建使用进程内哈希与授权 UUID，跨进程可能重新完整读取。两者均不将明文服务器路径作为新回执键。旧版路径回执在该账号下一次完整同步成功后清除，独立快照继续排除全部回执。
- 进度仅包含阶段、尝试次数、字节数和记录数。服务器未给出长度时使用不定长进度。取消按任务传递，在读写循环、投影前及提交前检查。完成提交后的撤权保留已经写入的阅读档案。间隔采用同档案 15 分钟最小值，窗口隐藏时停止计时，恢复后重新计算。真实 iOS 系统调度和文件授权仍待验证。

## V12.5 · 2026-12-24 · 独立授权的后台读取

### 设备和凭据

- 对于自动检查，系统受保护数据不可用时不尝试读取密码。Keychain 查询通过局部认证上下文关闭交互，保留原先仅限本机解锁时可读的约束。[Apple 的受保护数据状态](https://developer.apple.com/documentation/uikit/uiapplication/isprotecteddataavailable)、[交互控制](https://developer.apple.com/documentation/localauthentication/lacontext/interactionnotallowed)和[认证上下文](https://developer.apple.com/documentation/security/ksecuseauthenticationcontext)是本次核对的 API 文档。
- 后台授权与保存连接分开确认。授权随原始连接保存在 Keychain 中，关联当前档案 ID、数据库文件身份、连接的回执作用域和随机授权代次。关闭后再开启时生成新的授权代次。切换回同一份已有档案可继续使用该档案先前的授权。恢复生成的副本、另一连接或替换的数据库不能沿用原授权。便携备份不包含 Keychain 或同步回执。
- 只读查询检查 V9 结构及隐私保护。后台连接只打开现有数据库，拒绝缺失、旧版或不属于 BookLog 的数据。同步期间校验当前连接和授权，事务提交前再次确认仍是原档案文件，并检查取消。遇到不支持的私密或删除标记时停止同步并禁用同档案的授权阅读摘要。摘要授权与后台检查互相独立。

### 短任务取舍

- 每次只向已选 HTTPS 文件发送一条 GET，不列目录、不重试、不写回。与手动及前台自动同步共用条件请求、冲突判定和 SQLite 事务。前台已有任务时，后台无需再发请求。取消自动任务不影响手动下载。
- 18 秒为模块的取消计时，宿主仍须响应系统更早的到期信号。解析和数据库操作通过协作式检查停止，无法承诺精确的墙钟截止时刻。后台下载上限 12 MiB，清单 64 KiB，内部元数据 ZIP 和允许表解压合计各 16 MiB，单表 8 MiB，最多 50,000 行。超过预算时提示前台同步。这些数值是本模块本轮的设计选择，真实设备能耗和峰值内存仍需验证。
- 原生后台调度时机由系统决定。设备通常处于锁定状态，后台读取机会可能有限。未为增加执行次数放宽文件保护，也不会猜测读书行为或访问其他 App 沙盒。

## V12.6 · 2026-12-24 · 设备间文件同步与恢复

### 两端如何收敛

- 一份本机档案只对应一个对端。新配对从第 1 轮开始，首包发送符合条件的全部本地记录。接收方确认后用对端提交的状态作为比较基准。下次发送时，本机原有但对方未知的作品、本机新改动和选择保留的本地版本都会出现在回传中。两端轮流发送。即使本轮没有改动，也可用空回传把发送权交回对方。
- 每个文件带配对 UUID、连续轮次、随机文件标识和前一文件标识。接收端先核实配对与当前轮次，拒绝重复、跳轮、另一个配对或重复记录 ID。记录独立标识与书名、ISBN、日期分开处理。两个设备分别自建的相似作品不会按标题合并。两端在同一版本新建了编号相同的不同阅读轮次时拒绝合并。两份原始档案不变。
- 用明确的字段列表读取本地作品、版本、轮次、手工记录、页码与章节、个人笔记和收藏。所有外键都沿本地作品向下检查。个人笔记如果附着在来源作品上也不交换。封面、EPUB 正文、智能书架、账号、密码、服务器位置、日志、摘要和 Reeden 投影不进入同步文件。
- 仅手工记录、书签、收藏与笔记支持删除标记。删除、同条记录的双端编辑均需用户逐项确认。保留两份笔记时给本机版本分配新 UUID，原 UUID 接纳来稿，下次回传生成新增笔记。跨轮次、跨作品改挂及导致当天同一时区累计超过 86,400 秒的提交会失败。

### 本地数据和恢复边界

- 沿用 V9 的 `sync_receipts` 保存独立 `booklog:file-exchange:1` 回执，仅保存配对、轮次、逐行指纹与待补存条目 ID。源文件状态在接收变更的同一事务内推进。WebDAV 刷新或撤销只清理其自身回执。隐私保护清除该账号全部回执。独立快照也删除全部回执，因此恢复副本不能使用旧配对。
- Apple 平台使用 CryptoKit，Linux 测试端使用系统 OpenSSL 3 的 SHA256。指纹只供本机比较字段内容。传输文件带 BOOKLOGSYNC1 标记、规范 JSON 和 CRC32，限制为 16 MiB 和 50,000 条变动。本机参与比较的行数上限亦为 50,000，比较时原始字段合计上限 32 MiB。文件未加密，校验无法证明发送方身份。只应在可信设备和文件位置使用。大档案可保留原有独立备份方式。
- 导出预览不改变回执。系统报告文件保存成功后核对本机数据库、账号和先前状态，才确认轮次。文件系统和 SQLite 之间无法原子提交。若保存后中断或确认失败，丢弃该文件，检查配对状态再重试。等待回传时可在相关条目内容未变化的前提下补存同一轮。发生修改或删除后不重建旧内容。若双方轮次已无法对齐，两端先分别备份再断开重配。重配前的删除意图不再保留，另一端保留的内容可能作为新增返回。
- 真正写入前使用在线 SQLite 快照制作可独立选择的本机副本。副本可能含私人记录，不带账号密钥、同步回执。无变化或保留全部本机值时不额外复制。失败时回滚并清理本轮暂存，极端异常退出后可能留有未启用的副本。本轮不自动清除用户档案，频繁交换前请留意可用空间。

## V12.6.1 · 2026-12-24 · 同步文件的可选密码保护

`55367fdc305e8ca2df8e7848834d05350748c414` 在既有内部文件外允许宿主封装。扩展名仍为 `.booklogsync`。模块将密码转换为 NFC，按 Swift Character 至少 12 个字符、UTF-8 最多 1024 字节判断，拒绝 NUL 和全空白，再检查宿主策略。创建时要求重复输入。密码不写入日志、数据库、偏好或钥匙串。提交、取消、切换保护选项和离开活动界面时清理输入。同步处理函数在独立任务执行，取消后丢弃结果。无法保证立即中断宿主的同步运算或将所有临时内存清零。

受保护的导出不会先向外部文件夹写明文。封装失败、原文回传、无法识别或超过额外 80 字节均停止。系统文件选择前只读复查档案，再在保存成功后原子复查并更新轮次。系统已保存后未确认的文件仍按 V12.6 的异常恢复规则处理。同轮补存允许再次选择密码，外层字节可能不同。应用无法撤回已传递的文件。

导入上限为 16 MiB 加 80 字节。识别密文后只尝试解锁，失败可重试，不自动转为明文读取。未识别的输入直接走严格的旧版解析器。解锁所得内容仍须通过原有 16 MiB、轮次、配对、冲突、来源和历史校验。未确认合并前不会写入接收游标。自建书库同步与 BOOKLOG1 独立备份分开处理。

## V12.7 · 2026-12-24 · 已配对自建书库的自动增量交换

### 本机记录与远端文件

`d9da5fc27c16a1819f6e5036fd001bebf66eec2a` 在 SQLite V9 既有设备同步回执中增加可选字段。旧回执可继续解析。手动生成或接收新轮次时更新本机批次标识。断开配对、恢复副本或遇到来源保护时失去原配对。绑定核对当前档案、文件设备号和节点、Apple 端创建时间、配对和手工批次。绑定数据不能替代宿主的实时授权检查。隐私保护解除后不会自动找回旧配对。

轮次始终由一端发送。远端为空时，只有已接收上一轮的一端能预留新轮次。发送前在事务中写入轮次、内容指纹、变动行标识、云端前驱指纹和本次授权随机值，不保存待发明文副本。宿主在加密后用原始字节调用再次核对。外部服务和本机数据库无法一起提交，因此采用以下处理。

| 远端与本机状态 | 处理 |
| --- | --- |
| 首次 PUT 中断，云端仍空，或回包 PUT 中断且完整前驱未变 | 仅在原授权下重建同一轮。逐行比对当前记录，要求完整文件指纹一致。编辑或删除相关记录会停止重发。 |
| 云端是己方包 | 校验完整内容，首次读回记录已核实，重复读取不再推进。重新授权后仍可确认已送达的包。读回后云文件消失或回退时停止。 |
| 云端是合法下一轮 | 先预览。自动接收要求无冲突、无任何删除标记且无本机待发送删除。非空变更先保留完整可切换副本。提交前再次验证授权、取消状态、源档案和文件身份。 |
| 收件已提交，准备回包前中断 | 同一收件再出现时只准备回传。空增量也交出发送权，避免双方都等待。 |
| 发现删除、并行编辑、另一配对、历史异常、相同标识下内容变化 | 暂停自动处理。用户可手动核对并决定保留哪一端，手动收发新轮次后重新配置授权。 |

合并影响内容时暂停既有摘要并失效旧发布任务，不新增摘要授权。收到通知的活动窗口重载，隐藏窗口再次进入时重载。仅校验云文件或交换空包不创建合并前副本。每次非空自动合并沿用完整恢复副本，长期存储增长与变动批次有关。当前无自动清理用户档案的行为。宿主须继续处理已发出网络请求后才收到撤权的情况，无法撤回已经送达的文件。

## V12.7.1 · 2026-12-24 · 自动合并前的本机空间检查

### 估算与隐私范围

`7722b5e39ba27b7fb961eaf55dbf6562c8ab5db4` 在确认无冲突且确有业务变更之后，读取 SQLite 的页数与页大小。数据库大小 D 包括已提交而尚未合入主文件的 WAL 页。当前在线备份会新建一份完整副本，SQLite 在整理副本时还可能需要两倍数据库大小的临时空间。见 [SQLite VACUUM](https://www.sqlite.org/lang_vacuum.html)。

本机预检估算为 `D + max(2D, 16 MiB, 4 × 本轮输入字节 + 2 × 回执字节) + 8 MiB`。整理和主库写入先后执行。公式中的增量倍数与额外余量为本模块的保守估算，没有固定副本数量门槛。实际可用空间会因其他进程和卷共享发生变化，预检不会预占空间。若运行中写入失败，仍依赖原有事务回滚和临时文件清理。合并前的所有成功副本保留。空轮次无需创建完整档案，仍要正常写入轮次回执。

空间仅用于决定当前设备能否写入并告知用户。BookLogCore 申报 `E174.1`，既有档案身份和用户主动选择的文件元数据分别申报 `C617.1`、`3B52.1`。BookLogUI 的本应用外观等偏好使用 `CA92.1`。参见 [Apple 所需理由列表](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons)。

两份 `PrivacyInfo.xcprivacy` 均由 SwiftPM 在对应目标中显式声明 `.process`。参见 [Apple 的 Swift package 清单打包说明](https://developer.apple.com/documentation/bundleresources/adding-a-privacy-manifest-to-your-app-or-third-party-sdk)。模块资源核验仅涉及所列用途，不替代宿主整包隐私审查。

## V12.8 · 2026-12-24 · 独立备份保护、重读核对与授权复查

### 独立备份

保护提供者与增量同步分开注入。密码仅供当前操作，沿用规范化和长度检查。密钥派生与文件读取不在主执行器运行。原始 BOOKLOG1 在本应用临时目录内生成，完成外层封装后仅将密文交给分享页。旧明文备份仍需单独确认。保护提供者缺失、密码错误、超限或输出用途不符均不自动另存明文。分享前校验当前档案身份、数据库版本变化与所有账号的隐私保护标记。系统已接管的副本无法撤回，临时目录也不能保证在强制终止时立即清除。

解锁后只接受完整 BOOKLOG1 包，仍要通过原有 CRC、SQLite 模板、完整性和隐私检查。在独立目录内暂存，预览后由用户确认启用，原档案不被替换。

### 重读核对

两端必须已共享未改变的同一版本。两个新轮次标识均未曾交换，轮次序号、起止日期及状态完全一致。手工时长的登记日期不可重叠，不同来源和相同记录标识冲突会停止处理。满足这些条件仅允许呈现核对选择，不能推断是同次阅读。云端始终使用严格预览。用户明确确认后，先留独立恢复副本，再于写事务中对齐本机新轮次和对应的手工时长、书签外键。书签不同仍需选择，最终复查外键、日期顺序、时长上限及档案版本。回传以对端原轮次标识携带本机变动，避免产生重复轮次。

### 只读 Reeden 连接

前台与后台自动采集分开授权，记录各自的授权随机值、连接范围和档案文件身份。前台每次尝试、响应返回与提交前复查，iOS 后台在原检查外追加事务提交前的非交互凭据核对。撤权后再次授权会产生新随机值。旧请求无法借用新授权。确切的原档案文件不能确定时暂停自动采集，旧凭据不会因此自动删除。

## V12.9 · 2026-12-24 · 大书库增量、旧配对保护与恢复空间

### 本机旧身份与空轮次

断开配对在同一事务写入旧随机配对号的指纹，并移除当前配对回执。已知来源隐私异常时也保留有效配对的旧身份标记。原档案拒收相同配对号的首轮文件。标记与回执按账号隔离，撤销 Reeden 连接不会删掉配对标记。便携快照继续排除全部回执。标记无法撤销已交给别人的明文或密码，也不跟随档案副本转移。

空回包仍检查配对、轮次、上一轮令牌、档案和授权。空回包本身不改变业务基线，允许用单次本地投影准备下一轮，再在写入锁内复查检查点和令牌，一并确认接收与预留发件。发现本地待发送删除时，两个动作均不落库。重试和上传前验证只需要按本轮记录标识核对承诺的内容，每批最多 256 个标识，保留原账号和本地来源限制。每次投影仅缓存当次已接受的最多 2,048 个时间值。读回同一封包和重试不刷新书架，新回执仅通知轮次视图。首次收发和有变化的回包仍需要处理本地记录，空回包也要遍历以发现本地删除。

### 本机空间和连接边界

独立临时导出以 SQLite 页数乘页大小估计当前库，含已提交的 WAL 内容。以 D 为档案或输入文件大小，预留导出 3D、导入校验 4D、解锁后校验 5D、启用暂存副本 1D，各加 8 MiB。目标卷可用容量不足或不可读会拒绝继续。校验后目录迁移时重新检查目标卷。手动接受变更沿用云端副本预算，包含文件变更数据与回执。上述数值是本机预估，无法锁定系统容量，也无法保证外部文件提供方有足够空间。预检不替代文件格式、权限、来源保护和完整性校验。档案清单仅展示数据库主文件大小，排除日志和缓存，未读取书籍、笔记或账号内容。清单不提供批量删除。

自动请求关闭蜂窝访问时显式设置 `URLRequest.allowsCellularAccess = false`，手动请求不施加额外限制。与原有授权分开保存，网络偏好不会签发自动授权。已保存连接在重试前和提交前再次检查凭据、回执作用域和档案身份。无变化响应只刷新日志和连接状态，读取前复核隐私保护；状态不确定时回到完整检查。

## V12.10 · 2026-12-24 · 长笔记分轮、保存中断恢复与 Reeden 拒绝访问保护

### 分轮发送与旧格式

文件继续使用原有的 BOOKLOGSYNC1 封装。先确认作品、版本、阅读轮次、记录、位置、收藏和所有删除能放入当前文件，再按本地笔记 ID 稳定排序逐条读取。以规范 JSON 的实际字节数、分隔逗号和完整包头计算剩余额度，单个原文不超过 16 MiB。不切断单条笔记，也不拆开可能相互制约的阅读历史。独立笔记要么已有共同的作品父项，要么与父项同轮传递。待发更新保留原指纹，未发的新笔记不登记指纹，下一轮重新核对。补存只重建原轮次承诺的内容。即使有大量笔记待发，删除也不能绕过云端人工核对。

预览先读取自建笔记的标识，只取本轮参与比较的笔记正文。账号、来源和作品关系过滤沿用原查询。双方共同基线小于 50,000 行仍可能在合并后超限。合并前按当前本机行数、实际接受的新增、删除、保留两份等逐项计算，超限不提交也不创建新副本。单次历史集合、回执、比较正文的内存上限仍然存在。批量分轮没有消除每轮对本地笔记的扫描开销。未经真机验证不承诺大书库能在一次系统后台时间窗内传完。

### 保存中断

新文件在进入系统导出器以前写入独立的本机待登记项，只包含令牌、上轮令牌、轮次和内外两份内容指纹。原游标不推进，文件名、密码、明文正文和远程地址均不存入回执。成功确认与清理待登记项在同一事务进行。补存旧轮次无需新标记。保存中断时自动发送等待。重开档案后必须重新选择同一文件，解锁后复核原文、上轮身份、当前本机投影和规范编码。核对结果只能供确认发送，不会导入阅读历史。确认前再次检查数据库变化。若文件丢失或投影已变，用户可以放弃后重新生成，旧文件不得传递。放弃不删除外部文件。断开配对、隐私保护与备份导出清除或排除标记，单独撤销 Reeden 连接不影响手工收发标记。

### 已保存的连接被拒

仅对已保存且仍有效的原连接记录 401 或 403，标记取自随机连接作用域指纹，按档案和账号隔离。写入前复核本机检查点、连接及有效授权，一次性读取、已撤销请求、临时服务器故障不触发此标记。暂停不会删除凭据或取消用户偏好。用户发起的成功导入或经 ETag 确认的 304 可在同一事务中解除暂停，错误响应保留状态。没有用户授权的自动检查不被开启。

## V12.11 · 2026-12-24 · 大书库分轮、双机核对与冲突筛选

### 保留 v1 包的依赖关系

旧流程需要一次把所有作品和版本正文放进字典，并假定其变动全部能装入单轮。新流程先建立本账号自建书库键集合，以稳定顺序逐行读作品、版本、收藏和笔记。预览按来信涉及的标识取完整字段，展示上下文另取有限长度的关联名称，裁切时显示省略号。平行重读的人工对齐仍读取完整共享版本和阅读历史，绝不用短标签认定身份。

先计入全部删除，再将已共享历史的修订合并计入同一个包。这样跨版本调整时长时不会把互相制约的日期总数拆开。对同一版本，变动的轮次、阅读时长和位置按组发送。新组只在版本已经共享或本轮包含其版本时纳入，作品与版本的子项遵守同样的约束。未送达的变动不写入共同基线，补存仅核对并复现已经承诺的那一轮。较大的新书库需要反复接收回传再发送。本机投影仍扫描现有行，单个必要历史组过大、全部删除无法装入、全库键数或回执超限时保留明确失败。不会静默切开历史，也不会删除历史副本。

### 游标容量与已发送文件

单个正文包和本机回执分别受 16 MiB 限制。原文按实际规范 JSON、逗号和包头计入。回执先为共同指纹表、手工及云端元数据预留空间，再计算本轮发送标识清单。阅读记录可带非 UUID 长标识，需按实际 JSON 转义计算。即将接收时还要考虑尚未交换的本机行。按用户选择逐项变更预计指纹表字节数与总行数，保留两份笔记增加一个同宽 UUID。拒绝超限发生在创建合并前副本之前。预算不能替代磁盘预检，也不能保证任何一个不可分的历史组都可容纳。

新手工文件登记后仅记本轮规范原文摘要和回执，沿用现有指纹字段。核对时同时检查当前档案、配对、回合、令牌和包内容，发送端逐行检查当前本地内容。旧手工回执缺少整包摘要时，要求有序记录标识、上轮令牌及各条历史指纹都匹配。读取文件不会创建导入、补存、恢复副本或云端已读确认。手工确认不允许伪装成自动发送。核对结果不证明另一台设备收到文件。

### 核对范围与最终确认

筛选与分页只改变可见条目。每次仍按全计划计算未处理数量、实际接受删除、保留本机和另存笔记数量。历史冲突不能选择另存笔记，平行重读必须明确确认同一轮次。所有决定仍由原事务复验，筛选后隐藏的删除和冲突不能绕过确认。

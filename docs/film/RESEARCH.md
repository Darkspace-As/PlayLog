# 研究记录

## 2026-12-24 · F7/F8-36 空闲开销、恢复窗口与容量边界

拆分计时显示，空闲轮询中打开主库、读取配对信息和比较回执耗时较短，主要时间在事务结束。SQLite 在多文件提交时可能同步超级日志及所在目录，见 [多文件原子提交](https://www.sqlite.org/atomiccommit.html#multi_file_commit)。保持原来的立即加锁事务。在没有升级、控制状态原样且同一连接写入计数未变的路径，以显式回滚释放锁。有变化仍使用原事务提交，保留两侧日志和同步级别。授权与取消检查在结束事务前照常执行。[连接写入统计](https://www.sqlite.org/c3ref/total_changes.html) 只用于确认当前 actor 的写入，主库跨连接变更依然由文件信息、事务锁和版本检查识别。

保留最近十个未采用版本且总量最多 8 MB，会在第十一次选择或同一条目再次选择时移出早期版本。现在先在内存中计算实际移出列表，排除已切回的当前版本。保存时核对侧库修订号、实际双方记录及共享季名影响，再执行相同计算。若另一窗口更改授权、再次解决冲突或修改本机记录，原预览失效。两端内容已一致的剩余冲突只清理标记，避免占用恢复名额。

## 2026-12-24 · F7/F8-35 分批续传与备份核对

主库仍采用支持跨库事务的回滚日志。续传在有可靠文件头和修改信息的前提下才可省略已证实的区间。比较同一连接在提交前与下一次读锁中的 [PRAGMA data_version](https://www.sqlite.org/pragma.html#pragma_data_version)，可发现其他连接在此期间的写入。这个值不跨连接保存。进程内至多缓存八份提交后见证，仅含随机修订号和文件信息，不含明文记录。进程退出或无法核对时，从已确认基线重新计算。文件头计数的适用条件见 [SQLite 文件格式](https://sqlite.org/fileformat2.html#file_change_counter)。

作品、剧集、笔记、手工历史、片单按协议键有序处理。作品及手工历史利用既有索引范围读取。接收包按作品和外部记录标识定位本机资料。若要关联私人档案、原目标不同或共享季标题变化，则扩展核查范围。季集和片单仍可能解码较多内容。协议保持每批最多 256 项和 8,000,000 字节。

跨来源、相同目标且时间差不超过 120 秒只作为人工核对线索。按目标建立时间索引，二分查找范围内不同来源的本机示例。原始日期缺失时保留未知。确认仅接收来自这次预览的随机编号，原记录和冲突副本各自保留。按解码后的来源和外部标识复核唯一性，避免同一来源用多种 JSON 文本形式绕过 SQLite 的文本主键。

## 2026-12-24 · F7/F8-34 增量同步开销与影视备份保护

[SQLite 文件格式的变更计数器](https://sqlite.org/fileformat2.html#file_change_counter) 会在回滚日志模式下随数据库变更更新。[PRAGMA data_version](https://www.sqlite.org/pragma.html#pragma_data_version) 只适合比较同一连接上的前后值。跨进程和冷启动检查采用 SQLite 现有文件句柄，在同一写事务持锁时通过 [SQLITE_FCNTL_FILE_POINTER](https://www.sqlite.org/c3ref/c_fcntl_begin_atomic_write.html) 和 VFS xRead 读取 100 字节文件头，同时核对文件号、文件大小、修改时间以及头部计数器的一致性。该信息只作本机缓存条件，业务包的授权、顺序和回执仍单独验证。未读到可靠头部时重新扫描。WAL 仍因跨文件事务限制拒绝接入。

文件未变且上次扫描已覆盖全部候选时，重复回执和相同远端包可省去档案扫描。双方首次交换、未覆盖的下一批、收到新数据或人工选版会使先前缓存不适用。收到业务包后若本轮写入主库，不保存写入前的文件状态。仅以文件时间判断会在时间粒度不足时漏报。已有待发包的相同输入重试只需读取本机预约并重新检查发送者、收件人、序号和回执。

已确认记录逐条进入独立侧库的 baseline 表，原 pairing 保留轻量控制、当前交换包和需复核的候选版本。首次有权写入时，同一事务把旧 JSON 内的已确认记录转入索引。回滚时旧记录和绑定完整保留。控制结构升级后，旧版客户端会因不认识新封装而拒绝操作，避免把索引误判为空。用户档案表、迁移号、备份和线上协议均保持兼容。该优化适用于本模块由首版开始按固定顺序编码的手动来源主键，避免把平台事件内容加载到同步快照中。

封装使用已有 [CryptoKit SHA256](https://developer.apple.com/documentation/cryptokit/sha256) 校验 FilmLog/1 便携文件，由宿主提供独立用途的认证加密。密文解锁后仍须核对完整便携文件和 SQLite 结构。选择用户文件时按 [安全作用域 URL](https://developer.apple.com/documentation/foundation/url/startaccessingsecurityscopedresource()) 配对申请和释放访问。临时 SQLite 文件从创建起使用 [完整文件保护](https://developer.apple.com/documentation/foundation/nsdata/writingoptions/completefileprotection)，完成后清理。真机突然终止后的系统暂存目录和文件提供方行为尚未实测。

## 2026-12-24 · F7/F8-33 双设备增量同步与授权保护

[SQLite ATTACH](https://www.sqlite.org/lang_attach.html) 说明了跨文件事务在主库为内存数据库或使用 WAL 时的崩溃一致性限制。这里仅打开已有的磁盘档案，主库与同目录配对侧库都必须使用 DELETE、PERSIST 或 TRUNCATE 回滚日志。使用同一连接的 BEGIN IMMEDIATE 和一次提交保存业务记录与交换进度。拒绝不合条件的库，保持用户已有日志模式。主库备份只包含 main，侧库仅在显式准备时创建，iOS 设置完整文件保护并排除系统备份。

[Simkl AUTH V2 设备码](https://api.simkl.org/api-reference/oauth2-device) 说明收到 slow_down 需继续增加五秒等待，服务也可能一直保持 pending。[RFC 8628 §3.5](https://www.rfc-editor.org/rfc/rfc8628.html#section-3.5) 要求超时后降低轮询频率。新逻辑按超时倍增间隔、限制总等待预算，兑换后重新核对授权。浏览器授权码保持一次性兑换。上轮 PKCE 与设备码注册文档差异仍需真实客户端复核。

单文件协议 FilmLog.Cloud.1 使用本机生成的配对 UUID 判定首次发起方。每个数据包有发送方向的顺序号、随机包 ID、上一次对方数据包 ID 和有序记录。空回执不推进发送顺序号，无待发差量时不回复回执。收到对方的有效后继包才确认上次数据。相同的旧输入和同一授权可重发未发布的原字节。已经观察到远端后不得依据 404 重新发布。新授权无法直接重放旧授权的待发包，需找回该包或有据可查的后继包。若两端在同一个空闲回执上同时编辑，条件写失败方可在同一授权下按先发布方的新包重算本机差量。冲突的远端版本先在本机持久保留并提示，已接收回执不代表采纳。未解决时遇到同一项的新版本会阻止覆盖并等待人工核对。

按稳定的目录来源与作品标识、作品内剧集 ID、手动观看 UUID 和片单 UUID 做映射。手动作品独立添加会有不同 ID，绝不靠同名或集号合并。同一档案中不同手动观看 UUID 保持为独立观影次数。多端缺失不产生删除。初次同步也按每包至多 256 行和 8,000,000 明文字节切分。单条过大或主库超出原备份可检查上限会拒绝写入。差量计算仍扫描当前片库，并在本机保留已确认基线，需评估大型档案性能。

## 2026-12-24 · F3/F8-32 后台增量检查和冲突恢复

按 [Simkl 同步指南](https://api.simkl.org/guides/sync)和[活动接口](https://api.simkl.org/api-reference/simkl/get-activities)先读活动，只获取已变化的片库数据。后台仅接受已有非空增量时间的连接，按原样传递前次确认的 date_from。当前授权已失效或远端快照变化时不会提前接受新位置。刷新与撤销仍遵循 [AUTH V2 令牌说明](https://api.simkl.org/api-reference/oauth2-tokens)。

系统安排 [BGAppRefreshTask](https://developer.apple.com/documentation/backgroundtasks/bgapprefreshtask)，模块只提供可取消的工作入口。保留 [WhenUnlockedThisDeviceOnly](https://developer.apple.com/documentation/security/ksecattraccessiblewhenunlockedthisdeviceonly) 保护。锁屏时能否被唤醒由系统决定，缺少可用凭据时停止。本轮没有引入常驻定时器、远端写权限或新的通用凭据文件。

钥匙串中的连接记录新增可选字段，旧记录缺省不开启。最多 16 项、编码后不超过 1,800 字节且连接记录不超过 3,900 字节时，保留核对所需的目录标识、名称、年份、类型、状态、活动与计数。超过任一暂存阈值时只记录本次标识、时间和数量，不保存部分作品。阈值是本地实现预算。无法保存时保留原确认位置。应用重启后基于现有片库重建预览，确认时重新核对授权、活动、档案和本机版本。

## 2026-12-24 · F3/F8-31 Simkl 系统登录与 PKCE

采用 [Simkl V2 浏览器流程](https://api.simkl.org/api-reference/oauth2-authorization-code) 和 [Apple ASWebAuthenticationSession](https://developer.apple.com/documentation/authenticationservices/aswebauthenticationsession)。使用系统随机源分别生成两组 32 字节随机值，CryptoKit SHA256 计算 S256。回调必须匹配固定地址，严格核对 state 和解码后的 iss 等于 https://simkl.com。错误回调也需核对这些字段。仅向固定 HTTPS 令牌端点发送一次授权码和验证值。应用从发起起保守限制整个流程十分钟。迟到、超范围或无法绑定的有效令牌尽力撤销，不能据此证明服务端已删除授权。

## 2026-12-24 · F3/F8-30 Simkl 分段增量与 Jellyfin 临时配对

[Simkl 同步指南](https://api.simkl.org/guides/sync)与[片库接口](https://api.simkl.org/api-reference/simkl/get-all-items)规定，遇到 HTTP 400 且 error 为 max_items 时，先分 movies、shows、anime，再仅对超限类型按状态拆开。电影没有 watching 和 hold。每个子请求沿用已确认的 date_from，单个空分段可以返回空对象。超限父请求下的所有分段均为空、响应类别或状态错误、标识重复、活动变化时拒绝合并。最多尝试 17 个片库请求，其中最多 13 份有效分段。单状态仍超限时不循环重试。

[AUTH V2 令牌说明](https://api.simkl.org/api-reference/oauth2-tokens)明确刷新令牌复用且访问令牌更新。刷新若越过原授权边界则停用读取。HTTP 403 不触发反复刷新。若设备授权响应包含额外权限，拒绝保存并尽力撤销。仍需用真实公开客户端确认上一阶段记录的 PKCE 分歧。

Jellyfin 的[配对入口](https://github.com/jellyfin/jellyfin/blob/master/Jellyfin.Api/Controllers/QuickConnectController.cs)和[服务端管理器](https://github.com/jellyfin/jellyfin/blob/master/Emby.Server.Implementations/QuickConnect/QuickConnectManager.cs)支持带客户端和设备信息的 POST 申请，当前实现使用六位配对码和十分钟期限。按[用户控制器](https://github.com/jellyfin/jellyfin/blob/master/Jellyfin.Api/Controllers/UserController.cs)在用户明确批准后直接 POST 交换密钥，避免在 URL 中传递密钥。按[会话实现](https://github.com/jellyfin/jellyfin/blob/master/Emby.Server.Implementations/Session/SessionManager.cs)核对设备和用户，保存前再查询当前用户。按[会话控制器](https://github.com/jellyfin/jellyfin/blob/master/Jellyfin.Api/Controllers/SessionController.cs)请求注销，预期 204。只对本次配对返回且设备匹配的会话发出注销。Quick Connect 属于 Jellyfin 原生个人登录，不提供 Simkl 那样的 OAuth 范围约束。未请求其他用户列表或远端写入播放记录。

## 2026-12-24 · F3/F8-29 Simkl OAuth 和片库增量

[Simkl 认证概览](https://api.simkl.org/authentication) 的 PKCE 概括与[设备流程](https://api.simkl.org/api-reference/oauth2-device)、[设备端点](https://api.simkl.org/api-reference/simkl/oauth2-device) 及[令牌端点](https://api.simkl.org/api-reference/simkl/oauth2-token) 的具体字段存在差异。当前按设备流程发送 client_id 与 media:read，换取令牌时使用 device_code 授权类型。未发送私钥，未注册回调。授权码流程另有 [PKCE S256 参数](https://api.simkl.org/api-reference/oauth2-authorization-code)。真实联调第一项是验证注册公开客户端可否按设备端点说明工作。若服务要求其他参数或拒绝该客户端，停止并核对官方说明，不降级到旧版 PIN，也不把私钥放进安装包。

按[刷新和撤销说明](https://api.simkl.org/api-reference/oauth2-tokens)使用刷新令牌请求撤销，成功响应只表示服务接受该请求。设备码仅在授权页暂存。访问令牌和刷新令牌保存在解锁时可用、限本机的钥匙串，不同步到其他设备。按[请求规范](https://api.simkl.org/conventions/headers)携带应用标识，按[账号设置](https://api.simkl.org/api-reference/simkl/get-user-settings)仅提取 account.id，登录和刷新后核对。需要验证只读 scope 是否允许返回该字段。

依据[同步指南](https://api.simkl.org/guides/sync)及[活动端点](https://api.simkl.org/api-reference/simkl/get-activities)先读取活动，再按上次确认的顶层 all 原文传入 date_from。片库各状态均未变化时跳过作品请求。确认前再次检查活动，变化则放弃过时预览。活动时间不保证跨请求的一致性快照。[片库端点](https://api.simkl.org/api-reference/simkl/get-all-items)和[标识规范](https://api.simkl.org/conventions/standard-media-objects)区分电影和电视目录。动漫只接受明确为 tv 且有 TMDB 标识的作品。没有请求虚拟集、付费重看或用户评分增量。仅收到移除时间时无法推断被删作品，保留本地数据。

## 2026-12-24 · F3/F8-28 跨会话续读和授权用户核对

[Trakt 同步合同](https://github.com/trakt/trakt-api/blob/master/projects/api/src/contracts/sync/index.ts) 和[活动响应定义](https://github.com/trakt/trakt-api/blob/master/projects/api/src/contracts/sync/schema/response/lastActivitiesResponseSchema.ts) 给出已授权用户的活动时间。本机进度同时比较 movies.watched_at 和 episodes.watched_at，两者均须可读。历史存在补录，不按最后观看日期截断。读取前后和确认时复核活动，按[官方分页指南](https://github.com/trakt/trakt-api/blob/master/projects/developer/src/lib/guides/pagination.md) 校验服务端有效页长、数量和上页核对字段。已核对至末页且活动未变时省略历史请求。发生变化或想重试跳过项时可从头重新扫描。不能据此断言服务端没有任何变动。

[Jellyfin 用户控制器](https://github.com/jellyfin/jellyfin/blob/master/Jellyfin.Api/Controllers/UserController.cs) 的 Users/Me 端点读取令牌用户，未绑定用户的令牌可能返回 400。[项目查询控制器](https://github.com/jellyfin/jellyfin/blob/master/Jellyfin.Api/Controllers/ItemsController.cs) 保留旧路径兼容，同时接受 Items 查询的 UserId。按[服务端授权处理](https://github.com/jellyfin/jellyfin/blob/master/Jellyfin.Server.Implementations/Security/AuthorizationContext.cs) 使用 MediaBrowser 授权头。只使用用户自己提供的可信 HTTPS 服务。用户未提供旧 ID 时，只在已验证 GUID 的标准大小写和连字符形式中寻找唯一已存来源。存在多个来源时停止并要求核对旧 ID。

位置文件按档案分开，位置条目按来源分开。本机数据库文件标识用于拒绝直接复制的位置文件。每次写位置时核对文件修订号，并与其他本机写入共用 SQLite 写锁。先提交历史，再单独原子保存位置。若中断则可能重读，不会提前跳过未提交历史。空档案原地恢复保持同一个数据库文件标识，须在恢复事务提交前另行使有效位置失效。若此后数据库提交失败，可能需要重新读取位置。两种存储不共享一个原子提交。

## 2026-12-24 · F3/F5/F7-27 历史续读、播出日期和可逆冲突选择

[Trakt 官方分页指南](https://github.com/trakt/trakt-api/blob/master/projects/developer/src/lib/guides/pagination.md) 说明实际页长可能小于请求值，也提示个别端点可能提供占位总数。此实现仅针对 [同步历史合同](https://github.com/trakt/trakt-api/blob/master/projects/api/src/contracts/sync/index.ts) 中的只读历史。按响应中的有效页长核对页码、总页数、总项数与实际行数。缺失全部元数据时只允许预览已读单页，缺部分字段或数量矛盾则终止。总数及边界一致仍不能证明远端提供一致性快照。没有持久化游标，也未按观看日期截断旧记录。

每次最多选读 10 页，每页请求 100 条。续读时另取一次前页，由相同账号逐项比较记录标识、目标和观看日期。单响应 8 MB、整批累计 16 MB 上限，包括重读边界。网络层接收完成后检查字节数，尚未验证极大响应的峰值内存。

仅日期的剧集条目采用公历日期文本，按本地设备日历计算今天和七天边界。未知播出时区和时间不换算为本地播出时刻。历史版本切换在 SQLite 写事务中核对来源、事件及作品和单集归属，再交换两条原始载荷。不会添加额外观看次数，也不会丢弃其他冲突副本。

## 2026-12-24 · F8-26 开发宿主界面回归

用独立的开发宿主运行 XCUIApplication，测试不调用真实资料查询，不预填用户身份。通过元素状态等待异步存储和页面退出，避免在动画期间按固定时间抓图。成功和失败都保留 [XCTest 截图附件](https://developer.apple.com/documentation/xctest/xctattachment/init(screenshot:))。为兼容较早的 Xcode，弹窗消失使用 XCTNSPredicateExpectation 和 XCTWaiter 等待 exists 变为 false。

统计按传入日历计算左闭右开的范围，避免 UTC 年界附近的记录被归到错误月份。未知日期仅进入全部时间的合计和明细，年份分组的合计可能低于全部时间。作品数按目标作品 ID 去重，多集和重看仍分别计入观看记录。

## 2026-12-24 · F7-25 非空档案合并

SQLite [PRAGMA data_version](https://www.sqlite.org/pragma.html#pragma_data_version) 只能在同一连接比较，针对其他连接的写入。[累计修改计数](https://www.sqlite.org/c3ref/total_changes.html) 用于本连接的变更。预览绑定连接 UUID、档案和两个计数。提交在 BEGIN IMMEDIATE 获取写锁之后重查，拒绝过期预览。预览只在内存中保留，无新增外部依赖。

TMDB 作品按媒体类型和外部 ID 对齐，集按已确认的作品、季及远端集 ID 对齐。本地剧集编号只在各自作品内有意义，跨设备不得依据季号、集号或标题猜测同一集。影片推荐、片长与服务器位置均不生成观看事件。

### 先前阶段

## 2026-12-24 · F3-24 多页读取

参照 [Jellyfin BaseItemDtoQueryResult](https://typescript-sdk.jellyfin.org/interfaces/generated-client.BaseItemDtoQueryResult.html) 的可选偏移及总数和 [Emby 用户条目接口](https://dev.emby.media/reference/RestAPI/ItemsService/getUsersByUseridItems.html) 的 StartIndex、Limit 与用户授权要求。文档核对及合成响应不能代替真实授权。服务端不提供稳定快照时，偏移翻页无法证明不存在重排或漏项。

## v1 接入依据

- [SQLite Online Backup](https://www.sqlite.org/backup.html) 用于一致性导出。恢复从限长副本解码，只把通过校验的业务数据写回本地表。任何触发器、未知表、身份不匹配或事务中途失败均拒绝恢复。
- [Trakt 身份与权限](https://trakt.docs.apiary.io/reference/users/settings/get-settings)、[请求头](https://developer.trakt.tv/docs/required-headers) 与 [API 主机](https://developer.trakt.tv/docs/api-url)。读取身份后仅用稳定来源键关联历史，字段缺失则拒绝导入。旧手填 UUID 不自动迁移，可能重复的同一作品事件须人工复核。服务器来源键基于平台与 HTTPS 用户端点，账号 ID 由用户指定，尚未实测身份与令牌归属。更换服务器域名会生成新来源。
- [TMDB 电影榜](https://developer.themoviedb.org/reference/movie-top-rated-list)、[剧集榜](https://developer.themoviedb.org/reference/tv-series-top-rated-list)、[人物](https://developer.themoviedb.org/reference/person-details)。只从具体榜单端点推导缺省媒体类别，人物响应须与请求 ID 一致。未取得真实服务凭据，不能确认可用性或商用权限。
- [UIKit 缩略图](https://developer.apple.com/documentation/uikit/uiimage/preparethumbnail(of:completionhandler:)) 用于模块内海报内存缓存。未引入第三方包、资产或代码。使用 Apple 系统 API、系统 SQLite 和 Swift 标准库。

## 历史记录（以下为各阶段当时状态）

- Jellyfin UserItemDataDto: https://typescript-sdk.jellyfin.org/interfaces/generated-client.UserItemDataDto.html 。Played、PlayCount、LastPlayedDate、PlaybackPositionTicks 是状态快照字段。ticks 转换为播放位置秒，不是观测时长，不由累计次数编造历史。
- Trakt sync history: https://trakt.docs.apiary.io/reference/sync 。稳定 64 位历史 ID、观看日期、电影/剧集身份。保留不同重看 ID，时长未知。OAuth、分页未实现。
- Trakt 元数据缓存：https://developer.trakt.tv/docs/caching-and-fresh-data 。
- Plex、Emby、Simkl、Bangumi、TMDB 仍需真实接口授权、套餐、限流、条款与署名验证；没有真实账号连接。
- 生产数据库候选：https://github.com/groue/GRDB.swift 。依赖与许可证待审计。当前原型采用系统 SQLite 与原创 Swift，不引入外部源码。
- 用户提供十张参考截图，提取的原创产品与 UI 决策见 UI_SPEC.md，原图和私有记录不入库。

## F0-09
TMDB 官方接口参考：https://developer.themoviedb.org/reference/search-multi 、https://developer.themoviedb.org/docs/authentication-application 、https://developer.themoviedb.org/docs/image-basics 。请求使用用户 API Read Access Token，HTTPS Bearer，钥匙串保存，无内置密钥。电影/TV ID 分离，过滤人物及成人标志，动漫手动归类，海报路径校验。真实账户联网、配额、商用许可及正式署名/logo仍待核验。未引入外部代码。

## F0-10
TMDB TV详情 https://developer.themoviedb.org/reference/tv-series-details 、季详情 https://developer.themoviedb.org/reference/tv-season-details 、周热门 https://developer.themoviedb.org/reference/trending-all 。外部ID稳定映射，片长不当观看时长；只把明确手动单集记录计入当前进度。原生视觉参考见 UI_SPEC.md。

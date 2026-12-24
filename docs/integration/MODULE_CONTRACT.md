# Multi-App Shell 接入合同 v1

合同基线 `663a19e09f001c22f4b0e5a4c9026f57d798c628`。接入工作以本文件和实际签名为准。iOS 17+，Swift 5 语言模式，保留 Bundle ID `app.darkspace.playlog`。新系统使用原生导航和工具栏。未把原型入口、合成内容、开发工具或 Widget 放进应用 target。

## 编译和注册

唯一应用入口 [PlayLog](../../ios/App/PlayLog.swift) 加载 [PlayLogHost](../../ios/AppShell/PlayLogHost.swift)。XcodeGen 直接链接本地包的 UI 与 Core 产品。Core 用于模块公开的快照预检、书籍摘要通道和影视持久化错误分类。开发宿主各自保留，使用独立 Bundle ID。两包均用系统 SQLite，Clang 模块分别叫 BookLogSQLite、CSQLite。书籍还使用系统 zlib。包名、目标名、偏好键、资源名不得与其他模块冲突。

| ID | 工厂与切换入口 | 存储与账号 |
|---|---|---|
| games | Home() 通过 gameSwitcher 取得动作。今天、我的 → 设置 | 原 playlog-local.json、playlog-outbox.json、账号账本、PC vault 和缓存位置。Keychain 服务 app.darkspace.playlog.sync |
| books | BookLogRoot(databaseURL:presentSwitcher:)。阅读、我的、读取失败与隐私暂停页 | Application Support/BookLog/Database/reeden-staging.sqlite。恢复档案指针由模块所有。偏好 booklog.*，Keychain 服务 app.darkspace.booklog.webdav.v1，按档案隔离 |
| film | FilmLogRoot(presentSwitcher:)。片库、档案 → 设置 | Application Support/FilmLog/film.sqlite。偏好 FilmLog.*，独立海报内存缓存。TMDB 服务 app.darkspace.filmlog.tmdb，Simkl 本机 Keychain，其他令牌限当前连接页面 |
| music | 仅预留枚举，不注册 | 无目录、凭据或任务 |

所有应用共享一个系统沙盒。隔离依赖显式路径、连接身份、数据库归属检查与模块权限约定。同步只使用发起模块的数据库、账号与来源，后台任务不可根据当前显示 ID 选择写入位置。宿主不接收来源访问令牌。第七轮新增的专用传输凭据与业务账号隔离。不注册外部链接。第五轮仅增加 BookLog 的系统后台刷新标识，详见下文。小组件仍限开发原型。应用内的阅读摘要指令见下文。

## 切换和恢复

[注册中心](../../ios/AppShell/ModuleRegistry.swift) 决定可用集合，未知 ID 及重复项在加载时移除，缺项按注册顺序补全。至少启用一个应用。偏好损坏回到游戏。禁用当前应用时按排序选择下一个可用入口。停用只隐藏入口，数据库、授权与历史均保留。

[宿主](../../ios/AppShell/MultiAppShell.swift) 以 SwiftUI 原生 sheet 显示切换器。存在修改时禁止下滑关闭，点取消需确认放弃。新窗口默认沿用最近打开的应用，可通过可选字段 launch 固定启动入口。旧 v1 数据可直接读取。已有窗口优先恢复可用的场景选择。完成后存放统一的版本化偏好，窗口单独记忆选择。[场景声明](../../ios/AppShell/Info.plist) 启用 iPad 多窗口，UI 根按窗口保存选择。提交时只合并相对原草稿修改过的启停项、启动偏好和排序。仅管理应用不会改写另一窗口最近打开的应用。排序或启动偏好冲突、合并后全部关闭或所选应用已被另一窗口停用时，放弃本次提交并提示重新打开。应用根按首次使用延迟挂载，排序与切换不会更换根身份。隐藏根不参与触控或辅助功能，收到 inactive，游戏暂停轮询，书籍按授权及时间限制刷新。各应用单独控制色彩与导航。运行中保留的导航栈或草稿不保证在系统终止后恢复。

添加新模块须同时补描述符、工厂、包依赖、命名空间审查与切换测试。工厂不读取业务文件。打开数据库失败的状态在模块内提供重试或切换，不静默重建。没有动态下载代码或全局业务底栏。

## 本地阅读摘要

[宿主快捷指令](../../ios/AppShell/BookLogSummary.swift) 复用 BookLogCore 的 ReadingDigestChannel，独立目录为 Application Support/BookLog/Automation。App Intent 要求本机解锁，仅读取汇总文件，不启动同步、不打开数据库、不使用 App Group。用户先在 BookLog 授权。模块未启用、偏好缺失或损坏、未授权、失效或撤权时不返回数值。摘要入口对 v1 偏好执行严格检查。重复字段、重复或未知应用、失效的启动项和未知字段均不返回数值，不能沿用切换器对损坏配置的容错修复。跨日、跨时区或满两小时须重新生成。隐藏入口不会撤销同一档案的授权，撤权在书籍设置内操作。档案切换前须完成撤权。源隐私暂停时旧窗口的导入预览和发布权限失效。

## 备份边界

[备份中心](../../ios/AppShell/BackupCenter.swift) 接收用户主动选择的已导出文件。PlayLog 互传 JSON、BOOKLOG1 便携备份和带校验的 FilmLog/1 各最多一份。组合上限为 64,000,000 字节，更大的文件继续用模块入口。PlayLogSet/1 带长度受限的 JSON 清单和每份文件的 SHA-256，拒绝重复字段、重复模块、错标、截断和尾随数据。整包读取要求所有成员通过。交互审阅仅在清单及边界完整时允许勾选通过外层和内层校验的文件。损坏成员不可选。已有同类且相同的文件直接跳过，其他同类文件须逐项选择并二次确认，仅替换本次选择。取消审阅不会写入应用。旧版明文文件的校验和不能认证来源。不得加入密钥、原始账号导出、实时数据库或 Cookie。

[组合备份](../../ios/AppShell/BackupSet.swift) 只接受当前客户端原始游戏互传输出。用 MobileTransfer 解码、个人资料规则和同格式重新编码比对，拒绝多余字段。书籍由 PortableBackup.unpack 核对清单、长度和 CRC，再由 ReedenStore.stageSnapshot 检查结构、关联与隐私条件。影视核对内部摘要，再由 FilmBackupInspector 只读检查库结构。检查在各自临时目录中完成，结束清理。宿主不实现任何模块的 SQL。分批添加与拆包失败保留旧选择。外层文件摘要正确也必须通过内层检查。

拆包只提取文件。游戏自行核对冲突及设备回执。PC 档案、周目与其他单独备份仍需原入口。书籍在隔离目录验证并切换档案，影视保留空库恢复，并允许在预览后对非空库只追加。预览绑定档案和连接版本，提交前再验证。写入失败回滚，成功后无自动撤销。宿主不安装 SQLite 文件，不提供跨库一键覆盖或分布式回滚。旧版客户端不支持 BookLog v9，升级前须另存原版快照。

### 密码文件合同 v1

[BackupLock](../../ios/AppShell/BackupLock.swift) 提供无状态的加密与认证解密。文件头为以下 16 字节 ASCII 常量之一，末尾含单个换行 LF。接着是 16 字节随机盐、12 字节随机 nonce、密文和 16 字节认证标签。附加认证数据是文件头和盐。开销固定为 60 字节。密文覆盖完整的原格式，认证通过后仍由模块执行原始格式、身份、冲突和轮次验证。

| 文件头（省略 LF） | 载荷 | 明文限额 |
|---|---|---|
| PlayLogLocked/1 | 组合包 PlayLogSet/1 | 64,000,000 字节加上最多 8,192 字节外层结构 |
| GameLogLocked/1 | 游戏 GameRelay JSON | 24,000,000 字节 |
| BookLogLocked/1 | 书籍 BOOKLOGSYNC1 | 16 MiB |
| FilmLogLocked/1 | 影视设备间增量 | 8,000,000 字节 |
| BookBakLocked/1 | 书籍独立备份 BOOKLOG1 | 64,000,000 字节 |
| FilmBakLocked/1 | 影视独立备份 FilmLog/1 | 64,000,042 字节，含 10 字节头与 32 字节摘要 |

- 密码按 NFC 规范化后取 UTF-8。至少 12 个字符、至多 1,024 字节，禁止全空白与 NUL。每次导出独立随机盐，PBKDF2-HMAC-SHA256 600,000 次派生 32 字节密钥，使用 AES-256-GCM。算法、循环次数和大小上限由实现固定。参考 [Apple CommonCrypto](https://github.com/apple-oss-distributions/CommonCrypto/blob/main/include/CommonKeyDerivation.h)、[CryptoKit](https://developer.apple.com/documentation/cryptokit/aes/gcm) 和 [OWASP 参数建议](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html)。
- 手工交换和组合备份不持久化密码或派生密钥。分离用途的闭包随根注入。模块内确认、取消或切到后台时清理密码状态。密码派生在后台线程执行，运行中的系统派生调用返回后才能观察取消。不能保证 Swift 字符串的所有内存副本均已擦除。未提供找回密码功能。
- 受保护文件不能跨用途解密，改写头部也不能通过认证。认证失败不尝试明文恢复。加密未覆盖数据库本体、外部原件、旧版导出、模块私有的恢复副本或已拆出的文件。文件名、长度、用途仍可见。密码应经独立渠道传递。仍需向对端核实身份，避免不可信的首轮配对。
- 游戏按会话、设备、轮次和父摘要确认，首包后才确定对端。先生成密文，再核对预览与本机状态并提交可重发的轮次。文件选择器取消时可重发。书籍按档案、配对、轮次、回传标识和逐行摘要比较，保存后再确认游标，待发记录未变时可以补存。接收时对删除及并行变更逐项决定，应用前另存副本。两种交换不回写 Reeden、不授予后台网络权限，也不替代原 v1 目录传输。

## 原生行为参考

[环境生命周期](https://developer.apple.com/documentation/swiftui/environmentvalues/scenephase) · [外观偏好传播](https://developer.apple.com/documentation/swiftui/view/preferredcolorscheme(_:)) · [iPad 窗口](https://developer.apple.com/documentation/swiftui/windowgroup) · [本机解锁策略](https://developer.apple.com/documentation/appintents/intentauthenticationpolicy/requireslocaldeviceauthentication) · [快捷指令注册](https://developer.apple.com/documentation/appintents/appshortcutsprovider) · [测试矩阵](TEST_MATRIX.md)

## 第三轮读写约束

- 选择文件后使用 [NSFileCoordinator](https://developer.apple.com/documentation/foundation/nsfilecoordinator/coordinate%28readingitemat%3Aoptions%3Aerror%3Abyaccessor%3A%29) 提供的 URL 读取。[StableBackupFile](../../ios/AppShell/StableBackupFile.swift) 拒绝末级符号链接及非普通文件，按块读取，复核描述符、路径身份、长度和时间。临时目录及宿主写出的校验文件分别限制为 0700 与 0600。iOS 请求完整文件保护，设备锁定和真实文件提供器行为待验。
- 游戏导入不继承设备登录授权，拒绝重复选择和不唯一的索引。iOS 端复核 PC 完成标记、重复内容和游标缺口。独立 Agent 和交换格式不变。
- 书籍激活预览须与当前档案指针一致。同进程内核对旧值和原子替换指针共用一把锁。前提为应用是唯一写入进程。任何账号存在来源隐私暂停时阻断新分享副本。已导出的外部副本由用户管理。
- 影视导入确认绑定授权身份和本地版本，跨页校验连续性。清除连接页凭据仅影响本次会话。只有同来源、同事件的冲突副本可以替换当前统计版本。事务同时保留原始字节，失败回滚。此操作不能撤销整次导入。

## 第四轮前台检查、切换与隐私

[切换器](../../ios/AppShell/AutomaticCheckControls.swift) 对所有窗口共享一个主线程写入者。独立键 `app.darkspace.shell.automaticChecks.v1` 只保存版本、修订 ID、全局暂停状态和按应用暂停的 ID。旧客户端无此键时沿用各模块授权。损坏、未知字段或写回核对失败会在当前进程中暂停检查。修复后各项仍暂停。恢复操作检查显示确认框时的版本，另一窗口修改后需重新确认。设备写入被拒绝时不能保证重启后持久化。

[宿主](../../ios/AppShell/PlayLogHost.swift) 仅在窗口活跃、模块可见、已启用且没有暂停时传入允许值。允许值本身不提供账号权限。手动操作、设备同步与外部授权各有独立入口。

| SwiftUI 环境键 | 模块执行边界 |
|---|---|
| `gameAutomaticRefreshAllowed` | 控制本机 Steam 和 GOG 公开资料定时读取、网页登录就绪自动读取、Epic 资料自动匹配。按账号重新核对身份、账本修订和冷却时间。只通知已落盘的库变化。PC 历史按设备与范围从全量回执复核游标 |
| `bookLogAutomaticRefreshAllowed` | 只读指定 HTTPS WebDAV 文件。进入时刷新和持续前台检查分别授权。设备连接和资源绑定条件请求。200 与 304 都重新检查读前版本。导入计划绑定本地连接、来源账号和数据库变更计数，冲突或取消时回滚。设备回执不随便携备份传递 |
| `filmLogAutomaticRefreshAllowed` | 控制自动海报、周热门和季集请求。用户主动打开的资料与同步单独处理。Jellyfin 使用个人令牌核对 /Users/Me。Trakt 则按用户确认保存位置，每次提供凭据，活动变化重新核对。历史和本机位置分步提交，失败可重复读取，不提前推进位置 |

Trakt 位置文件包含敏感元数据，留在 FilmLog 档案目录，不能附在诊断或组合备份里。原地恢复使旧位置失效。清空连接页或本机位置不会撤销服务端授权。WebDAV 使用 Apple CryptoKit 生成回执键，非 Apple 测试构建的替代键不保证跨进程命中。

[ScenePrivacy](../../ios/AppShell/ScenePrivacy.swift) 按场景观察失活、后台和重新激活，在应用自己窗口的内容上方覆盖不透明视图。遮罩本身不修改草稿。密码输入和解锁预览另有后台清理规则。范围不包括其他系统窗口，无法防止活跃时截屏。需要在真机核对应用切换预览、授权弹窗和多窗口。设计依据见 [Apple 后台界面准备指南](https://developer.apple.com/documentation/uikit/preparing-your-ui-to-run-in-the-background)。

## 第五轮后台调度与增量合同

### 宿主和 BookLog

[App 代理](../../ios/AppShell/BookWakeBridge.swift) 在应用启动结束前注册一次 `app.darkspace.playlog.books.refresh`。Info.plist 只声明 fetch 和该任务。第七轮保留旧标识，系统唤醒由宿主统一分配，各模块不自行注册。书籍开发宿主默认隐藏后台选项。Reeden 和 Simkl 的授权变更通知没有载荷，宿主只向模块查询当前授权状态。

1. [调度器](../../ios/AppShell/BookWake.swift) 读取严格校验的切换设置并复核系统限制、全局与分应用暂停、书籍启用和设备保护状态。只有全部通过才询问 BookLog。无授权会取消排队，暂时无法读取时不视为授权或撤销。锁屏收到已安排的任务时不联网，允许延期。
2. 仅在后台投递且授权有效时调用模块。前台抢占、锁定、撤权、暂停或到期时取消。完成回调按任务 ID 区分，迟到的回调不能结束新请求。模块 18 秒发起取消，宿主有 20 秒保护。最短间隔可选 30 分钟、2 小时、6 小时、24 小时。连续失败按 30、60、120、240 分钟退避，取两者较长时间。启动前在偏好中记下未结束状态，结束后写回结果。旧任务收到取消但还未退出时不会重入。锁屏提前投递不能清除已有退避。偏好写入不具有断电事务保证。系统可推迟或完全不唤醒。进程重启后复核最近一次任务结果和时间，拒绝过早投递。聚合状态不包含账号、标题、链接或错误正文。
3. 书籍模块使用不可交互的设备 Keychain 连接，授权绑定档案、数据库文件、连接和本次同意。只读一个 HTTPS .red 资源，后台最多 12 MiB、50,000 行，和前台共用条件请求回执与互斥。变更后重新核对授权、数据库版本及隐私状态。详见[模块交接](../book/HANDOFF.md)。

系统接线参考 [Apple 注册约束](https://developer.apple.com/documentation/backgroundtasks/bgtaskscheduler/register%28fortaskwithidentifier%3Ausing%3Alaunchhandler%3A%29)、[后台执行策略](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app)和[过期处理](https://developer.apple.com/documentation/backgroundtasks/bgtask/expirationhandler)。

### 游戏和影视

- 游戏目录按 v1 全量传输、在本机增量合并。检查点保留最近 32 份包的摘要和缺项摘要，按来源设备隔离。相同输入跳过，近期旧包拦截。单包上限 24 MB，收件最多 12 台设备及合计 48 MB。已提交的账号、游戏库与个人资料各自推进本机进度，进度文件与业务数据库没有跨库原子提交。中断后先检查当前记录。不得把近期窗口当作全部历史防重放保证。
- FilmLog 的 [Simkl 设备授权](https://api.simkl.org/api-reference/oauth2-device) 只申请 media:read。设备码与批准链接仅临时展示。Keychain 服务 `app.darkspace.filmlog.simkl.oauth2` 存放按档案隔离的授权和确认位置。前台自动检查须单独开启。暂停时 Simkl 连接的授权轮询和手动读取一并暂停，断开及迟到授权清理独立处理。
- 读取增量前核对账号、档案和本地位置，确认前再检查远端活动和本地版本。用户确认后提交，跳过项须明确同意。SQLite 写入与保存位置分步进行，位置未确认时应重新读取。账本缺失、移动或不匹配时需从头核对。远端移除不触发本机删除。仅凭媒体状态不新增历史。详见[影视交接](../film/HANDOFF.md)。

### 第六轮交互授权

- Simkl [授权码登录](https://api.simkl.org/api-reference/oauth2-authorization-code) 与设备码都只申请 media:read。移动客户端登记 `app.darkspace.filmlog://auth/simkl`。使用 [ASWebAuthenticationSession](https://developer.apple.com/documentation/authenticationservices/aswebauthenticationsession)，不在全局 URL 入口接收授权。S256、随机 state 与固定 issuer 逐次核对。系统浏览器临时失焦允许等待，启动和兑换需要活动场景。切到后台、停用、离页或暂停时取消。授权码和验证串不进入数据库。
- 服务端限制或响应超限时按类型、状态拆分。每段最多 20,000 项、8 MB，成功段合计最多 80,000 项、32 MB。重复身份、账号变化、分段时活动发生变化或单段失败时丢弃批次。暂停同时约束手动读取。撤销失败会停读，可独立重试。
- [Jellyfin 临时配对](https://jellyfin.org/docs/general/clients/quick-connect/) 要求 HTTPS。仅在用户确认批准后兑换。调用前后核对个人会话，禁止重定向。暂停后仍允许退出与注销。个人会话可能拥有写权限，本客户端只读取状态和请求注销。仅原手动令牌入口保留主动查询。异常退出或远端注销失败时在服务端复查设备。

## 配对自动交换与后台检查

### 授权和调度

- [WakePool](../../ios/AppShell/BookWake.swift) 合并系统请求日期，复用历史注册 ID。每个任务独立保存下一次请求时间、最近结果、失败次数和最短间隔。仅分发已到期项目。同一书籍或影视档案的后台任务串行执行。两项同时到期时，从上次记录中选择优先顺序，下次轮换。队列等待计入本次执行预算。旧任务取消后仍未退出时，另一项不得进入同一档案。等待结束后再次检查后台状态和授权。系统过期时只结束对应批次，旧完成回调不会再次提交结果。依据 [Apple 后台任务数量限制](https://developer.apple.com/documentation/backgroundtasks/bgtaskscheduler/submit%28_%3A%29)。
- [BookWakeBridge](../../ios/AppShell/BookWakeBridge.swift) 分发 Reeden 只读检查、Simkl 只读检查、游戏、书籍和影视各自的云交换。运行前复核启用状态、全局暂停、应用暂停、受保护数据和模块授权。用户回到对应前台也可触发到期的云任务。定时检查与系统调度均不保证实时到达。
- [CloudManager](../../ios/AppShell/CloudManager.swift) 只处理用户额外配置的目录。每个应用各用一个 Keychain 服务，禁止同步，使用[本机解锁可读](https://developer.apple.com/documentation/security/ksecattraccessiblewhenunlockedthisdeviceonly)可访问性。记录包含授权 ID、档案绑定、目录、用户名、服务器密码和文件加密密码。普通偏好仅存授权标记、运行结果和限频信息。单独留存的钥匙串条目不能恢复授权。撤销先中止运行并清除许可，再清理钥匙串。已发出的请求无法收回。
- 两个设备先手动配对，不能靠公开首包自动接纳新设备。新授权不能重发旧配置的未确认文件。手动推进轮次、设备或档案变化会使旧绑定失效。云端需要独立于服务器账号的加密密码，丢失后无法找回。密码保护范围与手工文件一致，服务器仍可见对象元数据。

### 传输与故障恢复

[CloudMailbox](../../ios/AppShell/CloudMailbox.swift) 从用户的专用 HTTPS WebDAV 目录读取固定文件 PlayLog.gamerelay、BookLog.booklogsync 或 FilmLog.filmlogsync。临时会话不使用共享凭据、重定向、Cookie 或磁盘缓存。限制响应长度、编码及强 ETag。不存在时只允许有发送权的一端以 If-None-Match 星号创建，覆盖只使用本轮 GET 返回的 If-Match。无删除和无条件覆盖。要求服务端正确实现 [HTTP 条件请求](https://www.rfc-editor.org/rfc/rfc9110.html#section-13)。无法抵御故意忽略前置条件的服务端，建议保留目录历史。

[CloudCycle](../../ios/AppShell/CloudCycle.swift) 通常执行一次 GET，按需执行一次条件 PUT。先核对授权和档案，再按所属应用验证密文、前驱、轮次和对端。业务模块先持久化可重发状态，完成加密后重查本机记录及授权。自动条件写入收到 412 时可额外执行一次 GET 和至多一次条件 PUT，具体限制见第十一轮。临时网络错误或回执丢失后按退避策略重新读取。只在相同前驱下重发，自身文件已送达则等待对端，合法后继包才能继续接收。对端没有变化也回传一次空回执。不会在同一次唤醒持续轮询。

[CloudConsent](../../ios/AppShell/CloudConsent.swift) 记录曾成功看到或提交云文件，以及自动创建时服务器已拒绝覆盖的情形。之后远端缺失、认证失败、明文替换、冲突或恢复空间不足会冻结自动处理。原绑定有效时可下载通过认证的密文。游戏和书籍从手工入口核对，影视的冲突在片库内处理。网络失败可反复出现，游戏多文件接收仍须按原分步恢复协议处理。BookLog 仅自动合并自建记录，有实际业务变化才生成恢复副本。恢复副本不会自动清理。旧游戏手动回执不能还原首次同步前已经丢失的全部嵌套项。

FilmLog 的 Simkl 后台授权与浏览器登录分开。后台仅暂存小批变化，超过数量或容量限制只记录提示。前台确认前复核账号、档案和两端版本。发生冲突时清除失效预览或重建选择，不自动写回远端，不根据片库状态生成观看记录。见[影视交接](../film/HANDOFF.md)。

[宿主隐私清单](../../ios/AppShell/PrivacyInfo.xcprivacy) 覆盖本应用偏好、容器及用户指定文件的元数据。BookLogCore 增加写入前磁盘空间检查，BookLogUI 声明本应用偏好。核对依据为 [Apple API 原因清单](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype)。发布前仍需合并检查 Xcode 生成的隐私报告与所有依赖。

## 第八轮跨设备交接

### FilmLog

1. [公开接口](../../ios/Modules/FilmLog/Sources/FilmLogUI/FilmLogCloud.swift) 只在宿主注入 filmLogCloudSupported 后显示配对入口。两端先在各自已存在的 film.sqlite 上生成、核对彼此的配对码。配对码用于标识设备，不能替代密码。目录与加密密码由用户另行确认，服务器只取得本应用的密文和必要的请求元数据。
2. [本机状态](../../ios/Modules/FilmLog/Sources/FilmLogCore/Store.swift) 写入同目录 film.sqlite.cloud.sqlite，存储归属、授权代次、收发基线、待发包、冲突和近期未采用的版本。只对已验证的主库和支持回滚日志的主库及配对库使用同一 SQLite 事务。不能把配对库当作备份或复制给另一台设备。授权前检查配置，发包前复查最新绑定与待发字节。重置提交后 pairingRevoked 携带档案 URL 通知宿主，立即取消在途许可、停止排队并冻结旧授权，用户仍可移除钥匙串凭据。
3. [增量协议](../../ios/Modules/FilmLog/Sources/FilmLogCore/FilmCloud.swift) 只允许一个对端。首次 404 由配对码字典序较小的一端创建文件。单包最多 256 行、8,000,000 字节，加密外层再增加 60 字节。验证发送方、接收方、轮次、确认编号、字段顺序和唯一键。接收变化后可用自身变化捎带确认，空回执无需再次确认。若条件写入失败，下一次先读当前版本，禁止把旧待发包直接发往新空目录。已观察的文件消失时停止。
4. [字段范围](../../ios/Modules/FilmLog/Sources/FilmLogCore/FilmCloudShelf.swift) 限于默认本地档案的片库、观看状态、季集、手工观影事件和日记、个人评分与影评、片单。按作品及单集标识映射本机 UUID。没有平台会话、原始采集事件、其他档案、来源游标或待确认预览。不会将缺项解释为删除。网络传送增量，本机在无法证明片库未变化时仍需扫描。
5. 接收冲突时保留本机值，待选版本落库后允许确认。已有未决版本遇到另一种修改会停止本轮。人工决定前重查双方内容。最多保留最近 10 项，每项一个可切回的版本，总量不超过 8 MB。配对重置会清除未确认包和冲突版本，用户应先备份并核对另一端。影视密文只可留存及在原目录恢复版本，不支持当作整库备份导入。无法恢复时应核对两端后重新配对并换空目录。

### 授权与文件

- Simkl 设备码遵循[设备授权接口](https://api.simkl.org/api-reference/oauth2-device)和 [RFC 8628 第 3.5 节](https://www.rfc-editor.org/rfc/rfc8628.html#section-3.5) 的限速与超时处理。收到 slow_down 后增加五秒，超时延长后续轮询，过期或撤权后不接受迟到令牌。服务端授权结果和真机回调仍需真实客户端核对。
- GOG 自动读取依赖已核对的玩家编号，手动预览不得替代自动授权。完整合并先核对 24 MB 上限与本机成员摘要，缺少旧父项证据时保留手工核对。原有游戏存储、PC 和 Agent 协议不变。
- Reeden 前台自动刷新和后台检查分别绑定档案，提交前再次读取授权。旧版无档案身份的前台许可需重新开启。并行重读需核对版本、轮次、起止日期、历史共享状态、书签和时长重叠，见[重读规则](../book/RESEARCH.md)。
- [文件保护](../../ios/AppShell/BackupLock.swift) 沿用 v1 算法。新增两个独立的认证文件头 FilmLogLocked/1 和 BookBakLocked/1，均以换行结束。后者由 bookLogBackupProtection 提供，仅包裹 BOOKLOG1，原文最多 64,000,000 字节。备份中心单独解锁后用原格式和临时 SQLite 验证，要求明确决定重复成员的替换。手动导出单项仍需确认明文风险。书籍同步、书籍备份、影视同步、游戏交换和组合包的认证用途不可互换。

## 第九轮自动交换与恢复

### 条件请求、撤权与调度

- [传输](../../ios/AppShell/CloudMailbox.swift)仅在同应用、同授权代次和上一轮无需回传时复用密文。每个应用在内存中最多留一份 4,000,000 字节以内的密文，三项合计至多 12,000,000 字节的载荷。该限制不包括运行中的请求、解密缓冲或数据库。没有持久缓存。响应声明 no-store 或 Vary 为通配符时不保留。锁屏、内存告警、断开、授权失效或出错时丢弃相应副本。
- 发送 If-None-Match 后只接受携带相同强 ETag 的 304，且必须已有匹配对象。无对象、弱标签、标签不一致、同标签返回不同字节都停止。304 仅省去下载正文，仍重新认证解密、核对配对并调用[应用决策](../../ios/AppShell/CloudCycle.swift)，本机有改动仍可条件上传。密文取回始终重新下载。依据 [RFC 9110 条件请求](https://www.rfc-editor.org/rfc/rfc9110.html#section-13.1.2)和 [304 响应](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.4.5)，这里额外要求满足后续 If-Match 的强标签。
- [控制器](../../ios/AppShell/CloudManager.swift)对三个应用分别记录蜂窝偏好，旧授权缺少字段时保留允许蜂窝的行为。关闭即取消该应用在途任务，下次请求使用限制后的 URLSession。切换不撤回已经送达服务器的操作。Reeden 自动读取的网络开关独立。解除本机配对会作废正在建立的授权，冻结旧授权并取消相应任务。书籍和影视按档案 URL 区分。仍须显式移除钥匙串凭据，在服务器另行撤权。
- [系统调度](../../ios/AppShell/BookWake.swift)共用一次唤醒，同档案串行。遇到尚未退出的旧任务时等待完成通知。等待中到期记为延期，避免给尚未执行的任务增加失败次数。最早允许尝试的时间不保证系统投递。五项任务各自授权，未增加系统标识或持久在线服务。

### 模块边界

- 游戏从不可变快照准备发包、重发和来包比较。提交仍按原顺序串行落盘。合法校验期间本机变化可退避重试，错误配对和已失效的待发包仍阻止发送。公开检查只处理选中且有效的 Steam 或 GOG 账号，批量撤权通知其他窗口。
- 自建书库空回包与重试不会跳过发送记录和末端变化复核。当前档案记住已断开的配对，不能推断对端已撤权。手工合并、备份及启用新档案前先核对空间，不能确认时停止。档案列表不自动回收副本。
- 影视首次成功写配对状态时在事务内将独立侧库从 v1 升至 v2，已确认行按键检索。旧客户端不支持 v2。业务主库、恢复文件与交换协议保持原格式。只有能证明上轮完整覆盖且数据库与待发状态吻合时才省去相应扫描，单批仍限 256 行。回退版本受数量与大小双重限制，重新选择前复查当前修订。
- [Simkl](../../ios/Modules/FilmLog/Sources/FilmLogUI/SimklConnection.swift)在分页、刷新、身份核对和提交预览等边界重新核实连接、权限与已确认位置。其他窗口停用前台自动读取后，旧读取得到的结果不得恢复旧授权或停掉另一项有效任务。仍由用户确认入库。

### 影视独立备份

[影片备份入口](../../ios/Modules/FilmLog/Sources/FilmLogUI/FilmBackupPage.swift)通过 filmLogBackupProtection 注入专用保护。独立文件上限 64,000,102 字节。加密只包裹带摘要的 FilmLog/1，旧明文需确认。解锁后仍按模块规则验证结构和归属再预览。组合备份中心仅识别组合包、书籍或影视备份三种受保护用途，拒绝将同步包作为备份。单次只解锁一个独立文件。组合总量仍以解锁后所有成员合计 64,000,000 字节为限，超限应在原模块中打开。临时替换选择不写入正式档案。

## 第十轮授权、增量与恢复

### 分应用暂停与服务器等待

- “自动收发”只控制对应应用的前台轮询和后台交换。关闭会取消正在发送或接收的任务，清除该通道的内存密文。保留配对、待发记录和本机钥匙串。可主动同步或取回文件。若宿主全局暂停、应用停用、设备锁定或从服务器收到有效的等待期限，手动入口仍受限制。解除自动暂停不会自动清除冲突冻结。旧授权缺少暂停字段时沿用原来的自动行为。
- [WebDAV 处理](../../ios/AppShell/CloudMailbox.swift)对 429 和 503 的 Retry-After 解析非负秒数和三种 HTTP 日期。只保留有效的未来截止时间，上限为收到时起 24 小时。缺失、过期或无法解析时仍按临时错误退避。参考 [RFC 9110 第 10.2.3 节](https://www.rfc-editor.org/rfc/rfc9110.html#section-10.2.3)、[日期格式](https://www.rfc-editor.org/rfc/rfc9110.html#section-5.6.7)及 [RFC 6585 第 4 节](https://www.rfc-editor.org/rfc/rfc6585.html#section-4)。GOG 公开接口的等待单独适用于本机 GOG 账号，Steam 不受影响。
- [调度](../../ios/AppShell/BookWake.swift)将系统预留时间与各应用最近一次前台或后台尝试、失败退避、服务器期限分别比较。调度和投递时都选择本任务允许的较晚时间，另一应用到期仍可运行。服务器期限届满后重新读取与核对，不直接重放旧 PUT。取回文件遭遇限流也要等待，不因此解冻冲突。等待期限不会改变用户选择的检查间隔。
- [同步诊断](../../ios/AppShell/CloudSettings.swift)读取当前授权的单条本机回执，展示发起方式、最近检查与成功时间、失败类别和服务器等待时间。没有账号、口令、目录、文件正文、响应头或服务器原始报错。成功仅说明本机检查或提交结束，不能证明对端已经收到。撤销删除本机回执。发出后的网络请求仍可能落到服务器。

### 采集与重试

1. [Simkl](../../ios/Modules/FilmLog/Sources/FilmLogUI/SimklConnection.swift)按已确认身份与档案保存前台最短间隔，四档为 15 分钟、1 小时、6 小时与 24 小时。前后台共用最近自动尝试时间，前台选择不改变后台调度档位。限流、临时网络错误或服务故障后自动读取逐次等待 30 分钟、1 小时、2 小时、4 小时，最多 4 小时，仍需满足更长的用户间隔。用户可主动读取核对。成功读取清除失败退避，取消和撤权不会复活过期授权。断开连接先停止两种自动读取，再核对原授权身份。视频平台不会收到本机写入。
2. 已保存 Reeden 连接遇到 401 或 403 时保留授权设置，暂停自动读取。手动成功验证对应连接及当前档案后可清除暂停，条件响应必须匹配原有回执。未授权的自动读取不会因此开启。

### 传输和冲突

- 游戏以原档案的精确字节为依据，在后台准备写入内容和回执。发布前再次分块比对原文件和授权。已落库步骤先写进度再响应取消。最终原子写入和顺序控制仍在主执行器上。手动文件读取取消或窗口失活后丢弃旧任务预览。
- [书籍](../../ios/Modules/BookLog/Sources/BookLogCore/BookExchangeStore.swift)用原版交换格式分轮发送长笔记。每包至多 16 MiB，总行数仍限 50,000。仅实际发送的记录进入本轮确认范围，下轮重新读取尚未发送的笔记。合并前计入本机未发记录和保留的两版笔记。本机保存中断时仅记录待核对指纹及轮次元数据。重新选择原文件，经用户确认才能恢复推进。核对期间自动发送等待。放弃不改动外部文件。
- 影视按稳定键分页，收到对端记录时只查询需要的关联内容。断点必须与原包和库状态匹配。条件不成立时重新扫描，不能依靠进程内提示跳过变更。原协议每批至多 256 行、8 MB。档案变动和冲突复查独立于分页。
- [单项加密导出](../../ios/AppShell/BackupLock.swift)只处理已校验过的临时选择。书籍和影视沿用 BookBakLocked/1 与 FilmBakLocked/1。游戏导出只含游戏的 PlayLogLocked/1 组合包，不生成设备交换包。使用用户新设的密码加密新副本，旧文件和旧密码不变。明文仍需单独确认。系统将锁定受保护数据时，备份中心取消任务并丢弃本机临时选择及待导出对象。不能撤回文件提供方已经接收的文件。

## 第十一轮 · 并发写入、授权和文件核对

### 云端版本冲突

- [CloudMailbox](../../ios/AppShell/CloudMailbox.swift) 只将条件 PUT 的 412 返回为版本竞争。HTTP 条件和前置条件失败语义见 [RFC 9110 §13.2.2](https://www.rfc-editor.org/rfc/rfc9110.html#section-13.2.2) 与 [§15.5.13](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.5.13)。重试上限由本项目决定。
- [CloudCycle](../../ios/AppShell/CloudCycle.swift) 仅在自动收发时额外读取一次，重查许可和本机绑定，放弃缓存，要求强 ETag 发生变化。重新验证密文和业务前驱，交给应用重新判断，只允许按新版本条件提交重新加密的结果。旧版本、再次竞争、409、断线和 503 不会在当前任务中连续重发。只取回密文的操作不上传。
- 自动首次创建遇到 412 时，先记录服务器已存在文件。随后即使 GET 返回 404，也不得重建或盲写。等待人工核对云端历史。手动同步仍保留单次尝试。不可将相同版本的失败响应视为成功回执。

### 后台许可与账号

- FilmLog 在读取与确认前核对 Simkl 远端账号。刚续期的授权已核对一次，可直接沿用该结果。401 只允许尝试一次续期。账号不符停读，撤权后迟到的响应无效。每次非续期检查多一次账号查询，仍需真实账号评估限流。
- [FilmLogBackgroundRefresh](../../ios/Modules/FilmLog/Sources/FilmLogUI/FilmBackground.swift) 仅传递可否调度和最早尝试时间。宿主不读取令牌、片库、游标或待核对的内容。钥匙串暂不可读时保留已有预约。待核对时撤下 Simkl 单项预约并保留成功回执。处理或清除后重新核对授权与间隔。影视云同步有自己的预约。
- Games 单账号撤权失败时保留本机待处理标识，其他已许可的账号可独立检查。接收前预写本机步骤，成功后更名。部分写入且结果不明时必须重新确认，旧预览不能复用。进度、撤权标记与账号授权均不随档案传输。

### 交换与恢复

- BookLog 沿用 v1 文件。作品先于版本、轮次和相关记录，收藏和笔记按剩余容量安排。手动核对最近一次文件只比较记录，不改变进度。筛选与分页不改变整轮决定。合并前校验接收回执和按最终决定估算的后续回执空间。单包、总行数及不可拆分历史的限制仍有效。
- FilmLog 仅在配对、档案和库状态满足条件时跳过空闲扫描。人工决定绑定预览时的修订、本机内容、待选版本及将被移出的历史，确认时重新计算。未满足条件时必须重新预览。现有配对侧库仍为 v2。
- [导出核对](../../ios/AppShell/BackupLock.swift) 只在内存中保留本次密文的长度与 SHA-256 摘要。用户重新选择文件后用 [StableBackupFile](../../ios/AppShell/StableBackupFile.swift) 每块最多 1 MiB 读取，核对文件描述符、目录入口及最终内容。不保存文件地址、密码或明文。核对成功仅表示所选文件与导出的密文一致。实际恢复仍需独立验密、解析与显式确认。

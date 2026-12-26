# 测试报告

## 2026-12-24 · F7/F8-36 空闲开销、恢复窗口与容量边界

在模块目录使用 Linux Swift 6.1.2、临时 SQLite 和合成记录。

- swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/*/*.swift Tests/FilmLogCoreTests/*.swift DevHost/App.swift DevHost/UITests/*.swift 通过。
- swift test --scratch-path /tmp/r11film -j 3 -Xswiftc -warnings-as-errors --filter 'FilmCloudTests|testRealNearLimitExport' 首阶段 30 项通过。总控 Simkl 同级严格回归 69 项通过，新增五项。
- 最终代码 6ef1b631d0cf11bb67d3ca87bb8f75af008781d8 运行 swift test --scratch-path /tmp/r11film -j 3 -Xswiftc -warnings-as-errors 通过 201 项，零失败。

testRealNearLimitExportRestoreAndOversizedMergeRollback 通过业务写入累计 1,896 条日记，每条 32,768 个 ASCII 字节。实际 SQLite 源库、备份、空库恢复、合并超过上限并回滚后的数据库均为 63,520,768 字节。超限合并没有添加作品或历史。在源库继续新增至 64,593,920 字节后，导出拒绝且目的文件不存在。未实际生成近上限加密备份。

testPacketByteLimitSplitsBeforeRowLimitAndLostReceiptResumesOnReopen 在本地双库写入一部作品和 255 条日记，首包 244 行共 7,995,419 字节。回执丢失后返回相同回执，重新打开 SQLite 并发送余下 12 行。逐一核对外部标识、已知时长、未知日期和原日记。另覆盖待发/空闲复核撤权、符号链接、冲突选择过期、保留十项后告知被移出版本，以及季名变更导致其他冲突已一致时保留原可恢复版本。

采用 testLargeArchiveIdleAndRetry，本机两个临时档案、2,048 条合成历史、每条 700 个 ASCII 字符。分别用上轮和本轮首阶段的调试测试程序交替运行五组，按旧新、新旧、旧新、新旧、旧新顺序。表内为中位毫秒数。

| 阶段 | f4f72f5 | 980f9a4 |
|---|---:|---:|
| 准备首包 | 26.97 | 25.59 |
| 两次等待 | 29.81 | 23.97 |
| 主体传输 | 805.12 | 757.09 |
| 三次空闲 | 19.93 | 3.03 |

新版本两次等待的五组样本分布在 19.40 至 58.98 毫秒，三次空闲在 2.76 至 4.37 毫秒。结果受虚拟化、文件系统及并行构建影响，仅用于本机对照。没有网络、WebDAV 或加密耗时。

FilmLogDevUITests 有 13 个方法，50 个标识均找到源码声明，14 处截图调用。Apple SDK、Xcode、原生编译和运行截图、真实账号和设备授权仍待验收。

## 2026-12-24 · F7/F8-35 分批续传与备份核对

影视模块目录下使用 Swift 6.1.2、Linux SQLite 和临时合成档案。

- swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/*/*.swift Tests/FilmLogCoreTests/*.swift DevHost/App.swift DevHost/UITests/*.swift 通过。
- swift test --scratch-path /tmp/r10film -j 3 -Xswiftc -warnings-as-errors --filter FilmCloudTests 通过 27 项。覆盖重启续读、授权更换、断网回执重放、五类顺序、双向 1,040 条记录、跨目标冲突、前页修改和共享季标题变化。
- 总控独立执行 swift test -j 3 -Xswiftc -warnings-as-errors --filter Simkl 通过 64 项，新增五项覆盖最短间隔、退避重置、时钟变化和断开连接等情况。
- 最终代码 27e06cccf5dd7262aeffd592a41e1e8adbc8120f 执行 swift test --scratch-path /tmp/r10film -j 3 -Xswiftc -warnings-as-errors 通过 189 项，零失败。覆盖限定所选重看与副本、预览过期、逻辑重复键拒收、只读清单及主库页增长超限。容量回滚测试降低内部限额并实际写入到越限，真实 64 MB 压测待做。

以 FilmLogCoreTests.FilmCloudTests/testLargeArchiveIdleAndRetry 比较 dc74d5c 和 cf78b0a 两份调试可执行文件。采用两份本地 SQLite、一部电影、2,048 条合成历史和每条 700 个 ASCII 字符的日记。按旧新、新旧、旧新交替运行，比较三次中位数。

| 阶段 | dc74d5c | cf78b0a |
|---|---:|---:|
| 首包 | 57.32 ms | 26.15 ms |
| 两次待发检查 | 26.62 ms | 30.52 ms |
| 主体传输 | 1.331 s | 0.754 s |
| 三次空闲检查 | 20.43 ms | 24.15 ms |

这组样本中首包和主体传输耗时下降。等待与空闲检查略慢，系统负载和文件系统缓存也会影响结果。数据仅反映本机调试构建，未测网络、加密、真实设备或发布构建。

静态核对 FilmLogDevUITests 共 13 个测试方法、47 个标识均有源码匹配、13 处截图调用。新增 testBackupInventoryShowsCapacityWithoutWritingAFile。缺少 Xcode、Apple SDK 与模拟器，尚无运行截图和原生类型检查结果。真实服务器、授权与系统后台行为待联调。

## 2026-12-24 · F7/F8-34 增量同步开销与影视备份保护

在影视模块目录使用临时 Linux Swift 6.1.2 和 SQLite。均为合成数据。

| 命令或检查 | 结果 |
|---|---|
| swift test --scratch-path /tmp/r9film -j 3 -Xswiftc -warnings-as-errors | 91a0845 共 172 项，0 失败。含 20 项 FilmCloudTests、6 项 Linux 备份保护用例和总控新增 5 项 Simkl 用例 |
| swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/*/*.swift Tests/FilmLogCoreTests/*.swift DevHost/App.swift DevHost/UITests/*.swift | 全部通过，仅语法检查 |
| swiftc -typecheck -warnings-as-errors -package-name filmlog | 从界面抽取冲突版本的中文格式化逻辑，以真实 FilmLogCore 模块进行类型检查，通过 |
| 临时副本的 Swift Crypto 适配检查 | 只将保护源码中的 CryptoKit 模块名替换为 Crypto，链接 Swift Crypto 与 FilmLogCore。对真实合成 SQLite 快照测试 SHA-256 封装及解封、损坏校验拒绝、仅显式允许旧裸库，均通过。该检查未调用 Apple 系统 CryptoKit |
| 静态 UI 标识核查 | FilmLogDevUITests 12 项用例、45 个辅助功能标识均有实现、12 个预期截图调用。原生测试未执行 |

云测试覆盖两库交换、撤权、升级中断回滚、重新打开配对状态、错误收件人、无效基线、257 行超限、相同包重复输入、缺失或变更的文件检查信息、早期冲突保留和最近 10 项切回。以禁止读取业务快照的测试闭包验证重复投递、等待回执和未变化空闲路径。超限导出在创建文件前拒绝，已有文件不被覆盖。模块的主机边界单测只校验用途、容量、口令、取消和拒绝回退。真实认证加密需以宿主联合测试为准。

**合成采样** 使用 testLargeArchiveIdleAndRetry，单部作品、2,048 条手动观影，每条日记 700 个 ASCII 字符，按原协议分批发送。基线为 7c50937 业务代码加同一测试方法。最终版本以 /tmp/r9film/debug/FilmLogPackageTests.xctest FilmLogCoreTests.FilmCloudTests/testLargeArchiveIdleAndRetry 单独执行三次。

| 指标 | 基线单次 | 最终三次中位数 |
|---|---|---|
| 两次等待合计 | 90 ms | 34 ms |
| 三次空闲合计 | 264 ms | 24 ms |
| 主体传输 | 1.66 s | 1.58 s |

仅供本地调试参考，无绝对性能承诺。共享环境负载显著影响耗时，最后全套回归中的三次空闲合计曾达到 590 ms。正确性以无读取断言和数据一致性为准。仍需双真机、接近容量上限的大档案、低存储空间、锁屏和真实文件提供方验收。

## 2026-12-24 · F7/F8-33 双设备增量同步与授权保护

在模块目录用临时 Linux Swift 6.1.2 和 SQLite 执行。仅使用合成数据和临时目录。

| 命令或检查 | 结果 |
|---|---|
| swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/*/*.swift Tests/FilmLogCoreTests/*.swift DevHost/App.swift DevHost/UITests/*.swift | 通过，仅语法检查 |
| swift test --scratch-path /tmp/r8film -j 3 -Xswiftc -warnings-as-errors | 005a998 含 OAuth 的 153 项通过，0 失败。含 12 项 FilmCloudTests 和 5 项 SimklPollingTests |
| swiftc -typecheck -warnings-as-errors -package-name filmlog | 单独抽取冲突明细格式化与中文名称扩展，链接 Linux FilmLogCore 模块后通过。未覆盖 SwiftUI |
| 静态扫描 FilmLogDevUITests | 11 项用例、45 个辅助功能引用均有源代码标识、11 个预期截图调用 |
| git diff --check 2d982f9..005a998 | 通过 |

双 SQLite 测试覆盖双向差量、剧集和观影 ID 重映射、账号及多档案过滤、回执丢失、空闲停写、重复和旧包、改目录与改变授权、提交前撤权两库一起回滚、ETag 同时更改、256 行切分、超限和畸形包、空侧库中断重试、解除配对通知与过期确认、备份不含配对信息、恢复需先解除、Simkl 旧预览失效、逐项选版和切回另一版本。

模块测试使用宿主接口模拟传递明文包，未连接真实 WebDAV、Keychain、后台系统任务或私人账号。SwiftUI、iOS 26 原生导航、两台设备、锁定时保护、磁盘耗尽、强制终止与真实服务撤销仍待 Xcode 和授权环境验收。

## 2026-12-24 · F3/F8-32 后台增量检查和冲突恢复

工作目录 ios/Modules/FilmLog。代码 f8b81058cee968fe00ccdac82a1e561e293fa566。临时 Linux Swift 6.1.2 和 SQLite 环境执行如下。

~~~sh
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/*/*.swift Tests/FilmLogCoreTests/*.swift DevHost/App.swift DevHost/UITests/*.swift
swift test --scratch-path /tmp/r7film -j 3 -Xswiftc -warnings-as-errors
~~~

iOS 语法解析通过。Linux XCTest 136 项通过，0 失败，较上轮新增 11 项。使用合成服务、内存钥匙串替身和真实临时 SQLite，核对未授权、锁定、跨窗口停用、任务取消、暂存写失败、二次档案核对、文件复制、重启恢复、大批次重新读取和前台冲突重建。后台读取前后原库字节相同。一次回归发现测试替身把存储写失败与重复新增都报告为冲突，已按真实钥匙串适配层分开错误类型，再次全量通过。

FilmLogDevUITests 新增暂停时离线帮助与返回测试。共 10 个用例、39 个标识静态匹配，预期 10 张截图。未执行 Xcode 编译、原生 UI 截图、实际钥匙串、BGAppRefreshTask、设备环境或真实服务联调。未访问私人账号。

## 2026-12-24 · F3/F8-31 Simkl 系统登录与 PKCE

验证 89822609d2404cabc34c6a1a7872496a43b9a800。沿用下节 iOS 17 解析命令与 swift test --scratch-path /tmp/film6 -j 3 -Xswiftc -warnings-as-errors，解析通过，Linux XCTest 125 项通过，0 失败。新增 4 项授权协议和 1 项连接回滚测试，覆盖回调绑定、拒绝、过期、取消、权限扩大、暂停和钥匙串失败。Linux 使用合成固定摘要核对请求构造，未执行 CryptoKit 与 AuthenticationServices。开发宿主共 9 项，36 个标识静态对应，预计 9 张截图，原生均未执行。未发起真实授权。

## 2026-12-24 · F3/F8-30 Simkl 分段增量与 Jellyfin 临时配对

验证版本 ad8fb64ef6a53982bc6adfcd39b9f1c3f4ca2da7，工作目录 ios/Modules/FilmLog。临时 WSL Swift 6.1.2 和 SQLite 开发库。最终执行以下命令。

~~~sh
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/*/*.swift Tests/FilmLogCoreTests/*.swift DevHost/App.swift DevHost/UITests/*.swift
swift test --scratch-path /tmp/film6 -j 3 -Xswiftc -warnings-as-errors
~~~

iOS 语法解析通过，Linux XCTest 120 项通过，0 失败。新增 24 项，含传输 3 项、Simkl 分段和容量 10 项、授权和连接控制器 4 项、Jellyfin 临时配对 7 项。真实 URLSession 委托使用拦截测试协议验证响应声明、未知长度、分块超限及取消，独立测试包的这 3 项连续运行 20 轮无失败。未发送真实账号、服务器或授权请求。

大库合成测试使用 10,001 部电影、10,000 部剧集和空动漫段，经过分段、活动复核、片库预览、确认事务、SQLite 备份与检查。备份内有 20,001 部作品、0 条观影事件。还覆盖全部 13 个状态分段、错误类别、合法空结果、超限后整类空缺、重复身份、限流、撤销失败后重新打开、403 不刷新、错误设备、过期授权与清理失败。旧档迁移、备份、冲突处理等原有用例均保留。

开发宿主 FilmLogDevUITests 现有 9 项、35 个标识引用静态匹配，预计保留 9 张合成截图。未执行 Xcode 构建、XCUITest、真机、截图、钥匙串与真实服务联调。传输上限针对 FilmHTTP 接收缓冲，未度量系统网络栈与 JSON 解码峰值。Simkl 每段限 8,000,000 字节和 20,000 项，成功分段合计限 32,000,000 字节与 80,000 项。其他资料与海报使用各自既有传输逻辑。

## 2026-12-24 · F3/F8-29 Simkl OAuth 和片库增量

工作目录为 ios/Modules/FilmLog，验证代码 b37c5665771032447d4dbf113a9885455bbd671f。临时 Linux 环境使用 Swift 6.1.2 与 SQLite 开发库。

~~~sh
swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/*/*.swift Tests/FilmLogCoreTests/*.swift DevHost/App.swift DevHost/UITests/*.swift
swift test --scratch-path /tmp/film5 -j 3 -Xcc -I/usr/local/include -Xlinker -L/usr/local/lib
~~~

语法解析通过。Linux XCTest 96 条通过，0 失败。新增 6 条授权、7 条同步与 4 条连接控制器测试。覆盖表单和权限、暂停与退避、迟到令牌、首次确认、增量、去重、跳过、文件隔离、恢复、事务回滚、另一窗口操作、刷新后身份变化、撤销失败和位置写入失败。控制器通过 FilmLogUI 正常依赖 FilmLogCore 编译。测试以内存保险库和合成服务替代设备钥匙串与真实网络，写入临时 SQLite。

FilmLogDevUITests 现在有 8 条，包含授权入口和宿主暂停。33 个界面标识引用均找到定义，预计保留 8 张合成截图。没有 Xcode，未构建 iOS 目标、未运行原生界面测试、未生成截图。SwiftUI、Security 和 Apple URLSession.AsyncBytes 分支只做语法解析。Apple 授权响应流上限 64 KiB。Linux 授权响应与通用 GET 数据仍在接收后限长，极端响应峰值内存未验收。未接入真实账号，超 20,000 条或 8 MB 的片库暂时拒绝处理，尚未按类别拆分。

## 2026-12-24 · F3/F8-28 跨会话续读和授权用户核对

代码 520b46985abb4f8979a1b6f2b6be02656eed69c8。Windows 主机临时 WSL、Swift 6.1.2。在 ios/Modules/FilmLog 运行。

    swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/*/*.swift Tests/FilmLogCoreTests/*.swift DevHost/App.swift DevHost/UITests/*.swift
    swift test --scratch-path /tmp/film4 -j 3
    git diff --cached --check

首次运行时系统尚缺 sqlite3.h。SQLite 开发包就绪后复跑，最终 79 项 Linux XCTest 全部通过。iOS 源码和测试语法解析通过。

新增 TraktResumeTests 八项，覆盖活动字段、令牌请求构造、关闭重开、完成后活动未变、重复导入、账号和档案隔离、位置文件复制、翻页前后及边界漂移、另一连接清除位置、跳过确认、错误位置元数据，以及空结果和跳过后在原 SQLite 文件恢复时的失效及失败回滚。JellyfinAccountTests 三项覆盖授权用户、旧键歧义、请求头、反向代理前缀和用户范围。

原生 DevHost 沿用 F8-26 的 XcodeGen 命令。新增 testDiscoveryPausedOffersExplicitWeeklyRequest。扩展授权页面用例，检查续读开关、清空输入及 Jellyfin 空凭据时无法读取。现有 6 条用例、7 个预期附件，30 个 film.* 标识在源码中找到。未运行 Xcode、原生类型检查、XCUITest、模拟器、真实账号或网络请求。

## 2026-12-24 · F3/F5/F7-27 历史续读、播出日期和可逆冲突选择

代码 dd64984a117fa767fd9f4df77077adae01cd53a8。临时 WSL、Swift 6.1.2、系统 SQLite，在 ios/Modules/FilmLog 执行。

    swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/*/*.swift DevHost/App.swift DevHost/UITests/*.swift Tests/FilmLogCoreTests/*.swift
    swift test --scratch-path /tmp/film3 -j 3
    TZ=America/Los_Angeles swift test --scratch-path /tmp/film3 -j 3 --skip-build
    TZ=Asia/Shanghai swift test --scratch-path /tmp/film3 -j 3 --skip-build
    git diff --cached --check

iOS 语法通过。Linux 核心 68 项通过，0 失败。两次时区复跑各 68 项通过，覆盖相同用例。新增 TraktPagingTests 五项、BroadcastDayTests 三项、ConflictChoiceTests 三项。合成测试覆盖实际页长、越界、缺少分页头、总数变化、重复、边界漂移、取消限流、账号及过期确认保护，跨日与夏令时、非法日期、备份后保留历史，以及冲突切换、反向选择和第二次更新失败时事务回滚。

沿用 F8-26 的 XcodeGen 和 xcodebuild 命令。FilmLogDevUITests 现共五条。原有备份返回用例增加历史冲突空状态，新增 testClearTraktSessionWithoutReading 和 testEmptyBroadcastCalendarAndNativeBack。后一用例将附加 FilmLog-synthetic-broadcast-empty，合计七个预期截图。25 个 film.* 控件标识均在源码匹配。未在本环境运行 Xcode、XCUITest、模拟器、真实服务或真实档案。

## 2026-12-24 · F8-26 开发宿主界面回归

在 b4de17e4a3137b206266821a5808d0ccdfc0d495 对应代码上，Windows 主机临时 WSL、Swift 6.1.2、系统 SQLite。以下命令从 ios/Modules/FilmLog 执行。

    swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/FilmLogUI/*.swift DevHost/App.swift DevHost/UITests/*.swift
    swift test --scratch-path /tmp/film2 -j 3
    git diff --cached --check

语法解析通过，Linux 核心测试 57 项通过、0 失败。新增统计测试覆盖 UTC+9 跨年和跨月、多档案、未知日期与作品去重。开发宿主 YAML 可解析，测试引用的 14 个 film.* 标识均在源码找到。静态检查无法证明运行时可访问性或布局正确。

本机缺少 Xcode，下面的三项原生测试待执行。macOS 下先设置已安装模拟器的 SIMULATOR_UDID 和尚不存在的 RESULT_BUNDLE 输出路径，再从 ios/Modules/FilmLog/DevHost 运行。

    xcodegen generate
    xcodebuild test -project FilmLogDev.xcodeproj -scheme FilmLogDev -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" -only-testing:FilmLogDevUITests/FilmLogDevUITests -resultBundlePath "$RESULT_BUNDLE"

| XCTest 用例 | 验证内容 | 预期截图名，统一加 FilmLog-synthetic- 前缀 |
|---|---|---|
| testEmptyLibrarySettingsBackupAndNativeBack | 空片库、档案、设置、备份操作状态、逐层原生返回 | library-empty、settings、backup-before-selection |
| testManualFilmViewingAndReport | 离线录入 Synthetic Movie、保存一条观影记录、月报显示 1 | library-with-film、report-after-one-viewing |
| testAccessibleDarkEmptyLibrary | 深色与辅助字号的空片库 | accessible-dark-empty |

以上截图只在实际执行时生成。未操作系统文件选择器、执行真实用户数据导入或联网。仍需检查 iOS 17/26、iPhone 和 iPad、VoiceOver、大字号及实际导航层级。

## 2026-12-24 · F7-25 非空档案合并

代码 07af16a369d1665407b84c97ed80d4c995359a84，Windows 主机临时 WSL、Swift 6.1.2、系统 SQLite。在 ios/Modules/FilmLog 中执行。

    swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/FilmLogUI/*.swift DevHost/App.swift
    swift test --scratch-path /tmp/film2 -j 3
    git diff --cached --check

iOS 语法通过，56 个 Linux 核心 XCTest 全部通过。与 617d1a3 相比新增 7 项 MergeTests，覆盖来源身份和同名作品、作品与集 ID 重映射、冲突保存及备份重开、去重、个人档案不覆盖、旧快照保护、手动剧集隔离、同连接及其他连接修改、错误档案、模拟插入失败时整批回滚、时间窗边界。全部为合成数据。尚无 SwiftUI 类型检查或模拟器/真机运行证据，未测试真实服务和私有档案。

### 先前阶段

## 2026-12-24 · F3-24 多页读取

源码 5829d2858d555147fb2f68b4e02e1005ba1048a5。在 ios/Modules/FilmLog 使用临时 WSL Swift 6.1.2 执行 swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/FilmLogUI/*.swift DevHost/App.swift 和 swift test --scratch-path /tmp/filmagent -j 4，语法解析成功，49 个 XCTest 全部通过。git diff --cached --check 通过。新增 PagingTests 四项，覆盖短页、未知总数、未匹配偏移、错误分页、限流后重试、确认不一致、跨页冲突回滚、双来源互不覆盖、重复保存、取消及缺失播放状态。未做原生类型检查或真实网络测试。

## 2026-12-24 · 9a10f3f67dc22a9f37574ac739d8940c475914aa

Windows 主机，临时 WSL Linux x86_64，Swift 6.1.2、系统 SQLite。以下命令在 ios/Modules/FilmLog 下运行。

    swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/FilmLogUI/*.swift DevHost/App.swift
    swift test --scratch-path /tmp/filmagent-final -j 4
    git diff --check

原生分支语法解析成功，核心 XCTest 共 45 项、0 失败，差异检查通过。首轮编译暴露 ServerSnapshotReader 的 Type 保留字冲突，已修正。新覆盖包括异库拒绝及字节不变、所有历史版本重开、损坏备份、模拟写入失败回滚、空库恢复与拒绝覆盖、来源身份、快照确认后映射变化、疑似重复、离线剧集与外部 ID 隔离、日记收藏备份、未知时长及溢出、播出日期、榜单身份及搜索。全部使用合成数据。

待验收项目包括 SwiftUI 类型检查、CryptoKit 包装与文件选择器、真机授权、通知、Keychain、搜索网络、后台、四布局十配色、深浅色与动态字体、iOS 26 原生导航、跨模块切换和正式分发。Linux XCTest 未执行 SwiftUI 分支。没有发起远端 CI。

## 历史记录（以下为各阶段当时状态）

环境：Linux x86_64、Swift 6.2.1、系统 SQLite；没有 Xcode。
命令：cd ios/Modules/FilmLog && swift test --jobs 2
结果：2026-12-24 07:43 UTC，7 项 XCTest，0 失败。CoreTests 5 项：字段验证、Jellyfin 快照缺失值、Trakt 64 位历史与未知时长、跨来源人工确认、SQLite 去重/冲突/档案隔离/一致性备份及拒绝覆盖。CatalogTests 2 项：特别篇/重复/跨季不计入当前季，下一集、非法编号和空季。
本地原型测试通过；未做远端 CI、完整旧项目回归、原生构建、模拟器、真机、UI、真实账户、云同步、恢复替换、性能或跨模块集成。远端存档后应重新读取文件核对，再在适用环境重跑。不得称原型为正式应用。

F0-08：swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/FilmLogUI/PreviewRoot.swift（退出 0；仅语法解析，非原生类型检查或构建）；swift test --jobs 2（2026-12-24 07:46 UTC，7 XCTest，0 失败；Linux 下 iOS SwiftUI 实现不参与类型检查或运行）。

## F0-09 测试
Linux x86_64 Swift 6.2.1 SQLite。2026-12-24 08:02 UTC，swift test --jobs 2：13 XCTest，0失败（旧7+新增6）。覆盖片库重开/身份隔离、动漫分类/重看、v1迁移/备份、海报地址、TMDB请求/错误、结果解析。swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/FilmLogUI/LibraryRoot.swift DevHost/App.swift：退出0，仅语法。8个变更源码/配置的本地与GitHub blob SHA一致。未执行 XcodeGen、原生构建、模拟器、真机、真实TMDB请求或全仓回归；无远端CI授权。

## F0-10
Linux Swift 6.2.1，2026-12-24 08:10 UTC，swift test --jobs 2：17 XCTest，0失败；新增4项覆盖季集请求/解析、刷新及重开保留重看、冲突/特别篇、当地日历半开区间。swiftc -frontend -parse -target arm64-apple-ios17.0 Sources/FilmLogUI/*.swift DevHost/App.swift 退出0，仅语法。9个源码及测试blob与本地git hash-object一致。未做Xcode类型检查、原生运行、真实网络、全仓回归或远端CI。

## F0-11a
新增 PersonalArchiveTests 两项，覆盖字段及归属验证、持久化、档案隔离和旧版本冲突。本轮未运行测试，上一轮17项通过不代表本轮通过。原生验收仍待办。

F0-11b：私人评分、影评、标签、片单创建与成员编辑已连接 SwiftUI 与 v4 存储；独立详情及编辑页，保留主题和导航。尚未运行新增测试或原生编译；片单删除、智能规则、统计图及同步仍待办。

F0-12：新增组合智能筛选、标签统计条形图及标签下钻页面；新增1项测试覆盖组合条件、未知评分和档案隔离。仅源码，尚未运行测试或原生编译；筛选规则暂未持久化。自动同步与最终合同仍待办。

F0-13：新增显式本地作品/剧集映射的 JSON 历史解析及 Trakt 只读历史请求构造，凭据不进入 URL，未知日期/时长保留。新增2项测试未运行；尚无文件选择UI、实际网络执行、OAuth、游标或自动同步。正式合同仍缺失。

F0-14：JSON历史导入连接数据库与独立设置页面，文件大小限制、明确确认、档案内身份校验、重复/冲突计数；固定本机文件来源标识，仅适用同一事件ID命名空间。新增1项测试未运行；CSV、跨档案映射、导出模板、真实平台同步、原生验收仍待办。

F0-15：恢复上轮中断的 CSV 开发，新增固定五列解析、数据库及文件选择器接入，支持引号、CRLF、未知字段与本地身份校验。新增1项测试未运行；完整回归、原生验收、跨档案映射及恢复仍待办。

F0-16：将现有 SQLite 一致性备份连接独立设置页面和原生文件导出器；临时快照清理、64 MB 内存导出上限、私人数据提示，不替换原数据库。仅源码，未运行原生编译或回归测试；恢复、校验清单、大文件流式导出仍待办。

F0-17：新增只读备份预检、SQLite完整性检查、V4表存在性及记录数量预览，接入原生文件选择器；新增1项测试未运行。仅结构预检，不是完整业务校验或恢复，不替换原库；原生验收仍待办。

F0-18：新增 TMDB 演职员请求与人物角色详情、基于高评分标签的本地想看片库推荐、手动单次观看通知及取消入口。仅源码，未运行测试、原生编译或真实网络。人物完整档案/声优、自动播出日历、六平台同步、云同步、恢复及总控合同仍待完成，不具备最终合并条件。

F0-19：Trakt HTTPS只读网络、拒绝重定向、分页手动读取、TMDB身份匹配预览及确认入库；未匹配不猜测、不导入。令牌仅会话，用户需保持账号来源UUID一致。新增1项测试未运行；OAuth、自动游标、账号身份核验、跨来源去重确认及其他五平台仍待办。未进行真实网络或原生验收。

F0-20：Jellyfin/Emby HTTPS只读分页请求及用户状态快照解析，按TMDB身份匹配，保留播放位置/累计次数/未知值，不生成虚假观看事件。新增2项测试未运行；状态落盘、账号绑定、UI、真实服务器及增量同步待验/实现。

F0-21：Jellyfin/Emby 状态落盘 SQLite v5、旧状态防覆盖及身份冲突事务保护，独立手动读取/确认保存页面，备份预检支持v4/v5。新增1项测试未运行；状态尚未投影到片库进度，账号绑定/自动分页/增量/真实服务器待验，Plex/Simkl/Bangumi/iCloud仍待开发。

F0-22：Bangumi 收藏只读分页、状态解析及独立预览页面；新增1项测试未运行。未实现身份映射、落盘、逐集同步或自动授权；真实网络与原生验收待办。

F0-23：Plex历史及Simkl收藏HTTPS只读请求、合成解析与独立数量预览页面；新增2项测试未运行。Plex尚未验证账号过滤及影视映射，Simkl尚未建立稳定身份映射；均不导入。六平台均有请求源码但自动授权/增量/完整同步未完成，真实网络与原生验收待办。

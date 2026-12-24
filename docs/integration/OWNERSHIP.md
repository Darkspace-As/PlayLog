# 文件归属

| 分支 | 负责人 | 独占目录 |
|---|---|---|
| Games | A | 既有游戏 iOS 业务、对应测试、游戏开发文档 |
| feat/book-prototype | B | ios/Modules/BookLog、docs/book |
| feat/film-prototype | C | ios/Modules/FilmLog、docs/film |
| integration/multi-app | 总控 | ios/AppShell、ios/project.yml、唯一入口与切换适配、公共测试、README、docs/integration |

总控拥有宿主 Info.plist、App Intent、组合备份、ShellBackupTests、StableBackupFile、game_backup_source、check_portable、双会话 Web 回归、verify_source.py 的静态测试服务器与跨应用原生证据检查。Games 拥有游戏互传验证规则、game_journal、game_recovery、game_accounts、game_pc_receipts 与游戏 Python 临时数据库测试夹具。BookLog 拥有摘要授权状态、日历、档案切换互斥和分享副本清理、只读快照验证与 WebDAV 取消。FilmLog 拥有播出日期、Trakt 分页、合并预览、冲突版本选择事务与开发宿主测试。模块分支不改宿主清单，宿主只通过公开接口校验模块快照。

第十轮 Games 负责游戏档案预编码、交换恢复与 GOG 等待规则。BookLog 负责自建笔记分轮、保存核对与 Reeden 暂停。FilmLog 负责侧库分页、备份和冲突界面。总控在 feat/shell-oauth-r10 工作树独占 SimklConnection.swift、SimklAccountPage.swift 与 SimklConnectionTests.swift，8b535c28ebf9c45d25c819054589fe886c44f83e 通过影视分支接入。总控在 integration/multi-app 负责共享调度、WebDAV、分项加密导出、合成联合回归、README 和总控文档。开发工作树与缓存互相隔离。独立 OAuth 工作分支仅在本地保留。

第九轮 Games 负责本机交换、公开账号与相关回归。BookLog 负责 Reeden 连接、配对和档案空间。FilmLog 负责云配对库、恢复与备份入口。总控在独立工作树 feat/shell-oauth-r9 修改 SimklOAuth.swift、SimklAccountPage.swift、SimklConnection.swift 与 SimklConnectionTests.swift。提交 a430e028a8dd38e3cfdb2a1763a07e715859049c 经影视分支整合，不单独推送工作分支。宿主独占 AppShell、宿主测试、共用加密和网络适配器、总控文档。测试使用各自的临时档案和临时偏好域。未修改 Agent、发布工作流和主线。

第八轮 FilmLog 维护配对库、冲突恢复、配对页面及公开 FilmLogCloud 接口。总控在隔离的 feat/shell-oauth-r8 工作树独占 SimklOAuth.swift、SimklWeb.swift 和 SimklPollingTests.swift，经影视端复核后合入 feat/film-prototype。宿主只负责按应用路由、五项任务调度、加密、备份预检与联合回归。Games 维护 GOG 身份、批量撤权及回执收尾。BookLog 维护备份信封、Reeden 授权检查和重读对齐。公共工程、工作流与独立 Agent 没有交由模块修改。

第七轮总控维护 CloudMailbox、CloudCycle、CloudConsent、CloudManager、CloudSettings、WakePool、宿主隐私资源、控制器替身与 HTTPS 联测。仅云端专用目录的凭据由相应应用的传输适配器保存。Games 独占 GameRelayCloud、嵌套删除保护与 game_cloud。BookLog 独占 BookLogCloud、档案绑定、恢复空间预检、模块隐私资源与回执。FilmLog 独占 FilmLogBackgroundRefresh、Simkl 暂存、档案复查和前台冲突解决。独立 feat/agent-windows-ready 未参与整合。

第六轮总控独占 [BackupLock](../../ios/AppShell/BackupLock.swift)、备份中心、HostFileProtection、浏览器场景许可、调度间隔、组合及交换联测、Simkl 发现文档与 Jellyfin 回环。游戏维护 GameRelay、接收与恢复副本、gameRelayProtection 及 game_relay。书籍维护 BookExchange、BookLogExchangeProtection、恢复副本及文件选择器。影视维护 SimklWeb、SimklBrowser、交互授权许可键、FilmHTTP、分段、临时配对和撤销。只有总控修改切换器、唯一宿主和 iOS 工程文件。各应用只持有本次操作需要的密码。

第五轮总控维护 App 入口的 UIApplicationDelegateAdaptor、Info.plist 和唯一 BGAppRefreshTask 注册、BookWake、BookWakeBridge、系统交互与 HTTPS 联合测试、Simkl 公开配置验证。Games 独占配对、目录接收、进度回执、game_peer_sync 和 game_folder_runner。BookLog 拥有后台授权、密钥读取、活动档案校验、Reeden 事务与摘要保护。FilmLog 拥有 Simkl 授权流、Keychain、账号及增量位置和入库预览。根入口接线与游戏业务分别提交。

第四轮由总控维护 AutomaticChecks、AutomaticCheckControls、ScenePrivacy、HostLifecycleTests、跨模块 Incremental 联测与应用根的环境注入。各模块独占环境键定义、自动任务与本地数据。Games 维护 game_public_updates、PC 游标验证和多窗口游戏库通知。BookLog 维护前台授权、进度和导入校验。FilmLog 维护 Trakt 位置文件及 Jellyfin 身份核对。总控不读写三者的账号凭据、远端标记或任务队列。

总控在游戏提交后协调 Home 接线。agent、CI、历史版本不随本次变更。只从复核的 SHA 增量合并。书籍实际从 d2a036c 的 V11 上传接续，未使用早期拟定的 feat/book 分支。后续接收其他历史输入时，先比较归属与祖先，不替换目录。

## 第十一轮 · 2026-12-24

- Games 独占游戏账号、接收步骤、测试与开发文档。BookLog 独占作品依赖、预算、回执核对、预览和 DevHost。FilmLog 独占影视库、配对与选版、规模测试和 DevHost。
- 总控独立工作树 feat/shell-oauth-r11 只维护 FilmLogUI 中的 SimklConnection、SimklAccountPage、FilmBackground 和对应测试。提交 0faca38c23c4282669edc10db9538b832be9a2df 在影视分支完成核查合并，随后进入整合分支。
- 总控在 integration/multi-app 维护后台调度、条件写入、加密导出与稳定读取、宿主测试、隔离 HTTPS 和跨版本联测，负责总文档、复审及四分支原子推送。未修改独立 Agent 或工作流。

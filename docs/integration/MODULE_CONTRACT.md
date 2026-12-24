# Multi-App Shell 接入合同 v1

合同基线 `663a19e09f001c22f4b0e5a4c9026f57d798c628`。接入工作以本文件和实际签名为准。iOS 17+，Swift 5 语言模式，保留 Bundle ID `app.darkspace.playlog`。新系统使用原生导航和工具栏。未把原型入口、合成内容、开发工具或 Widget 放进应用 target。

## 编译和注册

唯一应用入口 [PlayLog](../../ios/App/PlayLog.swift) 加载 [PlayLogHost](../../ios/AppShell/PlayLogHost.swift)。XcodeGen 只链接本地包的 UI 产品及其传递依赖。开发宿主各自保留，使用独立 Bundle ID。两包均用系统 SQLite，Clang 模块分别叫 BookLogSQLite、CSQLite。书籍还使用系统 zlib。包名、目标名、偏好键、资源名不得与其他模块冲突。

| ID | 工厂与切换入口 | 存储与账号 |
|---|---|---|
| games | Home() 通过 gameSwitcher 取得动作。今天、我的 → 设置 | 原 playlog-local.json、playlog-outbox.json、账号账本、PC vault 和缓存位置。Keychain 服务 app.darkspace.playlog.sync |
| books | BookLogRoot(databaseURL:presentSwitcher:)。阅读、我的、读取失败与隐私暂停页 | Application Support/BookLog/Database/reeden-staging.sqlite。恢复档案指针由模块所有。偏好 booklog.*，Keychain 服务 app.darkspace.booklog.webdav.v1，按档案隔离 |
| film | FilmLogRoot(presentSwitcher:)。片库、档案 → 设置 | Application Support/FilmLog/film.sqlite。偏好 FilmLog.*，独立海报内存缓存。TMDB 服务 app.darkspace.filmlog.tmdb，其他令牌限当前连接页面 |
| music | 仅预留枚举，不注册 | 无目录、凭据或任务 |

所有应用共享一个系统沙盒。隔离依赖显式路径、连接身份、数据库归属检查与模块权限约定。同步只使用发起模块的数据库、账号与来源，后台任务不可根据当前显示 ID 选择写入位置。宿主既不接收访问令牌，也不创建同步器。未注册外部链接或后台权限。小组件和 App Intents 仍限开发原型。

## 切换和恢复

[注册中心](../../ios/AppShell/ModuleRegistry.swift) 决定可用集合，未知 ID 及重复项在加载时移除，缺项按注册顺序补全。至少启用一个应用。偏好损坏回到游戏。禁用当前应用时按排序选择下一个可用入口。停用只隐藏入口，数据库、授权与历史均保留。

[宿主](../../ios/AppShell/MultiAppShell.swift) 以 SwiftUI 原生 sheet 显示切换器。取消或下滑关闭会放弃设置草稿。完成后存放统一的版本化偏好，窗口单独记忆选择。若已有另一窗口先提交，旧编辑不覆盖新值。应用根按首次使用延迟挂载，排序与切换不会更换根身份。隐藏根不参与触控或辅助功能，收到 inactive，游戏暂停轮询，书籍按授权及时间限制刷新。各应用单独控制色彩与导航。运行中保留的导航栈或草稿不保证在系统终止后恢复。

添加新模块须同时补描述符、工厂、包依赖、命名空间审查与切换测试。工厂不读取业务文件。打开数据库失败的状态在模块内提供重试或切换，不静默重建。没有动态下载代码或全局业务底栏。

## 备份边界

[备份中心](../../ios/AppShell/BackupCenter.swift) 接收用户主动选择的已导出文件。PlayLog 互传 JSON、BOOKLOG1 便携备份和带校验的 FilmLog/1 各最多一份。组合上限为 64,000,000 字节，更大的文件继续用模块入口。PlayLogSet/1 带长度受限的 JSON 清单和每份文件的 SHA-256，拒绝错标、重复、截断、损坏和尾随数据。文件未加密，校验和不能认证来源。不得加入密钥、原始账号导出、实时数据库或 Cookie。

拆包只提取文件。游戏自行核对冲突及设备回执。PC 档案、周目与其他单独备份仍需原入口。书籍在隔离目录验证并切换档案，影视只允许确认后事务恢复到空库。宿主不安装 SQLite 文件，不提供跨库一键覆盖或分布式回滚。旧版客户端不支持 BookLog v9，升级前须另存原版快照。

## 原生行为参考

[环境生命周期](https://developer.apple.com/documentation/swiftui/environmentvalues/scenephase) · [外观偏好传播](https://developer.apple.com/documentation/swiftui/view/preferredcolorscheme(_:)) · [测试矩阵](TEST_MATRIX.md)

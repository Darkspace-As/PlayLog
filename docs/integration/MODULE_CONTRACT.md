# 宿主合同 v1

iOS 17+，Swift 5 语言模式。宿主唯一入口 PlayLog，Bundle ID 保留 app.darkspace.playlog。模块注册及排序由 AppShell/ModuleRegistry.swift 管理。music 预留且不可选。宿主仅记录顺序、禁用集合、最后打开的 ID，忽略未知项，保留至少一个应用。禁用不删除文件。

- 游戏保留 Home()、原有目录、备份与 Agent 交换。由总控在集成后注入切换请求。
- BookLog 和 FilmLog 分别在 ios/Modules 下提供同名本地 Swift 包，产品 BookLogUI、FilmLogUI，公开 BookLogRoot(presentSwitcher:) 和 FilmLogRoot(presentSwitcher:)，参数为可选的 () -> Void。开发宿主不传回调。根页和设置提供入口，模态设置须先关闭再请求。业务模块不导入宿主。
- 根工厂在主线程构造。首次使用时挂载，切换保留视图身份与导航，非活动根禁止交互、辅助访问，接收非活动 scenePhase。主题不得越过模块边界。任务绑定发起模块、档案和账号，切换不触发跨库同步。禁止从当前显示 ID 推断写入位置。
- 新模块各自使用 Application Support/BookLog、FilmLog 与同名缓存子目录，偏好使用模块名前缀，Keychain 服务用 app.darkspace.booklog.*、app.darkspace.filmlog.*，账号隔离。不得复用游戏数据或密钥。无凭据时保持离线。
- 备份在各应用内导出、检查、确认与恢复。描述符只提供入口信息，不读取业务表。禁止把密钥放入备份。整包恢复须另验事务回退机制。未注册链接不分发。

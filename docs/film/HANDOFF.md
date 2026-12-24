# FilmLog 交接
本分支是用户授权的 F0 原型存档，不是总控合同或可发布应用。基线 3529fbe899ba8052b5ba6f64b752bb1b5ea92e94；正式合同尚未获取。正式 feat/film 应由已公布合同 SHA 创建，审核原型的模块文件后选择性移植，不重置其他分支。独立工作目录；本轮 Linux 网络无法直接 clone GitHub，GitHub API 用于远端存档，本地原型目录独立。正式开发前重新核对远端分支、PR、标签、Release、Actions、工作树和合同。

仅拥有 ios/Modules/FilmLog 与 docs/film；目录为总规划中的目标位置，不代表已完成公共工程注册。旧全局源码布局测试可能因递归扫描 ios/ 下新 Swift 文件而失败，需由总控协调调整范围，禁止本分支改公共测试/工程。

原型限制：事件以序列化 payload 保存；作品/季集模型与进度暂未持久化；没有完整规范化数据库、状态快照落盘、原始事件保存、游标、冲突 UI、安全恢复替换、加密、网络、原生 SwiftUI 宿主。FilmLogUI 目前包含独立 SwiftUI 交互原型 FilmLogPreviewRoot（仅 iOS），合成数据与会话内状态；没有接数据库、正式宿主或总控协议。备份仅一致性快照与重新打开测试。跨来源仅提示可能重复。无真实账号或凭据。后续先完成合同与持久化纵向切片，再接 API 与原生 UI。PR 目标 integration/multi-app，CI/签名/发行另授权。

## F0-09 最新状态（覆盖上文片库、网络及宿主的旧限制）
FilmLogRoot(directory:requestSwitch:) 是独立入口，switch回调仅为预留接口。DevHost 的 @main 只用于独立调试；Mac可在 DevHost 运行 xcodegen generate，打开 FilmLogDev.xcodeproj；未实际执行。正式宿主不得链接该 @main。SQLite v2 保留原事件，增加片库唯一键；当前固定本地档案UUID，云同步前须迁移独立身份。逐集记录未实现，手工动漫尚未分电影/剧集子型。TMDB 需用户令牌，真实网络未验，海报长期缓存及正式署名待办。日志仅本次运行最多100条固定事件结果，无搜索词/作品/账号/密钥。备份核心已测，导出/恢复UI未实现。原生类型检查、模拟器、真机、总控合同均未完成；不得称为发行版。

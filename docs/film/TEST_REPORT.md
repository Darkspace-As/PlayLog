# 测试报告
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

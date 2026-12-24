# FilmLog 开发日志
- 2026-12-24 F0：用户批准 23 项功能；核查总控与协作规范，原型在隔离目录实现 SQLite、事件模型、Jellyfin/Trakt 合成解析，5 项 XCTest 通过。
- 2026-12-24 F0-06/07：用户明确授权把阶段源码写进 Git，提供十张应用参考图。新增 UI_SPEC.md、Catalog.swift、CatalogTests.swift，更新六份模块文档。Linux swift test --jobs 2 共 7 项通过。整合基线 3529fbe899ba8052b5ba6f64b752bb1b5ea92e94，不是已公布合同；MODULE_CONTRACT.md、HANDOFF.md 尚未找到。读取该基线 9 个 workflow，原型分支不匹配 push 分支条件，也无 create 触发。仅计划写入独立 feat/film-prototype，正式 feat/film 保留给合同。没有修改共享文件、原始截图、真实记录、CI 或发布配置。

- F0-08：独立 FilmLogUI 库新增 FilmLogPreviewRoot，四个原生导航入口、海报/列表切换、状态选择、合成搜索、片单、档案概要、设置和会话内添加；无 @main、无真实网络或数据持久化。iOS 目标语法解析通过，Linux 核心 7 项测试通过。无 Xcode 原生构建。

- 2026-12-24 F0-09：独立目录续接 c5902ed，合同仍缺失。新增 SQLite v2 片库迁移、身份去重、电影历史、TMDB 搜索及分页、FilmLogRoot、Keychain、十配色、独立 DevHost 和分级设置/FAQ/会话日志。Linux 13项通过，iOS源码语法通过。未运行原生构建或真实联网。仅变更影视目录及文档。

- 2026-12-24 F0-10：总控 HEAD 17c6eaa2786b09fcf62d55198266b401e663dd28，合同文件仍404；继续独立原型。SQLite v3、季集缓存、逐集历史、热门、统计、四布局和统一背景；17项测试通过，iOS语法通过。9个源码/测试blob与本地哈希一致。未改共享文件。

- F0-11a：新增 PersonalArchive、PersonalNote、FilmCollection，SQLite v4 独立档案存储、版本冲突保护及作品归属校验。新增两项 XCTest，当前轮未运行。总控合同仍缺失，仅提交独立核心源码。

F0-11b：私人评分、影评、标签、片单创建与成员编辑已连接 SwiftUI 与 v4 存储；独立详情及编辑页，保留主题和导航。尚未运行新增测试或原生编译；片单删除、智能规则、统计图及同步仍待办。

F0-12：新增组合智能筛选、标签统计条形图及标签下钻页面；新增1项测试覆盖组合条件、未知评分和档案隔离。仅源码，尚未运行测试或原生编译；筛选规则暂未持久化。自动同步与最终合同仍待办。

F0-13：新增显式本地作品/剧集映射的 JSON 历史解析及 Trakt 只读历史请求构造，凭据不进入 URL，未知日期/时长保留。新增2项测试未运行；尚无文件选择UI、实际网络执行、OAuth、游标或自动同步。正式合同仍缺失。

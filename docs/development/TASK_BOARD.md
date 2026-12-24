# PlayLog 长期任务看板

## N0–N2 首批 · work/ios-recovery
| ID | 优先级 | 状态 | 证据/下一步 |
|---|---|---|---|
| N0-01 | P0 | 远端核对 | main d0a4bc0、无开放 PR、独立分支；用户本地工作树不可访问 |
| N0-02 | P0 | 待测试 | 全仓回归待可检出源码环境 |
| N1-01 | P0 | 阻塞 | Actions 51371472035：两组 AX 初始化超时、原生返回缺少设置标题、游戏库组取消；九组门槛保留 |
| N2-01 | P0 | 源码待验收 | 五/六项预览、完整库展开、已知时长和个人成就统计、成就角标与每款进度；隔离模型断言通过，新增 XCTest 未执行 |
| N2-02 | P0 | 待验收 | 账号导航、深浅色、六布局八配色、真实设备和大库 |
| N2-03 | P1 | 待开发 | 发现双列、统一详情、真实逐项成就、足迹与游戏库 |


> **2026-12-24 · 项目暂停开发。** 以下为历史进度与未来路线，不构成继续开发或发行授权；以 [封存与交接](FROZEN_STATUS.md) 为准。

## V4 · 当前开发队列

| 任务 | 优先级 | 状态 | 依赖与验收 |
|---|---|---|---|
| V4-01 | P0 | 待测试 | 共享 UI token/卡片/模块/同高指标、首页和账号轨道源码；静态核对和 XCTest 用例，Xcode 与真机仍待运行 |
| V4-02 | P0 | 待测试 | 五根 NavigationPath、跟踪首跳、显式恢复、iOS 26 收缩偏好及新增账号/收藏/手势/管理导航测试；静态核对通过，原生待跑 |
| V4-03 | P0 | 待测试 | Steam DOM 回退/零进展、Epic 详情内匹配及可选公共中文名、GOG 库路径；Node 两套通过，Swift 契约和真实账号待验 |
| V4-04 | P0 | 待测试 | 首页预览、发现价格/标签、空搜索与直筛、统一详情、公共成就及匹配名展示；静态核对通过，Swift/视觉/真实页面待验 |
| V4-05 | P1 | 待测试 | 真实足迹、个人成就/里程碑、菜单筛选/平台树、设备统计源码；XCTest、真机待验 |
| V4-06 | P1 | 待测试 | 我的与收藏顺序、导入来源及地区、FAQ/备份层级；原生及恢复回归待验 |
| V4-07 | P0 | 待测试 | [第四轮](https://github.com/Darkspace-As/PlayLog/actions/runs/51332880150) 编译、63 单元通过；足迹等多项导航通过，收缩开关、查询及启动/终止超时失败，视觉取消；继续在 main 接续 |
| V4-08 | P0 | 已阻塞 | 源码整合不代表通过原生门槛。无 V4 IPA；完整同 SHA 验证和真实设备后再交付候选，正式 Release 仍另确认 |
| V4-09 | P0 | 待测试 | main 续接：原生收缩设置、冷启动持久性、完整测试计划、7 组独立 runner、候选显式授权和签名校验；需新 SHA 的 XCTest/视觉及实机核验 |
| V4-10 | P0 | 待测试 | 7 原生验证组/统一验证入口，等待同 SHA 实际 XCTest，失败阻断候选 |
| V4-11 | P0 | 待用户验收 | 结构化 Steam 读表、旧库补绑、停止/身份保护；合成回归通过，真实国区待验 |
| V4-12 | P0 | 待测试 | Epic 真实图片 URL、已匹配 ID 回退、同名约束与资料短期重试；Swift 及真账号待验 |
| V4-13 | P0 | 待测试 | 账号界面共享间距、圆角与列表对齐；原生视觉各组/真机待验 |


**Agent A0–A8**：独立工程、A1–A7 核心源码及 A8 iOS 导入源码纳入封存整合；原生验收与后续开发暂停，详见 [独立任务看板](../../agent/PLAN.md)。

以下 S0–S8 是既有任务追踪，不删除；未合入的独立改动重新核对后安全衔接。

> LAYOUT-01：独立分支 chore/repository-layout，目录/README 整理与 Linux 源码回归已完成，本轮与移动分支协调后整合。LAYOUT-02：既有运行模块和打包路径迁移待评估与授权。见 [目录整理指南](REPOSITORY_LAYOUT.md)。


维护规则见 [AGENTS.md](../../AGENTS.md)。任务状态变化时更新实际结果、提交与阻塞。阶段验收记录和产品范围见 [下一阶段计划](NEXT_WORK_PLAN.md)。状态使用「待规划、待开发、开发中、待测试、待用户验收、已完成、已阻塞、已推迟」。


| 编号 | 工作组 / 负责人 | 优先级 | 状态 | 交付与文件 | 依赖 | 验收 | 实际结果 / SHA / 未完成 |
|---|---|---|---|---|---|---|---|
| S0-01 | A/H / 主任务 | P0 | 已完成 | Git 基线、既有功能与测试证据，`AGENTS.md`、本表、计划与日志 | — | 远端引用与本地对象一致，候选完整继承 P0–P3 | `main f5d275a`，候选 `5856875`；8 分支、3 个合并 PR、3 标签、150 个可达提交。 |
| S0-02 | B/G / iOS 导航工作树 | P0 | 待测试 | 用真实 XCTest 日志定位导航，`ios-ui-tests/` 及相关 iOS 页面 | S0-01 | 通过旧失败场景和 iOS 26 五栏/多层返回回归 | `5856875` 单元通过，导航失败。UI 与 Switch 修复已提交 c939be7，待模拟器验收。基线见 [51171376917](https://github.com/Darkspace-As/PlayLog/actions/runs/51171376917)。 |
| S0-03 | A/H / CI 工作树 | P0 | 待测试 | 收敛候选和主线验证入口，`.github/workflows/` | S0-01 | 审阅分支与 main 可按明确触发执行；收集同一 SHA 测试与设备产物 | `6966683` 已收敛路径并通过 actionlint、Bash 与调度检查；待验证完整运行。 |
| S0-04 | G/E / Windows 测试工作树 | P0 | 已完成 | SQLite 资源释放回归，Python 存储与测试 | S0-01 | 原生 Windows 可清理隔离 SQLite 文件，事务、回执、队列及旧档案兼容 | `33bc967`，132 项 Python、Node、HTTP 和性能通过；Linux 隔离进程交给候选 CI。 |
| S0-05 | A/G/H / 主任务 | P0 | 已阻塞 | 合并 PR 并同步正式 main | S0-02–04、S6-02 | 新 SHA 自动化与必要真机/真实账号通过，用 PR 合并，无丢失与重复提交 | `f5d275a` 仍为 main；现有导航及真实验收待通过。 |
| S1-01 | B / 原生 UI | P0 | 待测试 | 五栏与二三级走查，`ios/Design/Appearance.swift`、`ios/App/PlayLog.swift`、`UI_SPEC.md` | S0-02 | iPhone 小屏/常规、iPad、深浅和动态字号，返回恢复一级底栏 | R1 源码在 `1347a3f`，iOS 26 编译已验证；视觉、尺寸与返回待验。 |
| S1-02 | C / 平台接入 | P0 | 待用户验收 | 六平台的账号、刷新与失败保护，`Accounts.swift`、`AccountPanel.swift`、`PlatformProfiles.swift`、`GOGPublic.swift` | S0-02 | Steam/Epic 优先，真实数量、时长、授权保持、账号隔离与重试 | `8e03c01`、`bbd90ba` 已实现部分能力；需本人登录，按 [账号与真机验收](../mobile/IOS_ACCEPTANCE.md)。 |
| S1-03 | C/E / 账号写入恢复 | P1 | 待测试 | 约束导入账号预览、游戏库和已入库确认的写入次序，`Accounts.swift`、`AccountLedger.swift`、`AccountImportTests.swift` | S0-02 | 确认写入失败或重启后可恢复；保留较新记录与独立账号；重试不重复入库 | 本地 `work/s1-account-receipt` 的 `4b47cc3` 增加期望回执落后、重读与失败回归，静态检查通过，待 XCTest。 |
| S2-01 | D / 游戏资料 | P1 | 待开发 | 逐来源的图片命中与性能基线，`ArtworkCache.swift`、`StoreSearch.swift`、`Discover.swift` | S1-02 | 600/1000/10000 条分级采样，确认商品身份、缓存命中、失败回退与区域状态；外部图片加载采用一致的边界和解码策略 | `bbd90ba` 原图优先与契约已验证；已检查三地公共 Steam 后端，缺实图覆盖率、外部封面加载回归和实机内存。 |
| S2-02 | D/G / 图片工作树 | P1 | 待测试 | 外部 HTTPS 封面限量下载、重定向及降采样，`ArtworkCache.swift`、`ArtworkTests.swift` | S0-02、S0-03 | 既有平台图源行为保留，第三方封面请求有限长、超时、禁凭据与正确解码 | 本地 `work/s2-artwork` 的 `3926bc0` 已静态检查，待 XCTest；保持 S0 SHA 不变。 |
| S3-01 | E / 数据同步 | P0 | 待用户验收 | 本机/Files/服务器的兼容与双机恢复，`MobileTransfer.swift`、`FolderSync.swift`、`PendingWrites.swift`、`web/sync.js` | S0-04 | 并发离线编辑、恢复中断、撤权、旧备份与签名升级可复现且数据保全 | `5ad6ff8` 共享冲突比较及通关字段实现；实际网盘和 iPhone 双机仍待验。 |
| S3-02 | E / 数据同步 | P2 | 待规划 | CloudKit 独立模式与备份来源评估，`MOBILE_SYNC.md`、`ARCHITECTURE.md` | S3-01 | 先核对 Apple 能力、签名与沙盒，再使用可迁移的现有协议 | 未接入 CloudKit；保留已有 Files 文件同步能力。 |
| S3-03 | E/G / 目录恢复 | P1 | 待测试 | 外发文件替换前记录旧版及预期摘要，`FolderSync.swift`、`BuildSevenTests.swift`、`MOBILE_SYNC.md` | S3-01 | 文件已替换但回执未写入时可核对恢复；本机新改动和未知网盘文件受保护 | 本地 `work/s3-folder-receipt` 的 `433d5e8` 已通过 Android 互传契约和静态检查，新增 XCTest 待运行。 |
| S4-01 | F / 记录档案 | P1 | 待测试 | 场次、通关史、回顾与平台时长口径，`PlayerJournal.swift`、`PlayDays.swift`、`Insights.swift` | S0-04、S3-01 | DST、跨午夜、重叠、旧数据、月年报告；对比真实场次与平台累计 | `5ad6ff8` 已引入可选历史，现有合约与合成基准已跑；设备待验。 |
| S5-01 | F/G / 扩展 | P2 | 待开发 | 既有声明式组件、小程序示例及权限，`miniapps/`、`ToolManifest.swift`、`ToolShelf.swift` | S1-01 | 本地与链接导入，版本、拒绝未授权操作、示例可运行，文档可复现 | 已有 M0–M7 与 JSON 契约；新增组件尺寸、自定义及后续分发评估待开展。 |
| S6-01 | G / 测试安全 | P0 | 待测试 | 跨端回归、隔离浏览器、HTTP 与大库性能，`verify_source.py`、测试与文档 | S0-02–04 | 共享格式与原有数据兼容，按路径发布真实结果 | 历史 30 Node、Chromium 和旧 Android 夹具通过；最终 SHA 需复验。 |
| S6-02 | G/B/C/E / 项目所有者与开发 | P0 | 待用户验收 | 实体 iOS、真实平台、原签名升级、iCloud/网盘，`IOS_ACCEPTANCE.md` | S0-02、S0-03 | 真机复验可操作且只记录脱敏指标，完成必要签名/恢复检查 | [#2](https://github.com/Darkspace-As/PlayLog/issues/2)、[#5](https://github.com/Darkspace-As/PlayLog/issues/5) 开放。 |
| S7-01 | H / 发行 | P0 | 已阻塞 | 主线固定 SHA，GitHub Release、产物与校验，`RELEASE_CHECKLIST.md`、`RELEASE_NOTES.md` | S0-05、S6-02 | 候选、签名和 GitHub Release 的源与产物一致，旧标签保留 | `5856875` 已核验未签名设备候选；当前公开为 `v0.4.0-rc.2` Build 7。 |
| S8-01 | A/F/H / 跨平台 | P2 | 已推迟 | Android 长期签名、Web/PWA、桌面、Docker 和本地化 | iOS 主线稳定 | 各平台独立发布和数据兼容门槛通过 | 保留共享兼容测试，其他平台尚未进入本轮发行。 |

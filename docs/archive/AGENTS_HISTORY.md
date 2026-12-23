> 历史协作授权与阶段说明，**不构成当前授权**。当前规则以根 AGENTS.md 与封存交接为准。

# PlayLog 开发协作说明 / Agent guide

## 当前 A8 授权（2026-12-24）

用户明确要求 A8 由本对话在同一独立 Agent 分支直接完成双方源码对接；从已核验最新 main 08556b0 与既有 feat/agent-a1 3edd9fd 合并基线，允许本轮新增 iOS Agent 导入、兼容测试及相关文档。保持原生 iOS 既有界面、账号、日志及备份格式不变，非本功能的 iOS 修改、Android/Web、服务端、版本和 CI 不动。PR 保持草稿；用户另行决定合并 main。未授权 A9 Windows/iOS Build/Release 或远端 CI。

## 当前主线约定 · 2026-12-23

用户确认本对话维护 PlayLog 游迹本体（iOS 优先），以后始终以 GitHub 最新 `main` 为基线及最终落点。短期审阅分支只用于核验和合并，不延续旧开发分支；不得改动独立 agent/、历史标签、已发行包或用户数据。当前 V4-10–13 继续 Steam/Epic、统一 UI 和原生验收，保持统一 UI、五栏原生 Liquid Glass 与二三级隐藏。main 的专用 iOS 验证入口默认只验证，明确选择构建候选才可在全部同 SHA 测试成功后生成未签名 IPA；正式发行仍需用户另行确认。

## 当前授权 · 三分支源码整合（2026-12-23）

用户明确要求将 iOS V4、目录整理（PR #8）、独立 Windows Agent（PR #7）全部同步到默认 main。本次只合并源码、文档和测试，不代表正式发行或验收通过，不触发 Build/Release。之后两个开发对话均以实际最新 main 为共同起点，分别维护移动端、agent/；根/shared 变化需协调，不覆盖彼此。旧 iOS 真实账号、导航和视觉失败必须继续解决，源代码入 main 不豁免候选及正式发行门槛。保留所有历史分支、标签、用户数据与发行包；诊断分支仅供排查。

## 当前最高优先级 · V4（2026-12-23）
用户已根据两批真机问题与参考截图确认 V4，按 [V4 计划](../../docs/mobile/IOS_REDESIGN_PLAN.md) 顺序落实。原始 main 基线 f428792；V4 在 fix/ios-v4-ui-foundation 分阶段审阅，现统一入 main，不覆盖旧工作树、标签、存档或发行产物。统一 UI 是必须通过的验收门槛，先使用 Appearance.swift 的 PlayLogUI、PlayLogCard、PlayLogModuleRow 等共享组件，不为单页另造样式。五栏首跳必须走 PlayLogRootStack/PlayLogRootLink 或其 NavigationPath；仅深层保留原生 NavigationLink/目的绑定，禁止新增未跟踪的根级直接推入。六布局八配色保留；根级原生 Liquid Glass，二三级隐藏；仅根级可设滚动收缩（默认始终显示）。以小黑盒的信息结构为主参考，开源项目辅助技术实现，原创视觉，不复制品牌界面。
- iOS 优先，Android/Web/旧桌面新增功能暂停，独立 agent/ 项目按其自身计划开发；只在共享数据格式变更时做兼容回归。
- 账号、商品、作品、成就及场次来源不可混淆；Steam 公共资料仅补充 Epic/GOG 游戏元数据，不替代拥有权、个人时长或成就。
- V4 先候选 IPA，不自动正式 Release；每阶段代码、可用测试、限制和截图验收均单列。第四轮原生编译及 63 单元测试通过，导航/视觉仍未通过；后续按任务编号推进，不声称未验证的功能已修复。
- 普通帮助移到设置 → 帮助与常见问题；必要风险、错误仍就地提示。每轮告知还需要哪些截图或真实设备数据，不索取密码、Cookie 或登录密钥。公开仓库禁止提交私人账号标识、原图、真实游戏清单和数据库。

## 当前目录规范

根文档归入 [文档中心](../../docs/README.md)，Python/JS/隔离集成测试归入 [测试目录](../../tests/README.md)；详见 [目录整理指南](../../docs/development/REPOSITORY_LAYOUT.md)。保留原生工程、旧 Python 运行入口、Swift 契约及打包路径。Agent 的工作范围和协议见 [agent/AGENTS.md](../../agent/AGENTS.md)；新采集器仅初始化，不冒充既有 tracker。

## 长期开发规则 · 当前总任务

PlayLog 游迹是以个人隐私和游戏数据为中心的跨平台档案。iOS 是当前主线；稳定后再推进 Android、Web/PWA、桌面记录器与自托管。当前先做 S0 现有成果整合与安全验证，随后优先做 iOS UI 和账号（S1）、资料图片（S2）、数据同步（S3），逐步完成记录（S4）、扩展（S5）、验收（S6）与 iOS 发行（S7）。其他平台发行在 S8。每项状态及负责人见 [任务看板](../../docs/development/TASK_BOARD.md)。

1. 开工先核对远端默认 `main`、开发分支、开放 PR、Tags、Release、近期提交和 Actions，再核对本地分支、工作区与未提交修改。Git 传输受限时可用 GitHub API 复核同一 SHA。
2. 从已确认的正确基线接续，保护既有提交、未提交修改及实盘数据。整合时验证祖先与实际代码差异，已包含的提交只合一次。保留历史分支、标签和发行产物，诊断代码独立保留。
3. `main` 是唯一正式产品主分支；工作分支经审查和验收后走 PR 合并。禁止强推、重写已公开历史、删除历史分支、覆盖用户本地修改。
4. 每轮按「远端 → 本地 → 任务 → 开发 → 测试 → 审查 → 提交 → 推送 → 合并 → 文档」推进。给任务编号、负责人、依赖、文件和验收标准，适用测试通过后提交并正常推送，复核远端 SHA。阶段结束更新计划、日志、README 与交接。
5. Windows 本地优先开发、装依赖及执行可用测试。macOS Actions 负责 Swift 契约、XCTest、iOS 26 界面与 arm64 IPA。记录版本与命令，同一提交已有有效运行就复用结果。真实账号、实体设备、签名与升级单独验收。
6. 并行工作采用独立工作树或分支，先确定文件归属、共享数据与原生导航合同，再由主任务集成和回归。权限或设备阻塞时继续无依赖的工作。
7. 一级保留苹果 SwiftUI 原生五栏及 iOS 26 Liquid Glass，二三级隐藏并有真实返回路径。保护六布局、八配色和辅助功能。保持平台、商品、账号、作品、场次与档案身份独立，未知数据保留未知。共享格式变更必须运行跨端兼容回归。
8. 不提交密钥、令牌、Cookie、真实数据库、账号标识、私人游戏清单或未脱敏演示。新 iOS 版本从已经验收的 main SHA 发行，实际下载核对标签、IPA、SDK、Build、bundle ID、架构、签名状态与 SHA-256。允许将已验证设备构建交付为未签名候选；合并和正式发行仍需完成现有真实设备、账号与签名验收及对应授权。

以下按时间保留历史授权。当前执行以总任务、任务看板与实际测试证据为准。

## 当前主线 · iOS 体验重整（2026-12-23；优先于旧阶段）
用户确认 [Issue #5](https://github.com/Darkspace-As/PlayLog/issues/5) 的整体整改计划并明确：原生 Apple Liquid Glass 一级导航始终保留；二三级详情与管理隐藏；多级界面同一套 UI。以小黑盒的信息组织和交互逻辑为主要产品参考、开源项目为辅助，原创视觉。普通说明集中在「我的 → 设置 → 帮助与常见问题」，业务页只提供必要操作、状态和风险。每轮说明需要哪些参考或真实设备验证，不索取密码/凭据。
本轮以 Build 9 分支 ec9ed7f 为基线，新审阅分支 fix/ios-unified-experience。先完成 R1，再账号/图片/发现/CI，保留用户数据、六布局八配色、全部现有平台接口。Android/Web/Desktop 暂停。未完成实机 UI 确认和真实账号验收前不合并、不发行。旧工作流任务已失败，不代表 IPA 编译失败。记录见 docs/mobile/IOS_REDESIGN_PLAN.md、docs/architecture/UI_SPEC.md、docs/development/DEVELOPMENT_LOG.md、docs/development/AI_HANDOFF.md。使用 [skip ci]；独立 iOS 验证流程待明确执行，无自动 Release。
公开仓库不写入用户截图、账户标识、真实库明细及私人信息。

## 当前授权 · iOS Build 9（2026-12-23）

用户明确授权优先 Apple 端 Build、Release 与 IPA；其他端暂缓。接续 fix/p0-p1-quality 5d6f2dd，仅构建 iOS 0.4 Build 9 候选；先校验设备 IPA，随后 Swift 契约、模拟器单元与导航测试，通过才发布预发行版，未签名。真实账号、签名及真机仍需本人验收，不宣称 1.0。#2 保持开放；此次未另行要求合并 main。

## 当前授权 · P4 受限测试和整改（2026-12-23）

用户确认根据 P3 报告继续 P4；以审阅分支 fix/p0-p1-quality 的 5ad6ff8 为起点，批准 iOS 模拟器测试编译、Swift/XCTest 与隔离 Chromium 回归及实际失败修复。独立 p4-simulator.yml 不打包 IPA、APK 或 portable，不发布、签名、改变版本或合并 main；保留真实账号、物理设备及签名升级为后续验收，Issue #2 保持开放。不得把模拟器、合成 DOM 或合并当成真实平台成功；实际结果需更新计划和日志。

## 当前授权 · P3 源码收尾

2026-12-23 用户确认完成 P3。接续审阅分支 `fix/p0-p1-quality` 的真实提交 `8e03c01`，以远端 HEAD 为准。来源独立刷新、缺项覆盖、跨端通关历史与已验证同步冲突比较。个人档案可选 pastCompletions，旧记录、六布局八配色、账号、场次和备份继续保护。Web 资源统一 v34。禁止 Build、Release、合并及主动触发工作流；用 [skip ci]。P4 须明确授权受限模拟器测试，Issue #2 保持开放。真实私人平台数据、真实设备和完整周目目标同步不能标为通过。

## 当前授权 · P2/P3 账号可用性优先

2026-12-23 用户确认 P2/P3 一起继续，先六平台导入、GOG 参考公开库站点，手机平台后置。以远端审阅分支 `fix/p0-p1-quality` 实际 HEAD 为准，本轮接续 addf9e5。保护原始数据及六布局八配色，跳过自动 CI、不构建、不发版、不合并。GOG 仅访问 GOG 原站公共接口，不向第三方参考站发送用户名、密码或 Cookie；旧库关联需核对玩家。参阅计划、日志、验收。Issue #2 保持打开。

## 当前授权 · P2 源码精修

用户确认继续按计划，接续审阅分支 fix/p0-p1-quality 的 18c285e（实际接手先核对远端）。暂不启动 Build/Release/合并；单独询问是否允许测试编译。release.yml 对该分支手动运行只执行模拟器测试编译与两类测试，排除 portable 和设备 IPA。不触发工作流，使用 [skip ci]。#2 保持打开，保护原数据、六布局八配色，参考 [计划](../../docs/development/NEXT_WORK_PLAN.md)、[日志](../../docs/development/DEVELOPMENT_LOG.md)、[验收](../../docs/mobile/IOS_ACCEPTANCE.md)。

## 当前授权 · P0/P1 源码审阅

2026-12-22 用户授权完成 P0/P1，从 main f5d275a 开始，审阅分支 fix/p0-p1-quality；仍暂不 Build、Release 或合并。使用 [skip ci] 避免自动构建；保留 #2 待真机。先核对 [计划](../../docs/development/NEXT_WORK_PLAN.md)、[日志](../../docs/development/DEVELOPMENT_LOG.md)、[交接](../../docs/development/AI_HANDOFF.md)、[验收](../../docs/mobile/IOS_ACCEPTANCE.md)。旧授权只作历史记录。

## 当前授权 · Build 8（PR #4，暂停 Build）

用户最新明确要求归并全部本轮产品修改到默认分支 main、重写 README，完成即暂停；不再启动 Build、发布或新增功能。此次在完整 iOS 测试尚未通过的情况下允许源码合并，但不能宣称已验证发布。用 `[skip ci]` 合并提交避免自动启动新构建，不修改全局 Actions/保护规则。诊断分支不合并。接手先读 [计划](../../docs/development/NEXT_WORK_PLAN.md)、[日志](../../docs/development/DEVELOPMENT_LOG.md)、[交接](../../docs/development/AI_HANDOFF.md)、[验收](../../docs/mobile/IOS_ACCEPTANCE.md)，核对 main 实际 HEAD 与 PR 状态。历史授权仅供追溯；需要用户再次授权才能 Build。

## 当前主分支 · 2026-12-22

本轮用户已授权完成既定可开发事项、合并主分支、重写 README 和 Build 验证。[PR #3](https://github.com/Darkspace-As/PlayLog/pull/3) 已合并 main，合并提交 3f7898f。继续开发从远端 main 开始，不再从旧审阅分支覆盖；新的统一 CI 构建未签名 IPA、临时签名 APK、Web 及桌面候选，不自动发布 Release。核心作业已成功，汇总 job 两次未执行；若再次遇到，按 [候选记录](../../docs/builds/3f7898f/README.md) 取回已核验产物，勿宣称失败的 job 已通过。先阅读 [计划](../../docs/development/NEXT_WORK_PLAN.md)、[开发日志](../../docs/development/DEVELOPMENT_LOG.md)、[接手说明](../../docs/development/AI_HANDOFF.md)，再核对 Actions 及 #2 实机反馈。以下历史构建授权不得当成当前发版授权。

## 2026-12-22 · 0.4 构建 7

从 7aa8e99 继续，用户已授权 Build 与 Release。使用独立发布分支 release/0.4.0-rc.2。核对 [最新开发记录](../../docs/development/DEVELOPMENT_LOG.md)、[预发布说明](../../RELEASE_NOTES.md) 和 [实机验收](../../docs/mobile/IOS_ACCEPTANCE.md)。构建 5 链接与早期计划仅供追溯。

本轮收紧账号部分读取、时长识别、合并确认和文件版本检查。按顺序继续真实多账号登录、双机与网盘延迟、撤销授权、原签名升级。模拟器验证与真实设备分开记录。未完成这些验收前维持 0.4 候选，不进入 1.0。

> **2026-12-22 · 移动构建 5**　[iPhone ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/50958506022/artifacts/17504373402) · [Android ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/50958506022/artifacts/17504964502) · [安装](../../docs/mobile/MOBILE.md) · [同步与备份](../../docs/mobile/MOBILE_SYNC.md) · [账号说明](../../docs/mobile/IOS_ACCOUNTS.md)。iOS 未签名，Android 临时签名。升级前请先导出并核对备份。



> **历史版本 · 手机优先**　[移动预发布 v0.4.0-mobile.1](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-mobile.1) 已基于 853b804 发布。[工作流](https://github.com/Darkspace-As/PlayLog/actions/runs/50945890224) 验证 Android 本地 WebView APK 的临时 v3 签名、入口与资源，以及 iPhoneOS 未签名 IPA 的 arm64 与归档。下一步按优先级验证 Android 真机离线新增、重启与导出恢复，确定长期签名，再用 Apple 开发团队签名验证 iPhone 真机及 TestFlight。未经验证不得宣称真机通过。详见 [安装说明](../../docs/mobile/MOBILE.md)。

> **2026-12-22 · 发布结果**　[PR #1](https://github.com/Darkspace-As/PlayLog/pull/1) 已合入 main。[v0.4.0-rc.1](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-rc.1) 基于 5e1a8b2，三个 Python/Web 包与本地 SHA-256 一致。iOS 请取 main 的 d729b16 或后续版本，标签源码未含编译修复。[模拟器 Release 编译](https://github.com/Darkspace-As/PlayLog/actions/runs/50944312162) 和 Swift 契约通过。尚无签名 IPA，下一步为真机、真实浏览器及桌面 GUI 验收。下文旧状态仅作历史记录。

> **2026-12-22 · 组件与小程序**　[近期计划 M0–M7](../../docs/development/COMPONENT_PLAN.md) · [作者手册与示例](../../miniapps/README.md)。M7 已接入待玩、回忆、月报、年卡及快捷补录等功能。M6、M7 验收见 [验证记录](../../docs/acceptance/M7_ACCEPTANCE.md)。浏览器、iOS 编译与真机、真实公网及玩家任务仍待验证。

> 长期调研与规划见下方。先看 [未来规划](../../docs/development/FUTURE_PLAN.md) 和 [开源依据](../../docs/research/OPEN_SOURCE_RESEARCH.md)，区分提案和已实施能力。

本仓库是 PlayLog（游迹）个人游戏档案。接手时先确认真实 Git HEAD、当前分支及 PR，而不是假设 main 已含最新工作。

## 首先阅读

0. [docs/development/FINAL_HANDOFF.md](../../docs/development/FINAL_HANDOFF.md)：当前开发会话最终交接、运行命令、外部验收和恢复门槛。
1. [docs/development/AI_HANDOFF.md](../../docs/development/AI_HANDOFF.md)：当前任务状态、接手步骤、验证命令与注意事项。
2. [docs/development/NEXT_WORK_PLAN.md](../../docs/development/NEXT_WORK_PLAN.md)：用户批准的多维开发路线及候选范围。
3. [docs/development/DEVELOPMENT_LOG.md](../../docs/development/DEVELOPMENT_LOG.md)：按时间记录已实施工作、测试和阻塞。
4. [docs/architecture/UI_SPEC.md](../../docs/architecture/UI_SPEC.md)：界面语义、原型布局、组件与状态规范。
5. [RELEASE_CHECKLIST.md](../../RELEASE_CHECKLIST.md)、[docs/development/ROADMAP.md](../../docs/development/ROADMAP.md)、[docs/development/PLAN.md](../../docs/development/PLAN.md)。

## 开发约定

- 保留现有用户数据、档案身份、历史校验、授权边界、离线队列与兼容性。先复现，再小步修复和回归；不整库重写或静默迁移。
- 修订 Web 壳资源时，检查 web_shell.py 的静态白名单及版本、web/index.html 的脚本顺序与代次 URL、manifest 图标、web/app.js 启动守卫及 web/sw.js 缓存版本/清单，保持同一提交；不要在已有代次下替换单个资源。
- 优先既定 R0–R2；新增大功能候选需用户选型，构建、签名、安装、版本号提升、Release 需明确同意。不得把夹具/模拟通过标为真实浏览器、账号或真机验收。
- 不将用户记录、数据库、token、Cookie、密钥或导出的私有备份提交 Git。不索取平台密码。
- 每轮先核对分支，更新任务状态；每批提交写入开发日志，结束时更新 docs/development/AI_HANDOFF.md、任务和测试结果，指出尚未完成内容。
- 本轮 `fix/ios-build7-feedback` 已通过 PR #3 合并 main。真实账号和设备反馈 #2 保持打开。后续合并仍按用户明确要求和通过的检查执行。以实际 Git 状态为准。

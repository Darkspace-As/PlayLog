# PlayLog 开发协作说明 / Agent guide

## 当前主线 · iOS 体验重整（2026-12-23；优先于旧阶段）
用户确认 [Issue #5](https://github.com/Darkspace-As/PlayLog/issues/5) 的整体整改计划并明确：原生 Apple Liquid Glass 一级导航始终保留；二三级详情与管理隐藏；多级界面同一套 UI。以小黑盒的信息组织和交互逻辑为主要产品参考、开源项目为辅助，原创视觉。普通说明集中在「我的 → 设置 → 帮助与常见问题」，业务页只提供必要操作、状态和风险。每轮说明需要哪些参考或真实设备验证，不索取密码/凭据。
本轮以 Build 9 分支 ec9ed7f 为基线，新审阅分支 fix/ios-unified-experience。先完成 R1，再账号/图片/发现/CI，保留用户数据、六布局八配色、全部现有平台接口。Android/Web/Desktop 暂停。未完成实机 UI 确认和真实账号验收前不合并、不发行。旧工作流任务已失败，不代表 IPA 编译失败。记录见 IOS_REDESIGN_PLAN.md、UI_SPEC.md、DEVELOPMENT_LOG.md、AI_HANDOFF.md。使用 [skip ci]；独立 iOS 验证流程待明确执行，无自动 Release。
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

用户确认继续按计划，接续审阅分支 fix/p0-p1-quality 的 18c285e（实际接手先核对远端）。暂不启动 Build/Release/合并；单独询问是否允许测试编译。release.yml 对该分支手动运行只执行模拟器测试编译与两类测试，排除 portable 和设备 IPA。不触发工作流，使用 [skip ci]。#2 保持打开，保护原数据、六布局八配色，参考 [计划](NEXT_WORK_PLAN.md)、[日志](DEVELOPMENT_LOG.md)、[验收](IOS_ACCEPTANCE.md)。

## 当前授权 · P0/P1 源码审阅

2026-12-22 用户授权完成 P0/P1，从 main f5d275a 开始，审阅分支 fix/p0-p1-quality；仍暂不 Build、Release 或合并。使用 [skip ci] 避免自动构建；保留 #2 待真机。先核对 [计划](NEXT_WORK_PLAN.md)、[日志](DEVELOPMENT_LOG.md)、[交接](AI_HANDOFF.md)、[验收](IOS_ACCEPTANCE.md)。旧授权只作历史记录。

## 当前授权 · Build 8（PR #4，暂停 Build）

用户最新明确要求归并全部本轮产品修改到默认分支 main、重写 README，完成即暂停；不再启动 Build、发布或新增功能。此次在完整 iOS 测试尚未通过的情况下允许源码合并，但不能宣称已验证发布。用 `[skip ci]` 合并提交避免自动启动新构建，不修改全局 Actions/保护规则。诊断分支不合并。接手先读 [计划](NEXT_WORK_PLAN.md)、[日志](DEVELOPMENT_LOG.md)、[交接](AI_HANDOFF.md)、[验收](IOS_ACCEPTANCE.md)，核对 main 实际 HEAD 与 PR 状态。历史授权仅供追溯；需要用户再次授权才能 Build。

## 当前主分支 · 2026-12-22

本轮用户已授权完成既定可开发事项、合并主分支、重写 README 和 Build 验证。[PR #3](https://github.com/Darkspace-As/PlayLog/pull/3) 已合并 main，合并提交 3f7898f。继续开发从远端 main 开始，不再从旧审阅分支覆盖；新的统一 CI 构建未签名 IPA、临时签名 APK、Web 及桌面候选，不自动发布 Release。核心作业已成功，汇总 job 两次未执行；若再次遇到，按 [候选记录](docs/builds/3f7898f/README.md) 取回已核验产物，勿宣称失败的 job 已通过。先阅读 [计划](NEXT_WORK_PLAN.md)、[开发日志](DEVELOPMENT_LOG.md)、[接手说明](AI_HANDOFF.md)，再核对 Actions 及 #2 实机反馈。以下历史构建授权不得当成当前发版授权。

## 2026-12-22 · 0.4 构建 7

从 7aa8e99 继续，用户已授权 Build 与 Release。使用独立发布分支 release/0.4.0-rc.2。核对 [最新开发记录](DEVELOPMENT_LOG.md)、[预发布说明](RELEASE_NOTES.md) 和 [实机验收](IOS_ACCEPTANCE.md)。构建 5 链接与早期计划仅供追溯。

本轮收紧账号部分读取、时长识别、合并确认和文件版本检查。按顺序继续真实多账号登录、双机与网盘延迟、撤销授权、原签名升级。模拟器验证与真实设备分开记录。未完成这些验收前维持 0.4 候选，不进入 1.0。

> **2026-12-22 · 移动构建 5**　[iPhone ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/50958506022/artifacts/17504373402) · [Android ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/50958506022/artifacts/17504964502) · [安装](MOBILE.md) · [同步与备份](MOBILE_SYNC.md) · [账号说明](IOS_ACCOUNTS.md)。iOS 未签名，Android 临时签名。升级前请先导出并核对备份。



> **历史版本 · 手机优先**　[移动预发布 v0.4.0-mobile.1](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-mobile.1) 已基于 853b804 发布。[工作流](https://github.com/Darkspace-As/PlayLog/actions/runs/50945890224) 验证 Android 本地 WebView APK 的临时 v3 签名、入口与资源，以及 iPhoneOS 未签名 IPA 的 arm64 与归档。下一步按优先级验证 Android 真机离线新增、重启与导出恢复，确定长期签名，再用 Apple 开发团队签名验证 iPhone 真机及 TestFlight。未经验证不得宣称真机通过。详见 [安装说明](MOBILE.md)。

> **2026-12-22 · 发布结果**　[PR #1](https://github.com/Darkspace-As/PlayLog/pull/1) 已合入 main。[v0.4.0-rc.1](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-rc.1) 基于 5e1a8b2，三个 Python/Web 包与本地 SHA-256 一致。iOS 请取 main 的 d729b16 或后续版本，标签源码未含编译修复。[模拟器 Release 编译](https://github.com/Darkspace-As/PlayLog/actions/runs/50944312162) 和 Swift 契约通过。尚无签名 IPA，下一步为真机、真实浏览器及桌面 GUI 验收。下文旧状态仅作历史记录。

> **2026-12-22 · 组件与小程序**　[近期计划 M0–M7](COMPONENT_PLAN.md) · [作者手册与示例](miniapps/README.md)。M7 已接入待玩、回忆、月报、年卡及快捷补录等功能。M6、M7 验收见 [验证记录](M7_ACCEPTANCE.md)。浏览器、iOS 编译与真机、真实公网及玩家任务仍待验证。

> 长期调研与规划见下方。先看 [未来规划](FUTURE_PLAN.md) 和 [开源依据](OPEN_SOURCE_RESEARCH.md)，区分提案和已实施能力。

本仓库是 PlayLog（游迹）个人游戏档案。接手时先确认真实 Git HEAD、当前分支及 PR，而不是假设 main 已含最新工作。

## 首先阅读

0. [FINAL_HANDOFF.md](FINAL_HANDOFF.md)：当前开发会话最终交接、运行命令、外部验收和恢复门槛。
1. [AI_HANDOFF.md](AI_HANDOFF.md)：当前任务状态、接手步骤、验证命令与注意事项。
2. [NEXT_WORK_PLAN.md](NEXT_WORK_PLAN.md)：用户批准的多维开发路线及候选范围。
3. [DEVELOPMENT_LOG.md](DEVELOPMENT_LOG.md)：按时间记录已实施工作、测试和阻塞。
4. [UI_SPEC.md](UI_SPEC.md)：界面语义、原型布局、组件与状态规范。
5. [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md)、[ROADMAP.md](ROADMAP.md)、[PLAN.md](PLAN.md)。

## 开发约定

- 保留现有用户数据、档案身份、历史校验、授权边界、离线队列与兼容性。先复现，再小步修复和回归；不整库重写或静默迁移。
- 修订 Web 壳资源时，检查 web_shell.py 的静态白名单及版本、web/index.html 的脚本顺序与代次 URL、manifest 图标、web/app.js 启动守卫及 web/sw.js 缓存版本/清单，保持同一提交；不要在已有代次下替换单个资源。
- 优先既定 R0–R2；新增大功能候选需用户选型，构建、签名、安装、版本号提升、Release 需明确同意。不得把夹具/模拟通过标为真实浏览器、账号或真机验收。
- 不将用户记录、数据库、token、Cookie、密钥或导出的私有备份提交 Git。不索取平台密码。
- 每轮先核对分支，更新任务状态；每批提交写入开发日志，结束时更新 AI_HANDOFF.md、任务和测试结果，指出尚未完成内容。
- 本轮 `fix/ios-build7-feedback` 已通过 PR #3 合并 main。真实账号和设备反馈 #2 保持打开。后续合并仍按用户明确要求和通过的检查执行。以实际 Git 状态为准。

# PlayLog · 历史封存记录

> 2026-12-24 后续授权已恢复 Windows Agent 及其独立候选构建。Games 也已补齐独立 PC 备份、恢复与兼容场次回执。以下为当时记录，当前进度见 [Agent 交接](../../agent/docs/WINDOWS_RC.md)。

**封存日期：2026-12-24。** 用户决定暂停 PlayLog 与 PlayLog Agent 的进一步开发，本轮仅整合已提交的成果、归类源码与文档、验证可用的本地回归。不生成新的 IPA、APK、EXE、安装包或正式 Release，也不主动触发远端构建。此处的“封存”指开发暂停和保留源码检查点，不是将 GitHub 仓库设为只读。

## 源码检查点

- PlayLog 手机端 V4 最新主线基线：[`08556b0`](https://github.com/Darkspace-As/PlayLog/commit/08556b06f3dd8584aa728e31a51498fae3b47b63)，此前产品 PR #9、#11–16 已合入 main。
- Agent：[`feat/agent-a1` / PR #10](https://github.com/Darkspace-As/PlayLog/pull/10)，包含 A1–A7 核心、A8 iOS 对接与最新 main 的合并基线。整理提交接续该分支；正式恢复以 main 实际最新 SHA 为准。
- 远端 Agent 基线为 [b2bc5e7](https://github.com/Darkspace-As/PlayLog/commit/b2bc5e74ffa83eda60ad340ad2597dd9246d224d)，其源码树与本地核验一致：`fba8459fc9235e0a613e1fb896724e1e849f5683`。其余 16 个产品、整理、候选或发布历史分支均为该基线祖先（ahead=0）；仅 ci/runner-diagnostic 另有 1 个诊断工作流提交，独立保留。历史分支、标签、发布、历史测试记录保留。
- 目录整理：内部 Python 服务模块移至 `playlog_core/`，iOS 按职责分组；原生契约、运行入口、资源、数据格式及版本保留。详见 [目录指南](REPOSITORY_LAYOUT.md)。

## 当前成果与未验收边界

| 模块 | 源码状态 | 接续时必须验收 |
| --- | --- | --- |
| PlayLog iOS V4 | 原生账号、统一 UI、五栏导航、游戏库、回顾与档案迭代已整合 | 真实 Steam/Epic/GOG 等账号、封面/匹配准确度、导航与视觉、同 SHA 完整 XCTest 及设备 |
| Agent A1–A7 | Rust/SQLite 进程观察、来源识别、媒体、存档、交换与同步、托盘原型 | Windows 原生构建、常驻、启动/休眠/退出、性能与真实文件、实际 WebDAV |
| Agent A8 | iOS 导入源码、ZIP/JSON 协议核心及合成生产者→接收逻辑 | Xcode 原生 ZIP/文件提供器/JSCore、真机导入及备份、Android 接收、实际云盘 |
| Android/Web/旧桌面 | 既有功能保留 | 复用当前回归并核对真实设备、浏览器及恢复 |
| A9、A10 | 未实施完毕 | 用户重新授权后按 Agent 计划实施和测试 |

最后已核对 iOS 验证 [51371472035](https://github.com/Darkspace-As/PlayLog/actions/runs/51371472035) 失败；此前 [51361105096](https://github.com/Darkspace-As/PlayLog/actions/runs/51361105096) 导航组失败。**没有新 V4 IPA，也不将源码整合视为原生成功。** 已有发行包仍按各自标签、签名和验收状态使用。

A8 的 PC vault 暂不包含在既有 MobileTransfer 备份；请保留原始交换包。观测时长与平台累计分开，不能把两者简单相加。

## 本轮本地验证

- `python verify_source.py --integration --recorder --performance`：135 Python 测试、31 Node 脚本、DST、JavaScript 语法、Linux 真实合成进程记录、HTTP 冲突保留、备份恢复及 10,000 条合成数据基准全部通过。
- Compose 挂载及 Python portable 依赖覆盖检查；隔离临时 ZIP / PYZ 测试验证旧桌面模块导入和独立 Web HTTP 入口（临时文件清理，无正式构建产物）。
- 实际上轮 Linux Agent 二进制生成全量/增量/ready ZIP 和 JSON，iOS 同源 JS 协议核心验证时长、媒体/存档分类、重复与缺口通过。Agent Rust 源码未变化；本轮未重新编译 Rust，沿用上轮 57 个通过、1 个夹具默认忽略的记录，并复跑实际交换测试。
- iOS Swift 文件内容逐字节保留，XcodeGen 源文件清单测试通过；未进行 Xcode、Windows 原生、浏览器真机、真实账号/云盘或签名验收。未发起远端 CI。
- Git 差异及新文档内部链接核对。

## 恢复路线（仅供以后使用）

1. 确认用户恢复开发授权、main SHA、开放 PR 与工作区状态；从实际 main 开两个独立分支。
2. 优先清除 iOS V4 原生验证失败、账号读取、视觉和导航门槛。保留 Apple 原生 Liquid Glass、统一组件、账号来源边界及所有数据。
3. 完成 Agent A8 的 iOS/Windows 真实双端导入；补 Android、文件同步和缺口处理。再推进 [A9/A10](../../agent/PLAN.md) 的交付与验收，并做签名、升级及回滚检查。
4. 只有用户明确要求且同一源码验证通过，才进入候选构建与正式发行。

## 资料入口

- [PlayLog 任务看板](TASK_BOARD.md) · [iOS V4 计划](../mobile/IOS_REDESIGN_PLAN.md) · [长期规划](FUTURE_PLAN.md)
- [PlayLog 开发日志](DEVELOPMENT_LOG.md) · [历史交接](AI_HANDOFF.md)
- [Agent 计划](../../agent/PLAN.md) · [Agent 日志](../../agent/DEVELOPMENT_LOG.md) · [交换合同](../../agent/CONTRACT.md)
- [历史协作授权](../archive/AGENTS_HISTORY.md) · [封存前 README](../archive/README_BEFORE_FREEZE.md)

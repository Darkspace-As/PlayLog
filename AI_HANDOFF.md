# PlayLog · AI 接手说明

最后更新时间：2026-12-21 23:48 CST  
适用：下一位开发者或 AI 接手 PlayLog，使用最新 PR 分支（如已合并，重新核对 main）。

## 当前基线与证据

- 仓库：Darkspace-As/PlayLog（私有）。
- 最新已通过回归的产品代码：`f7a92a7`，之后的提交仅更新日志与计划。
- 开发开始时 PR #1 的 HEAD：`6554262`；main：`ea6b48c`。工作分支：`fix/web-storage-durability`；[PR #1](https://github.com/Darkspace-As/PlayLog/pull/1) 尚未合并。
- 开始前重新确认实际 HEAD，因为本文件本身会随提交更新。分支内容优先于旧聊天、以前的 HEAD 或 main。
- 用户已确认按 [NEXT_WORK_PLAN.md](NEXT_WORK_PLAN.md) 的建议开展 R0–R2，并明确要求把计划与进度写入项目，供另一个 AI 接手。候选 C01–C06 的具体选型和 Build/Release 没有额外明确批准，暂不实施。
- 已知历史回归：111 Python、17 Node、DST 和 Linux 进程冒烟通过；Chromium 真实渲染缺二进制，iOS/真实账号/多设备未验收。

## 正在执行

| 阶段 | 状态 | 本轮任务 |
|---|---|---|
| R0 基线审查 | 进行中 | 核对远程树、本地源码 SHA，整理代码模块及风险，运行源码回归 |
| R1 数据安全 | 待实施 | 处理同一浏览器多标签页覆写风险；优先单写入者/检测陈旧快照，添加多上下文测试 |
| R2 UI 规范 | 待实施 | 建立页面规范、状态及组件准则；先规划今天/游戏库，不擅自重做每一页 |
| R3 模块化 | 待后续 | 先抽核心边界再逐页迁移，保持 API 与数据兼容 |
| R4 功能精修 | 待后续 | 现有功能优先，新功能单独选型 |
| R5/R6 实机/发布 | 外部条件待满足 | 真浏览器、账号、设备与用户授权 |

## 快速定位

- Web：`web/app.js`（档案、同步、导航、页面）、`web/theme.js`、`web/style.css`、`web/discover.js`、`web/sw.js`。
- 服务端：`server.py`、`archive_history.py`、`device_access.py`、`player_journal.py`、`store_catalog.py`。
- 桌面：`tracker.py`、`tracker_store.py`、`desktop.pyw`，平台识别与快照导入相关模块。
- iOS：`ios/PlayLog.swift`、`ios/Appearance.swift`、`ios/Archive.swift`、`ios/PendingWrites.swift`、各 Feature Swift 文件；尚未进行 Xcode 真机验证。

## 回归入口（仓库根目录）

```sh
python3 -m unittest discover -p 'test*.py'
for f in *.test.js; do node "$f" || exit; done
TZ=America/New_York node stats.test.js
for f in web/*.js; do node --check "$f" || exit; done
python3 recorder_smoke.py
```

可选真实浏览器：隔离静态服务 `python3 -m http.server 8788 --bind 127.0.0.1 --directory web`，另终端 `PLAYLOG_TEST_URL=http://127.0.0.1:8788 node web-theme-browser.smoke.js`。必须具备可运行 Playwright/Chromium；不要用 VM 脚本替代实测。

## 交接约定

先读本文件，再读 [NEXT_WORK_PLAN.md](NEXT_WORK_PLAN.md)、[DEVELOPMENT_LOG.md](DEVELOPMENT_LOG.md) 和 [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md)。每阶段结束更新这里的真实状态、提交链接、具体待办；不将未确认的新功能标为已批准。没有持续后台任务的情况下，本文件由实施者在每轮实际工作时更新。

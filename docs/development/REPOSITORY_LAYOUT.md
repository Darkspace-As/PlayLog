# 仓库目录整理 · 2026-12-23

## LAYOUT-01：无干扰第一阶段

- 工作分支：`chore/repository-layout`，基线 `f42879219a5d46f88f0ada8b286ee1e5b7236846`；Agent 保留 `feat/playlog-agent`（PR #7），本分支不复制或覆盖它。开工时 iOS Actions [51332880150](https://github.com/Darkspace-As/PlayLog/actions/runs/51332880150) 在 `fix/ios-v4-ui-foundation` 的具体 SHA `efee4ccc98ed8a80f97b5b2024b87637a897c327` 上运行。没有更改该分支、工作流配置或任务。
- 归类移动 85 个原根目录文件（21 份 Markdown、1 张设计图、63 个测试/基准/集成脚本）。现有历史保留；链接、import 和测试路径随目录更新。根目录从 134 项降至 50 项（含子目录；未计独立 Agent 草稿分支）。
- 根 `README.md` 重写为双项目入口、版本与状态、下载、目录、功能、平台、用户/开发文档。新增 [文档索引](../README.md) 与 [测试索引](../../tests/README.md)。
- iOS/Android/Web 原生和业务源码、Swift 契约、旧 Python 运行模块、`compose.yaml`、`requirements.txt`、源构建与候选检查工具、根发布文档路径和 `.github/workflows` 原封不动。仅 `RELEASE_CHECKLIST.md` 文档内部链接更新，不影响打包路径。
- 根 `verify_source.py` 保留统一入口，适配测试路径；Python unittest 默认 discovery 仍发现全集，旧根单独测试文件命令需改为新路径或模块调用。

| 原位置 | 新位置 | 备注 |
|---|---|---|
| 开发计划、日志、交接、任务看板 | `docs/development/` | 开发对话须改用新路径 |
| 架构、UI、平台限制 | `docs/architecture/` | 原内容保留 |
| 移动端安装、账号、同步、iOS 验收 | `docs/mobile/` | 原内容保留 |
| 开源调研、阶段验收、历史 README | `docs/research/`、`docs/acceptance/`、`docs/archive/` | 历史内容保留 |
| Accounts.svg | `docs/images/` | 历史预览链接保留 |
| 根 Python 单元测试 | `tests/python/` | 根目录运行 unittest discover |
| 根 JS 测试、基准与集成辅助脚本 | `tests/javascript/` | 根目录运行 node |
| 独立进程/HTTP/Python smoke | `tests/integration/` | `python -m tests.integration.<模块>` |

## 路径契约必须保留

`build_release.py` 的桌面/服务端包清单和 Compose 挂载大量依赖根 Python 文件；当前不移动它们。iOS 和 Android 工作流使用固定原生路径、Swift 合同和资源路径，当前保持。两份根浏览器冒烟 JS 是既有工作流的路径过滤项，也保留。

## LAYOUT-02：进一步源码整理（待移动端稳定并授权）

候选：旧 Python 自托管、桌面配置与公共协议逐步拆为 `legacy/` / `core/` 或独立包，移动端留在现有 `ios/`、`android/`。须设计兼容启动器、职责和 import 边界，更新打包映射与 Compose 挂载，然后验证所有旧启动方式、产物内容/入口、实际 Windows 与 iOS 构建后再合并。不能单靠搬目录就宣布兼容。Agent 继续独立；共享代码迁移先协调。

## 验证

- 整理前：`python3 verify_source.py` → 132 Python + 30 Node 通过。
- 整理后：`python3 verify_source.py --integration --recorder --performance` → 132 Python + 30 Node、DST/JS 语法、Linux 真实进程记录、HTTP 回环恢复与合成性能基准通过。合成 10,000 条统计不代表生产性能；Linux 记录不是新 Windows Agent。
- 文档相对链接与 Git diff 检查；验证原有打包输入路径、源文件与工作流不变。未执行 Swift/Xcode、真实 Chromium、Windows/iPhone 实机、签名、Build/Release；不得宣称 iOS 构建成功。
- 合并前先核实正在进行的 iOS 工作分支 HEAD；将对方新增的文档/测试按本映射同步，解决重命名冲突后再次完整回归。当前只提交草稿审阅，不直接改变 main 或 iOS 构建分支。

## 本轮三分支整合

用户授权合并 main；目录结构保持 PR #8，叠加 PR #7 的 agent/ 和 iOS V4 全部源码。V4 新增日志与测试改至新目录，旧包与分支均保留。后续从实际 main 开出独立分支，非候选发行。

## LAYOUT-02 · 2026-12-24 封存整理

用户授权统一主线、整理源码与 README，然后暂停开发。本轮移动内部业务模块及 iOS 功能文件，不迁移数据库、修改协议、版本、工作流或发行历史。历史上方的“尚未授权”描述仅属于当时阶段。

| 位置 | 职责 |
| --- | --- |
| `playlog_core/` | 原根 device_access、game_groups、game_metadata、market_monitor、player_journal、presence、steam_achievements、steam_login、store_catalog、watchlist 的内部业务实现 |
| `ios/App/`、`ios/Design/` | 应用主体、帮助与统一设计系统 |
| `ios/Accounts/` | 账号、公共资料及绑定 |
| `ios/Library/` | 游戏库、检索、身份、封面、商品、价格、成就 |
| `ios/Journal/` | 游玩档案、回顾、统计、记录状态、工具 |
| `ios/Sync/` | 档案、设备、待写入和双向同步 |
| `ios/Agent/` | PC 游戏档案导入、ZIP、vault 与投影 |
| `agent/src/` | 现有独立 Rust 模块：core/process/storage、identity/discovery、archive/capture、exchange/sync/desktop、metadata 等 |
| `docs/archive/`、`agent/docs/` | 原完整 README、历史授权、Agent CLI 详细使用手册；新 README 只保留项目介绍与稳定入口 |

iOS 文件按原文件名移动，`ios/project.yml` 显式更新所有源路径。Swift 契约用 Session、PlayDays、ToolManifest、StoreSearch、AccountLedger 保持原路径，JS 资源、原生项目、资产、测试工程不移动，保证现有工作流的固定输入。Python 服务模块 import 使用 `playlog_core`；Compose 挂载与 portable 打包清单同步更新，根 `server.py`、`desktop.pyw`、`tracker.py`、`backup.py`、共享 schema、校验与构建入口依旧有效。内部 Python import 路径不是公共 API；已有外部脚本若直接 import 内部模块须适配新包路径。保留 Web 资源平面路径及 Agent/Rust、Android 已有工程边界，不为视觉整齐迁移固定契约。

当前状态及恢复门槛见 [封存与交接](FROZEN_STATUS.md)。

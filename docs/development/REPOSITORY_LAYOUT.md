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

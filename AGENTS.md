# PlayLog 协作说明

## 当前状态 · 2026-12-26 · 暂时冻结

所有者已停止持续开发及自动推进。本次仅授权保存成果、整理文档和将三应用整合成果合入 main。该授权不延续到后续开发。保留全部历史、工作树和独立 Windows Agent 工作。未经所有者明确恢复，不得自动执行路线图、开发、远端构建、签名或发行。

接手先读 [开发状态](docs/DEVELOPMENT_STATUS.md)、[路线图](docs/ROADMAP.md) 和 [文件归属](docs/integration/OWNERSHIP.md)。原生证据属于 10f6d8266d，冻结合并未重建候选。主线为冻结入口，宿主及公共配置归 integration/multi-app，游戏为 Games，书籍和影视分别为 feat/book-prototype、feat/film-prototype。下方为历史阶段授权记录和长期协作约定。

## 历史 · 整合分支接续 · 2026-12-24

用户已明确恢复此次三应用开发与整合，当前范围见 [交接](docs/integration/HANDOFF.md) 和 [文件归属](docs/integration/OWNERSHIP.md)。以下为历史封存记录。独立 Agent A9/A10、合并 main、远端 CI、签名与发行仍不在本次授权内。

## 历史 · 2026-12-24 首次封存

用户批准将最新 PlayLog 与 Agent 源码整合至默认 `main`，整理目录与文档后暂停开发。**不得自动续写、触发构建、发行、签名或远端 CI；重新开发需用户明确授权。** 封存是源码检查点，不是正式发布或原生验收通过。先读 [封存交接](docs/development/FROZEN_STATUS.md) 和 [文档中心](docs/README.md)。

## 重新启动后的协作规则

1. 核对远端默认分支、PR、Tags、Release、Actions 和本地未提交修改，使用最新 main 的独立工作分支；按任务范围修改，测试、复核后合并。禁止强推、重写历史、删除历史分支或覆盖用户工作。
2. PlayLog 与 [Agent](agent/AGENTS.md) 独立开发、构建、发行；共享协议与跨端导入须共同验证，保持旧运行入口、数据库、备份和版本兼容。参阅 [目录指南](docs/development/REPOSITORY_LAYOUT.md)。
3. iOS 仍优先：五栏原生 SwiftUI / Liquid Glass、统一设计系统、一级首跳受控、二三级隐藏底栏，保护六布局八配色与可访问性。原创视觉；不能复制专有应用界面。平台、商品、账号、作品、场次与档案身份独立，缺失保留未知。
4. 只使用脱敏合成数据。不得提交凭据、Cookie、真实账号标识、真实档案、数据库、私人截图或存档。Agent 不注入游戏、不读取内存、不绕过访问权限；同步和采集必须可见可控。
5. 明确区分源码、合成测试、真实原生/设备/账号验收、构建候选和正式发行；通过前不宣称完成。发布、远端 CI、签名另需授权。保护历史标签、发行产物与用户数据。
6. 按实际结果更新对应计划、任务看板、开发日志、交接和文档入口；不要把过程堆入 README。

历史阶段及授权保存在 [协作历史](docs/archive/AGENTS_HISTORY.md)。

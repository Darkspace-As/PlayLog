# PlayLog Agent 协作规则

继承仓库根 [AGENTS.md](../AGENTS.md)。本次 Windows 候选与 Agent 专用验证已获授权。沿用 Games 的 PC 接收实现，维护独立草稿 PR。新授权范围见[交接](docs/WINDOWS_RC.md)。

开发约定

- 从实际最新 main 开始独立分支，先确认手机端、共享协议及未提交修改，通常只维护 agent/；跨端变化先协调。阅读 [PLAN](PLAN.md)、[CONTRACT](CONTRACT.md)、[DEVELOPMENT_LOG](DEVELOPMENT_LOG.md)、[ARCHIVE_SOURCES](ARCHIVE_SOURCES.md)。
- 保持原有 Python tracker 与数据库独立。仅监测已确认游戏、正常权限、默认离线，不注入进程、不绕过访问控制、不采集凭据与无关程序。
- 未知时长保留未知，平台累计与场次分开；恢复/导入先预览、校验、确认，保护原数据。用户可暂停、禁用来源、控制保留范围。
- 使用隔离合成数据测试；真实 Windows、iOS/Android、云服务与原生签名验收单独记录。未经验证不宣称完成。
- 阶段结束记录真实 SHA、测试与限制，保留历史分支与发布。

[历史协作授权](docs/AGENTS_HISTORY.md) · [封存交接](../docs/development/FROZEN_STATUS.md)

# PlayLog 多应用开发交接

2026-12-24 · **可进入原生联调，未达到最终发行验收。** 本分支包含三个独立根界面与唯一宿主。实际切换、Liquid Glass、设备升级和真实授权仍须经过原生验收。

## 提交与范围

| 分支 | 本轮已集成的模块提交 | 交接 |
|---|---|---|
| Games | 0df32e3008de18b0f1bc402517303c5872ac593f | [游戏测试](../development/GAMES_TEST_REPORT.md) · [任务](../development/TASK_BOARD.md) |
| feat/book-prototype | 0580fc149efc2e6802823f8d2878299503611f50 | [BookLog](../book/HANDOFF.md) · [就绪检查](../book/FINAL_READINESS.md) |
| feat/film-prototype | 617d1a328ac52f43d48cad091861eb627aece00a | [FilmLog](../film/HANDOFF.md) · [测试](../film/TEST_REPORT.md) |
| integration/multi-app | 2cfd7712a105d15cc65ef961b9a478fc1a66e611 | 最后运行源码，后续为交接文档。用 git rev-parse HEAD 获取当前文档版本 |
| main | d0a4bc0def087dffe858d5c376ac1def0126105a | 未更新 |

## 运行与恢复

- 从 [README](../../README.md) 的本地验证开始，完整命令和实际结果见 [测试矩阵](TEST_MATRIX.md)。先核对分支、工作树、远端 SHA 和 [合并记录](MERGE_LOG.md)。独立开发目录见 [归属](OWNERSHIP.md)。
- 应用菜单从首页和设置进入。切走保留当前进程内的视图，隐藏模块不接收交互。新窗口选择单独保存。停用不撤销账号。需撤权时到原模块设置操作。
- 游戏档案使用原路径。书籍从 V11 的 d2a036c 增量接续，BookLogSQLite 模块独立，数据库 v9 可读旧版，旧客户端不能倒读新库。影视 v5 独立，外部数据库不进入生产路径。先在测试副本验证旧档，保留原文件。禁止把来源历史或平台累计值当作新场次。
- 组合备份只打包已导出的文件，分开检查和恢复。未加密。书籍先在新档案验证，影视仅允许空库恢复。PC 档案、周目、旧备份与其他资料保留原模块入口。详见 [模块合同](MODULE_CONTRACT.md)。
- 合并冲突时先复核祖先、文件归属和合并树。不可重置其他开发成果。现有 CI、主线、标签和预发行版本不属于本次变更。Windows Agent A9/A10 不在本轮范围。

## 仍需推进

详见 [整合看板](TASK_BOARD.md)。优先在同一源码上完成 Apple SDK 编译，处理发现的类型、导航和视觉问题，核验真实授权和多设备恢复。尚未交付完整云同步、后台调度、第三方 OAuth 全自动采集、跨库事务恢复或生产 Widget。保留 MusicLog 接口，未创建音乐业务。未生成 IPA。

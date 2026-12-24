# PlayLog 多应用开发交接

2026-12-24 · 第四轮 · **可进入原生联调，未达到最终发行验收。** 本分支包含三个独立根界面与唯一宿主。实际切换、Liquid Glass、设备升级和真实授权仍须经过原生验收。

## 提交与范围

| 分支 | 本轮已集成的模块提交 | 交接 |
|---|---|---|
| Games | a049b4396e8153bf874f1f83dac56c1de46bd068 | [游戏测试](../development/GAMES_TEST_REPORT.md) · [任务](../development/TASK_BOARD.md) |
| feat/book-prototype | 30b958c25ebee275815434fc9f0348fb3ae85182 | [BookLog](../book/HANDOFF.md) · [就绪检查](../book/FINAL_READINESS.md) |
| feat/film-prototype | bcb925e60a00a76a53d5c6b2764c19b2c60be625 | [FilmLog](../film/HANDOFF.md) · [测试](../film/TEST_REPORT.md) |
| integration/multi-app | 8847f3beeed64aa6931b2e23752b610b1f58df93 | 最终被测代码，后续仅改文档，见[矩阵](TEST_MATRIX.md)。用 git rev-parse HEAD 获取当前文档版本 |
| main | d0a4bc0def087dffe858d5c376ac1def0126105a | 未更新 |

## 第四轮变化

- 宿主在“切换应用 → 自动检查”管理暂停。按窗口传入许可，应用仍需自行核验授权。选择全局暂停不清除单项选择，恢复确认遇到新版本会失效。窗口失活时增加不透明保护，真机隐私效果未验。
- 游戏本机的 Steam 和 GOG 公开资料刷新按账号调度，订单自动匹配、网页就绪自动读取也接受宿主暂停。保留主动操作与文件同步。PC 归档从全部回执核对游标，不调整 A8 协议。
- 书籍沿用 [原上传交接](../book/CODEX_HANDOFF.md)。WebDAV 新增独立的持续前台授权和强制重读，识别迟到的 200 或 304，预览与写入检查同一版本。手工导入前可核对冲突与来源。
- 影视新增 Trakt 选择性跨会话续读与 Jellyfin 个人身份复核。已写历史与续读位置分开提交。位置写入失败后重新核对，重复读取按事件去重。清除本机状态不能代替服务端撤权。
- [Linux 联合回归](../../tests/integration/check_portable.sh) 与 [双会话回归](../../tests/integration/smoke.py) 在本轮运行。三套原生方案共 153 个方法只完成清点。[第三轮交接](https://github.com/Darkspace-As/PlayLog/blob/7c4c55ee02e6a0da6eeeff0bdd795a1c1faa1b66/docs/integration/HANDOFF.md) 保留原始记录。

## 运行与恢复

- 从 [README](../../README.md) 的本地验证开始，完整命令和实际结果见 [测试矩阵](TEST_MATRIX.md)。先核对分支、工作树、远端 SHA 和 [合并记录](MERGE_LOG.md)。独立开发目录见 [归属](OWNERSHIP.md)。
- 应用菜单从首页和设置进入。切走保留当前进程内的视图，隐藏模块不接收交互。各窗口单独记忆选择。快捷指令不会自动启动 WebDAV，停用书籍后不返回摘要。停用不撤销账号。需撤权时到原模块设置操作。
- 游戏档案使用原路径。书籍从 V11 的 d2a036c 增量接续，BookLogSQLite 模块独立，数据库 v9 可读旧版，旧客户端不能倒读新库。影视 v5 独立，外部数据库不进入生产路径。先在测试副本验证旧档，保留原文件。禁止把来源历史或平台累计值当作新场次。
- 组合备份只打包已导出的文件，分开检查和恢复。未加密。书籍先在新档案验证，影视可空库恢复或预览后只增合并。先备份本机，整次合并成功后无自动撤销，单项冲突可切回另一版本。PC 档案、周目、旧备份与其他资料保留原模块入口。详见 [模块合同](MODULE_CONTRACT.md)。
- 合并冲突时先复核祖先、文件归属和合并树。不可重置其他开发成果。现有 CI、主线、标签和预发行版本不属于本次变更。Windows Agent A9/A10 不在本轮范围。

## 仍需推进

详见 [整合看板](TASK_BOARD.md)。优先在同一源码上完成 Apple SDK 编译，处理发现的类型、导航和视觉问题，核验真实授权和多设备恢复。尚未交付完整云同步、后台调度、第三方 OAuth 全自动采集、跨库事务恢复或生产 Widget。保留 MusicLog 接口，未创建音乐业务。未生成 IPA。

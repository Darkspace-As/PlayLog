# PlayLog 多应用开发交接

2026-12-24 · 第五轮 · **可进入原生联调，未达到最终发行验收。** 本分支包含三个独立根界面与唯一宿主。实际切换、Liquid Glass、设备升级和真实授权仍须经过原生验收。

## 提交与范围

| 分支 | 本轮已集成的模块提交 | 交接 |
|---|---|---|
| Games | 8c0b3416eaf9ed60815910f74c5e0f196dffea80 | [游戏测试](../development/GAMES_TEST_REPORT.md) · [任务](../development/TASK_BOARD.md) |
| feat/book-prototype | 714adac0e5b14b0eba8427aa6f347c268b42fd5f | [BookLog](../book/HANDOFF.md) · [就绪检查](../book/FINAL_READINESS.md) |
| feat/film-prototype | 301bf982479ea7ecaac10ce1d78b4d110cf19e2c | [FilmLog](../film/HANDOFF.md) · [测试](../film/TEST_REPORT.md) |
| integration/multi-app | df7452adaa468a277f8f45a01d6e74ec8fa2ac77 | 最终被测代码，后续仅改文档，见[矩阵](TEST_MATRIX.md)。用 git rev-parse HEAD 获取当前文档版本 |
| main | d0a4bc0def087dffe858d5c376ac1def0126105a | 未更新 |

## 第五轮变化

- [游戏任务](../development/TASK_BOARD.md) 的增量合并以原 v1 目录快照为输入。待接收事务新增阶段进度，已完成阶段不会在重试时覆盖后续本机删除。撤销配对使旧预览失效，可重新确认单次合并。不能保证跨存储写入与进度标记同时成功。
- [BookLog](../book/HANDOFF.md) 新增单独授权的后台读取。只读指定 HTTPS 文件，锁屏不访问，不会给原有连接自动开通。大文件切回前台手动处理。宿主只管理任务，Keychain 由模块读取。
- [FilmLog](../film/HANDOFF.md) 按 Simkl AUTH V2 设备授权的专门接口实现。只申请只读权限。自动检查默认关闭，导入须确认。暂停 FilmLog 会暂停此连接的手动读取。服务端撤销和仅移除本机分别操作。
- [宿主](MODULE_CONTRACT.md) 只注册一项系统后台刷新。手动操作和文件同步各自保留原有权限。新增启动、任务过期及状态的原生测试。三套原生方案共 162 个方法未执行。对照[第四轮交接](https://github.com/Darkspace-As/PlayLog/blob/f166092d13891dc854088f9f3d189042aeda9277/docs/integration/HANDOFF.md)查看原有能力。

## 运行与恢复

- 从 [README](../../README.md) 的本地验证开始，完整命令和实际结果见 [测试矩阵](TEST_MATRIX.md)。先核对分支、工作树、远端 SHA 和 [合并记录](MERGE_LOG.md)。独立开发目录见 [归属](OWNERSHIP.md)。
- 应用菜单从首页和设置进入。切走保留当前进程内的视图，隐藏模块不接收交互。各窗口单独记忆选择。快捷指令不会自动启动 WebDAV，停用书籍后不返回摘要。停用不撤销账号。需撤权时到原模块设置操作。
- 游戏档案使用原路径。书籍从 V11 的 d2a036c 增量接续，BookLogSQLite 模块独立，数据库 v9 可读旧版，旧客户端不能倒读新库。影视 v5 独立，外部数据库不进入生产路径。先在测试副本验证旧档，保留原文件。禁止把来源历史或平台累计值当作新场次。
- 组合备份只打包已导出的文件，分开检查和恢复。未加密。书籍先在新档案验证，影视可空库恢复或预览后只增合并。先备份本机，整次合并成功后无自动撤销，单项冲突可切回另一版本。PC 档案、周目、旧备份与其他资料保留原模块入口。详见 [模块合同](MODULE_CONTRACT.md)。
- 合并冲突时先复核祖先、文件归属和合并树。不可重置其他开发成果。现有 CI、主线、标签和预发行版本不属于本次变更。Windows Agent A9/A10 不在本轮范围。

## 仍需推进

详见 [整合看板](TASK_BOARD.md)。优先在同一源码上完成 Apple SDK 编译，处理发现的类型、导航和视觉问题，核验真实授权和多设备恢复。后台调度本轮仅覆盖已授权的 BookLog 连接，OAuth 增量预览仅覆盖 Simkl。未完成所有平台接入、双向云同步、超大影视片库拆分、跨库事务恢复或生产 Widget。保留 MusicLog 接口，未创建音乐业务。未生成 IPA。

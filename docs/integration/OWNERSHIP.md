# 文件归属

| 分支 | 负责人 | 独占目录 |
|---|---|---|
| Games | A | 既有游戏 iOS 业务、对应测试、游戏开发文档 |
| feat/book-prototype | B | ios/Modules/BookLog、docs/book |
| feat/film-prototype | C | ios/Modules/FilmLog、docs/film |
| integration/multi-app | 总控 | ios/AppShell、ios/project.yml、唯一入口与切换适配、公共测试、README、docs/integration |

总控在游戏提交后协调 Home 接线。agent、CI、历史版本不随本次变更。只从复核的 SHA 增量合并。书籍实际从 d2a036c 的 V11 上传接续，未使用早期拟定的 feat/book 分支。后续接收其他历史输入时，先比较归属与祖先，不替换目录。

# A6/A7 合成交换夹具

所有 UUID、游戏名称和日期均为合成数据。一个 Local 游戏，60 秒已完成观测场次、30 秒已知前台运行、40 秒前台状态已知；无真实账号、路径或文件内容。旧 root journal 的兼容映射单独保存为 legacy-events-preview.json，并非标准 Agent 包成员。

在 agent/ 目录下执行（将路径换成新建的空目录）：

```powershell
python examples/make_fixture.py "D:\Fixture"
cargo run --locked -- package-verify --file "D:\Fixture\PACKAGE_UUID.zip"
cargo run --locked -- sync-verify-ready --file "D:\Fixture\PACKAGE_UUID.ready.json"
```

脚本打印实际文件名，ZIP 与完成标记均不覆盖已有文件。manifest 与 records 的字节摘要和包 ID 固定；ZIP 压缩器版本可能导致 ZIP 整体摘要不同，生成的完成标记针对实际 ZIP 字节。使用 schemas/ 的 JSON Schema 做结构验证，并严格执行 CONTRACT.md 的引用、游标、文件、大小与路径检查。手机真实导入在 A8 验收。

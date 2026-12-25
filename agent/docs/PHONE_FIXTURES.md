# PlayLog Agent 0.7.1 手机交换复验

先解压外层资料包。仅在空的测试档案中使用。按组选择内部单个 ZIP 或 JSON，不要导入外层压缩包或 checksums.json。每组从空接收记录开始。无需真实账号、网络或现场游戏。测试值由临时档案生成，不能用来评估计时精度。

| 组 | 顺序和预期 |
|---|---|
| v1 | 先 v1-full 再 v1-delta。同一组先用 ZIP，再在另一份空档案中用 JSON。最终 2 款、2 场、观察 91,001 毫秒，截图与录像各 1 条，2 个采集器存档版本，无成就。 |
| v2 | 同样顺序导入 v2-full 和 v2-delta。潮汐旅程有两份独立 Steam 档案。第一份 1 → 2 项解锁，保留未知、隐藏和不完整目录标识。第二份目录完整，0 项解锁。检查来源和读取时间。 |
| 筛选与乱序 | 单独预览 v2-one-game 只含一款。另起空档案，先 v2-current 后 v2-full 和 v1-full，已读的新成就不能回退或被清除。 |
| 依赖与幂等 | 空档案先收 delta 应拒绝。完成全量及增量后重复同一增量不增加场次。只支持 v1 时用 v1 全量，遇到 v2 应拒绝。不要跨档案拼游标。 |
| 自动目录 | ready-v1 内按 ready 标记的 from_cursor 从空值开始，核对同名 ZIP、长度、摘要和游标。仅消费完成包。此组含生成的 PNG、静音 MP4 和存档样本。 |

常规 ZIP 和 JSON 组只带索引与记录，不带媒体原件。两种格式是分别导出的包。游戏资料示例为 Demo Studio，商品编号及档案标识均作测试使用。v2 手动选择，默认和自动目录继续走 v1。独立 Ludusavi 历史、本机设置、原始数据库和私人路径不随样本发送。现有 JS 接收核心回放不覆盖 iPhone 文件选择、SwiftUI、整机备份与恢复或真实云端回执。

## 重建

Windows，Python 3.10+、Node.js 和 FFmpeg。在仓库根目录用本构建的 Rust 引擎和不存在的目标目录执行。不要传入桌面外壳 EXE。

    python -X utf8 agent/scripts/phone_fixtures.py ENGINE.exe NEW_DIRECTORY --ffmpeg ffmpeg.exe

脚本使用独立临时目录，生成设备和账号标识，核对正式生产者、ready 对、截断 ZIP、缺记录和未改动的手机 JS 模块。无效文件不放入交付目录。checksums.json 中 engine 为引擎摘要，sha256 为各样本摘要。随机标识、时间和包摘要每次不同。协议见仓库 agent/CONTRACT.md 及 agent/schemas。

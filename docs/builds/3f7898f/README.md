# 2026-12-22 · main 3f7898f 测试候选

[PR #3（已合并）](https://github.com/Darkspace-As/PlayLog/pull/3) · [构建与测试](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936) · [实机验收](../../mobile/IOS_ACCEPTANCE.md)

| GitHub Actions 产物 | 内容 |
|---|---|
| [iPhone ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936/artifacts/17537077330) | iOS 17+ arm64 未签名 IPA |
| [Android ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936/artifacts/17537102191) | Android 9+ 临时 v3 签名 APK |
| [Web / 桌面 ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936/artifacts/17535872932) | Web pyz、桌面 ZIP、portable ZIP |
| [iOS 实际组件预览 ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936/artifacts/17537376528) | 合成档案的模拟器渲染结果，不含真实账号 |

六个核心作业全部成功。最终独立汇总作业两次在未分配 runner、无执行步骤时失败（具体原因未确认）。因此没有 GitHub `PlayLog-validated-preview` 总包条目；上述三个正式 CI 产物已实际取回、解压、执行 `verify_candidate.py` 并核对 5 项 SHA-256，全部 OK。使用以下文件校验三个下载 ZIP 中的五个内层包。

- [SHA256SUMS](SHA256SUMS)
- [BUILD_INFO.txt](BUILD_INFO.txt)

独立汇总 ZIP 交付给用户，其 SHA-256 为 `2a24048378f378b4c861044cfed210c8a8d8745ec5f2fdd59391483d22d8d732`。如需在本机重建总包，取上述三个 ZIP 解压入空目录，运行 `python3 verify_candidate.py <空目录> 3f7898f739911c11531bce722e8237f1cd682705 51034652936`，再在该目录运行 `sha256sum -c SHA256SUMS`。

本轮未更改 0.4 / 7 版本标识，依据候选的提交哈希区分历史 Release。无实际登录、真实签名和物理手机验收。

<div align="center">
  <img src="web/app-icon.svg" alt="PlayLog 图标" width="88" />
  <h1>PlayLog · 游迹</h1>
  <p><strong>每一场游玩，都值得被记住。</strong></p>
  <p>跨平台的个人游戏档案 · 从记录、整理到回顾与发现</p>
  <p>
    <a href="docs/builds/3f7898f/README.md"><strong>下载测试构建</strong></a>
    &nbsp;·&nbsp; <a href="MOBILE.md">手机安装</a>
    &nbsp;·&nbsp; <a href="docs/QUICK_START.md">快速开始</a>
    &nbsp;·&nbsp; <a href="NEXT_WORK_PLAN.md">开发计划</a>
  </p>
</div>

<p align="center">
  <img src="docs/images/ios-preview.jpg" alt="游迹 iOS 组件实测预览：平台入口、游戏库封面墙、列表、发现及深色接着玩" width="100%" />
  <br /><sub>iOS 模拟器组件预览 · 合成玩家档案及公开商店图片，非真实账号数据</sub>
</p>

## 你可以用游迹做什么

| 🎮 游戏库 | ⏱️ 游玩记录 | 📊 足迹与统计 |
|:---|:---|:---|
| 多平台、多账号、版本合并、收藏与待玩 | 手机快速补录；电脑自动检测游戏进程 | 日历、七天趋势、月报、年度卡 |
| **🔍 发现** | **🧩 个性化** | **🔄 同步与备份** |
| Steam 搜索、榜单、评测、价格提醒 | 六种布局、八套配色、自定义组件与 JSON 小程序 | iPhone/Android 文件互传、冲突预览、自托管服务器 |

## 下载与安装

> 新的 Build 8 正在 [PR #4](https://github.com/Darkspace-As/PlayLog/pull/4) 验证。本轮 runner 已恢复，Android 和 Chromium 验证通过；iOS Release 编译已通过，模拟器测试仍在执行；[独立 iPhoneOS Build 8](https://github.com/Darkspace-As/PlayLog/actions/workflows/ios-device-review.yml) 将生成独立设备编译预览。未完成全量验证前不合并 main。下面链接仍是已验证的 Build 7。

**最近已验证候选 · 2026-12-22 · main 3f7898f**：所有平台已构建并通过各自自动化测试，五个包已下载并逐个核对 SHA-256。[构建与完整校验记录](docs/builds/3f7898f/README.md)。GitHub Actions 下载需要有仓库访问权限。

| 平台 | 安装文件 | 说明 |
|---|---|---|
| iPhone / iPad · iOS 17+ | [iOS IPA（ZIP）](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936/artifacts/17537077330) | 未签名，需要使用自己的签名后安装 |
| Android · 9+ | [Android APK（ZIP）](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936/artifacts/17537102191) | 临时签名；升级前先导出备份 |
| Web / PWA | [Web pyz（整合 ZIP）](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936/artifacts/17535872932) | Python 3.12，浏览器访问 |
| Windows / macOS / Linux | [桌面包（整合 ZIP）](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936/artifacts/17535872932) | Python 3.12、Tk、psutil；自动记录 |
| 自托管 | [Portable（整合 ZIP）](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936/artifacts/17535872932) | Python 或 Docker Compose |

[SHA-256 校验值](docs/builds/3f7898f/SHA256SUMS) · [构建信息](docs/builds/3f7898f/BUILD_INFO.txt) · [历史预发布 Build 7](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-rc.2) · [安装与升级](MOBILE.md) · [跨设备同步](MOBILE_SYNC.md) · [实机测试清单](IOS_ACCEPTANCE.md)

> 当前是开发候选。测试通过不等于所有平台真实登录或真机验收完成；请先备份，勿用唯一档案测试。

## 平台接入

| 平台 | iOS 当前方式 | Android |
|---|---|---|
| Steam | 网页可见游戏库 / 公共玩家；服务器授权另行配置 | 本机账号、跨设备导入 |
| Epic · GOG | 各自网页读取（实验性） | 本机账号、跨设备导入 |
| PlayStation · Xbox | 玩家 ID 与公开可见资料（有限） | 本机账号、跨设备导入 |
| Nintendo Switch | 可见购买记录与手动补录 | 本机账号、跨设备导入 |

平台提供的数据范围和可见性不同，未知时长或成就不会填成零。不要求提交账号密码、Cookie 或平台令牌。[账号使用说明](IOS_ACCOUNTS.md) · [接入边界](PLATFORM_LIMITS.md)

## 快速开始

- 手机：安装并打开 → 添加账号或导入 → 从游戏库选择游戏 → 记录游玩。
- 自定义：今天 → 首页组件；我的 → 小程序。支持公开 JSON 链接和本地清单，也可自行编写。[小程序开发手册](miniapps/README.md)
- Web / 桌面：[启动、连接与自动记录命令](docs/QUICK_START.md)。

## 开发与验收

| 文档 | 用途 |
|---|---|
| [开发计划](NEXT_WORK_PLAN.md) · [开发日志](DEVELOPMENT_LOG.md) | 最新进度、优先级、提交和测试证据 |
| [实机验收](IOS_ACCEPTANCE.md) · [升级与恢复](RELEASE_CHECKLIST.md) | 本机档案、真实账号、双机与签名升级 |
| [架构](ARCHITECTURE.md) · [界面规范](UI_SPEC.md) · [AI 接手](AI_HANDOFF.md) | 维护和协作 |

```sh
python -m pip install -r requirements.txt
python verify_source.py --integration --recorder --performance
python build_release.py
```

[构建状态与产物](https://github.com/Darkspace-As/PlayLog/actions) · [版本说明](RELEASE_NOTES.md)

<sub>个人数据默认保留在自己的设备或所选私有存储。游戏封面与平台标识归各自权利人。</sub>

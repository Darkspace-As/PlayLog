<div align="center">
  <img src="web/app-icon.svg" width="96" alt="PlayLog 游迹" />
  <h1>PlayLog · 游迹</h1>
  <p><strong>你的游戏，你的回忆，你的档案。</strong></p>
  <p>一个跨平台、以个人数据为中心的游戏库与游玩记录工具。</p>
  <p><strong>iOS · Android · Web · Desktop</strong> &nbsp;|&nbsp; 0.4 / iOS Build 9 候选</p>
  <p>
    <a href="#下载与安装">下载</a> ·
    <a href="#核心体验">功能</a> ·
    <a href="docs/QUICK_START.md">快速开始</a> ·
    <a href="NEXT_WORK_PLAN.md">开发路线</a>
  </p>
</div>

<p align="center">
  <img src="docs/images/ios-preview.jpg" width="100%" alt="游迹的游戏账号、封面游戏库、商店发现与深色首页界面" />
  <br />
  <sub>早期 iPhone 模拟器预览 · 使用合成玩家档案与公开商店图片。</sub>
</p>

## iOS V4 开发进度

目前专注 iOS，其他客户端暂停新增功能。审阅分支 `fix/ios-v4-ui-foundation` 已推进至 V4-07 最终复查：共享 UI、五栏原生导航、平台读取/匹配、发现与搜索、游戏详情、真实足迹与成就、库内即时筛选及设备统计、账号导入来源及设置整理。[第三轮验证](https://github.com/Darkspace-As/PlayLog/actions/runs/51319867735) 已通过 Xcode 26.3 原生编译和 62 项单元测试，但导航测试失败及超时，故暂无 V4 IPA。V4-08 正在复测足迹崩溃、导航与独立视觉证据；同 SHA 所有门槛通过才自动生成未签名候选。真机和真实账号验收后另议正式发行。

[当前 V4 路线图](IOS_REDESIGN_PLAN.md) · [开发日志](DEVELOPMENT_LOG.md) · [任务看板](TASK_BOARD.md) · [设备验收](IOS_ACCEPTANCE.md)

## 核心体验

| 游戏库 | 游戏发现 | 游玩记录 |
| :--- | :--- | :--- |
| 封面墙、列表、多平台多账号、收藏与版本管理 | Steam 游戏检索、年份与评价筛选、游戏详情、DLC 与类似游戏 | 手机补录、桌面进程自动记录、时长与成就 |
| **足迹与回顾** | **个性化** | **数据与同步** |
| 入库日期、游玩日历、月度及年度回顾 | 首页组件、主题、布局、可导入 JSON 小程序 | 本机保存、文件互传、冲突预览、自托管服务 |

### Build 8 源码更新

- 重新组织「今天」「我的」、游戏详情和报告的二三级导航，时间编辑及分享卡采用独立弹层。
- Steam 读取增加分页与现代页面兼容；选择账号后自动保存观察到的游戏，部分读取保留旧库。
- Epic 自动尝试使用唯一精确匹配的 Steam 公共资料与封面；保留原 Epic 商品身份、时长及拥有状态。
- 游戏库增强平台版本、独立搜索、筛选、入库足迹，以及应用内 DLC 和类似游戏浏览。

以上为源码已实现的能力，真实账号的识别范围、封面覆盖率和完整数量仍需设备验收。

## 下载与安装

> **iOS Build 9 统一体验候选**。审阅提交 `5856875` 的 iOS 26.2、arm64 未签名设备包已核验。模拟器编译与 54 项单元测试通过，导航测试仍待修复；真机、真实账号与签名升级待验收。[设备 IPA 与校验文件（Actions ZIP）](https://github.com/Darkspace-As/PlayLog/actions/runs/51171377030/artifacts/17595838768) · [模拟器测试](https://github.com/Darkspace-As/PlayLog/actions/runs/51171376917)

正式产品分支为 `main`。当前公开预发行仍是 [v0.4.0-rc.2（Build 7）](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-rc.2)。开发与验收进度见 [任务看板](TASK_BOARD.md)、[统一体验审阅](https://github.com/Darkspace-As/PlayLog/pull/6) 和 [当前验证](https://github.com/Darkspace-As/PlayLog/actions/runs/51247406122)。

以下为 **历史 Build 7** 已验证候选，供需要原版本的用户使用。

| 平台 | 下载入口 | 环境与说明 |
| :--- | :--- | :--- |
| iPhone / iPad | [IPA（ZIP）](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936/artifacts/17537077330) | iOS 17+ · 未签名 |
| Android | [APK（ZIP）](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936/artifacts/17537102191) | Android 9+ · 临时签名 |
| Web / PWA | [整合包](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936/artifacts/17535872932) | Python 3.12 + 浏览器 |
| Windows / macOS / Linux | [整合包](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936/artifacts/17535872932) | Python 3.12、Tk、psutil |
| 自托管 | [整合包](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936/artifacts/17535872932) | Python 或 Docker Compose |

[历史发布](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-rc.2) · [历史候选 SHA-256 与来源](docs/builds/3f7898f/README.md) · [安装与升级](MOBILE.md) · [构建记录](https://github.com/Darkspace-As/PlayLog/actions)

> GitHub Actions 产物有保留期限。升级前请先导出备份；iOS 需要自己的签名，Android 签名不同则不能覆盖安装。

## 平台接入

| 平台 | iOS | Android |
| :--- | :--- | :--- |
| Steam | 网页可见游戏库、公共玩家 | 本机账号、跨端导入 |
| Epic / GOG | 平台网页读取（实验性） | 本机账号、跨端导入 |
| PlayStation / Xbox | 玩家 ID 与公开资料（范围有限） | 本机账号、跨端导入 |
| Nintendo Switch | 可见购买记录、手动补录 | 本机账号、跨端导入 |

平台数据范围取决于账号和网站可见性；未知时长/成就不填成零，跨平台资料不等于拥有权益。不向项目提交密码、Cookie 或令牌。详情见 [账号说明](IOS_ACCOUNTS.md) 与 [平台边界](PLATFORM_LIMITS.md)。

## 快速开始

- **手机：** 添加账号或导入 → 浏览游戏库 → 记录游玩。
- **个性化：** 今天 → 首页组件；我的 → 小程序。见 [小程序作者手册](miniapps/README.md)。
- **电脑 / Web：** 见 [快速启动](docs/QUICK_START.md)，包含本地服务器、桌面自动记录和容器部署。

## 项目文档

| 方向 | 入口 |
| :--- | :--- |
| 开发路线 | [下一阶段计划](NEXT_WORK_PLAN.md) · [开发日志](DEVELOPMENT_LOG.md) |
| 使用与数据 | [移动端安装](MOBILE.md) · [同步与备份](MOBILE_SYNC.md) |
| 测试与发布 | [iPhone 实机验收](IOS_ACCEPTANCE.md) · [发布检查](RELEASE_CHECKLIST.md) · [Actions](https://github.com/Darkspace-As/PlayLog/actions) |
| 贡献与接手 | [架构](ARCHITECTURE.md) · [界面规范](UI_SPEC.md) · [开发交接](AI_HANDOFF.md) |

<p align="center"><sub>PlayLog · 私人档案优先。游戏封面与平台标识归各自权利人。</sub></p>

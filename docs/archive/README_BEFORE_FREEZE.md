> 2026-12-24 封存前的项目首页，仅供历史追溯；其中状态不代表当前状态。

<div align="center">
  <img src="../../web/app-icon.svg" width="92" alt="PlayLog 游迹" />
  <h1>PlayLog · 游迹</h1>
  <p><strong>让每一次游玩，都成为自己的游戏档案。</strong></p>
  <p>Local-first · 跨平台游戏库与个人游玩记录</p>
  <p>
    <a href="https://github.com/Darkspace-As/PlayLog/releases"><img alt="GitHub Release" src="https://img.shields.io/github/v/release/Darkspace-As/PlayLog?include_prereleases&label=Release"></a>
    <a href="https://github.com/Darkspace-As/PlayLog/actions"><img alt="GitHub Actions" src="https://img.shields.io/badge/GitHub-Actions-24292f?logo=github"></a>
    <img alt="Local first" src="https://img.shields.io/badge/Privacy-Local%20first-2d8b6b">
  </p>
  <p>
    <a href="#下载与安装">下载</a> ·
    <a href="#两个独立项目">产品</a> ·
    <a href="../../docs/QUICK_START.md">快速开始</a> ·
    <a href="../../docs/README.md">完整文档</a>
  </p>
</div>

<p align="center">
  <img src="../../docs/images/ios-preview.jpg" width="100%" alt="PlayLog iPhone 界面预览：账号、封面游戏库、发现与首页" />
  <br />
  <sub>早期 iPhone 模拟器预览，使用合成档案与公开商店图片；不是最新 Build 的实机截图。</sub>
</p>

## 两个独立项目

| PlayLog · 游迹 | PlayLog Agent |
| :--- | :--- |
| **iOS / Android / Web** | **Windows 后台游戏记录器** |
| 游戏库、发现、账号、游玩历史、通关、相册与统计 | 计划独立采集进程、时长、截图、存档与游戏配置 |
| 用户管理自己的档案，选择导入和同步方式 | 运行于后台，不必通过特定启动器启动游戏 |
| [iOS 源码](../../ios/) · [Android 源码](../../android/) · [Web 源码](../../web/) | [独立项目目录](../../agent/) · [Agent 审阅 PR](https://github.com/Darkspace-As/PlayLog/pull/10) |

两个项目同仓库、独立开发。电脑端提供采集数据，手机端提供展示及管理；A1–A7 已有独立 Rust 采集与交换源码；A8 在 iOS 增加「我的 → 同步与备份 → PC 游戏档案」ZIP/索引 JSON、同步目录预览及按游戏分类管理。**原生 Windows EXE、iOS 编译和跨端真机仍待验收**。既有 Python 桌面记录器仍保留。

## 核心体验

| 游戏库与发现 | 个人游戏历史 | 你的档案 |
| :--- | :--- | :--- |
| 封面、背景、搜索、筛选、多平台版本 | 游玩场次、时长、通关进度、月度与年度回顾 | 本机保存、备份、跨设备文件、可选自托管 |
| 多平台、多账号、Steam 公共商品资料 | 手动补录、电脑进程记录、来源与账号区分 | 组件与主题、布局、小程序扩展 |

- **iOS 主线：** 原生 SwiftUI 五栏导航，iOS 26 使用原生 Liquid Glass；详情与管理分级导航。UI 及真实账号仍在独立验收。
- **平台数据：** 不把未知时长或成就填为零，不将游戏资料等同于拥有权益。
- **个人数据：** 默认保存在本机，导出或同步由用户选择；不向仓库提交密码、令牌、数据库、私密截图和存档。

## 下载与安装

| 平台 | 下载入口 | 状态 |
| :--- | :--- | :--- |
| iPhone / iPad | [GitHub Releases](https://github.com/Darkspace-As/PlayLog/releases) · [构建记录](https://github.com/Darkspace-As/PlayLog/actions) | iOS 17+；公开候选未签名，需要适用的签名方式 |
| Android | [GitHub Releases](https://github.com/Darkspace-As/PlayLog/releases) | Android 9+；早期测试候选临时签名 |
| Web / 自托管 / 既有桌面 | [GitHub Releases](https://github.com/Darkspace-As/PlayLog/releases) · [快速开始](../../docs/QUICK_START.md) | Python 3.12、浏览器；桌面使用 Tk / psutil |
| Windows Agent | [独立开发计划](../../agent/PLAN.md) | A1–A7 源码与 A8 iOS 对接原型，原生发行待验 |

**公开预发行：** [v0.4.0-rc.2（Build 7）](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-rc.2)。Build 9 的历史未签名候选曾核验 iOS 26.2 arm64 设备归档（审阅 SHA `5856875`），但导航测试、真机、真实账号和签名升级未完成。见 [历史设备包](https://github.com/Darkspace-As/PlayLog/actions/runs/51171377030/artifacts/17595838768) 与 [实际测试记录](https://github.com/Darkspace-As/PlayLog/actions/runs/51171376917)。

**当前 main 源码（V4）不是新发行版。** 已整合五栏原生 Liquid Glass、统一 UI、分层详情、平台读取/匹配、搜索、足迹与成就、即时筛选与设备统计。第四轮 [iOS 验证](https://github.com/Darkspace-As/PlayLog/actions/runs/51332880150) 通过 Xcode 26.3 原生编译、63 项单元测试；账号/外观/足迹/发现/游戏库等多项导航场景通过，但收缩开关、UI 自动化超时及其他界面验证仍失败，视觉步骤未完成，暂无 V4 IPA。V4-09 已针对收缩设置与模拟器超时重整控件和验证流程，尚待新 SHA 原生运行；不改变旧 Release。V4-10–13 已推进 Steam 列表读取和取消、Epic 自动资料匹配及账号页统一 UI；135 Python、30 Node 脚本已通过，原生验证及真实账号仍待验，本轮仅候选 IPA。

[V4 计划](../../docs/mobile/IOS_REDESIGN_PLAN.md) · [验收与失败记录](../../docs/mobile/IOS_ACCEPTANCE.md)

> Actions 临时产物可能过期。升级前先导出备份；不要覆盖安装不同签名的应用。详见 [移动安装](../../docs/mobile/MOBILE.md)、[实机验收](../../docs/mobile/IOS_ACCEPTANCE.md)。

## 平台接入

| 平台 | iOS 当前来源 | Android 当前来源 |
| :--- | :--- | :--- |
| Steam | 可见网页游戏库与公共玩家 | 本机档案和跨端导入 |
| Epic / GOG | 平台网页读取（实验性） | 本机档案和跨端导入 |
| PlayStation / Xbox | 玩家 ID 与公开资料（范围有限） | 本机档案和跨端导入 |
| Nintendo Switch | 可见购买记录、手动补录 | 本机档案和跨端导入 |

账号可见性与平台接口决定实际读取范围；真实账号验收尚未全部完成。[平台边界](../../docs/architecture/PLATFORM_LIMITS.md) · [账号配置](../../docs/mobile/IOS_ACCOUNTS.md)

## 仓库结构

```text
PlayLog/
├── ios/                        # 原生 iOS
├── ios-tests/                  # iOS 单元测试
├── ios-ui-tests/               # iOS 导航/UI 测试
├── android/                    # Android 应用
├── web/                        # Web/PWA 界面
├── miniapps/                   # 小程序协议与实例
├── agent/                      # 独立 Windows Agent
├── tests/
│   ├── python/                 # Python 单元、数据与接口回归
│   ├── javascript/             # JS 业务回归与性能脚本
│   └── integration/            # 独立进程、HTTP 与历史浏览器冒烟
├── docs/
│   ├── development/            # 路线、任务、日志、交接
│   ├── architecture/           # 架构、UI 和平台边界
│   ├── mobile/                 # 移动安装、账号、同步、验收
│   ├── research/               # 开源调研
│   ├── acceptance/             # 阶段验收
│   ├── archive/                # 历史 README
│   ├── builds/                 # 已核验构建信息
│   ├── releases/               # 历史发行资料
│   └── images/                 # 预览与设计素材
├── .github/workflows/          # 构建与验证工作流
├── server.py / tracker.py      # 既有兼容入口，暂保留根路径
├── verify_source.py            # 统一源码测试入口
├── build_release.py            # 既有打包入口
├── RELEASE_NOTES.md            # 打包依赖，保持根路径
├── RELEASE_CHECKLIST.md        # 打包依赖，保持根路径
├── AGENTS.md
└── README.md
```

根目录中的既有 Python 模块、Swift 契约、依赖清单、Compose、浏览器冒烟入口及发布说明暂时保留：它们与既有打包、测试和移动开发分支存在路径契约。剩余源码迁移必须先完成对应平台构建及兼容检查，不能为了整洁破坏产品入口。

## 快速开始

- **使用手机：** 添加平台账号或导入自己的数据 → 浏览游戏库 → 记录游玩与备份。参阅 [移动使用帮助](../../docs/mobile/MOBILE.md)。
- **使用既有电脑/Web 模式：** 参阅 [本地启动、桌面记录与容器部署](../../docs/QUICK_START.md)。
- **同步与恢复：** 参阅 [跨设备文件与云盘](../../docs/mobile/MOBILE_SYNC.md)。
- **小程序扩展：** 参阅 [开发者手册](../../miniapps/README.md)。

## 开发与贡献

```bash
python -m pip install -r requirements.txt
python verify_source.py
# Linux 环境中的隔离真实进程、HTTP 和性能回归：
python verify_source.py --integration --recorder --performance
```

正式产品分支为 `main`，两项工程都从最新 main 接续并提交回 main；短期审阅分支仅用于验收与合并，勿同时修改共享协议或另一项目目录。iOS 通过 [专用验证工作流](https://github.com/Darkspace-As/PlayLog/actions/workflows/ios-unified-validation.yml) 手动执行，默认测试而不生成 IPA；显式选择 build_candidate 且所有独立测试组通过才生成未签名候选。真实设备、真实账号、签名和 Release 分别验收。

| 文档 | 入口 |
| :--- | :--- |
| 当前任务 | [任务看板](../../docs/development/TASK_BOARD.md) · [下一阶段计划](../../docs/development/NEXT_WORK_PLAN.md) |
| 实际开发记录 | [开发日志](../../docs/development/DEVELOPMENT_LOG.md) · [AI 接手](../../docs/development/AI_HANDOFF.md) |
| 产品规范 | [架构](../../docs/architecture/ARCHITECTURE.md) · [UI 规范](../../docs/architecture/UI_SPEC.md) |
| 验收与发行 | [iPhone 验收](../../docs/mobile/IOS_ACCEPTANCE.md) · [发布清单](../../RELEASE_CHECKLIST.md) · [Actions](https://github.com/Darkspace-As/PlayLog/actions) |
| 全部文档 | [文档中心](../../docs/README.md) · [AI 开发约定](../../AGENTS.md) |

<p align="center"><sub>PlayLog · 个人数据优先。游戏封面、商标与平台素材归各自权利人。</sub></p>

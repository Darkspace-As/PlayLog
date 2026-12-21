<div align="center">
  <img src="web/app-icon.svg" width="84" alt="">
  <h1>PlayLog · 游迹</h1>
  <p><strong>记下玩过的每一场，找回上次停下的地方。</strong></p>
  <p>个人游戏档案 · Web / PWA · iOS · 桌面自动记录 · 可自托管</p>
  <p><a href="#start">快速开始</a> · <a href="#lab">首页与小程序</a> · <a href="miniapps/README.md">开发手册</a> · <a href="COMPONENT_PLAN.md">近期计划</a> · <a href="FUTURE_PLAN.md">长期路线</a></p>
</div>

> **0.4 源码候选** · 尚未发行。Web 已支持[自定义首页](#lab)，可从 GitHub 链接或本地文件安装小程序。[查看实测范围](FINAL_HANDOFF.md)

## 从今天，到这一年

<table>
<tr><td width="35%" align="center"><img src="Accounts.svg" width="215" alt="游戏账号选择页设计稿"><br><sub>账号页设计稿 · 非实机截图</sub></td>
<td valign="middle">

### 今天
查看记录器状态、最近游玩和近七天趋势，手动补一场。

### 发现
按地区查看 Steam 商品、价格、评价与关注动态。

### 游戏库
在封面墙和列表间切换，整理跨平台版本、收藏与个人进度。

### 足迹
按日历回看场次、笔记、游玩排行与年度报告。

### 我的
管理设备、同步和备份。六套布局、八种配色可选。

</td></tr>
</table>

**时间怎么算？** 假如电脑记录了 20:00–21:00，手机补录了 20:40–21:20，两条场次都保留，实际总时长为 **80 分钟**。平台累计时长单独展示。

<a id="start"></a>
## 快速开始

| 想做什么 | 从哪里开始 |
|---|---|
| 先试一试小程序 | [我的 → 小程序 → 我的七天](#lab)，也可启动独立工作台 |
| 在浏览器记录 | 按下方步骤启动服务，从「今天 → ＋记录」开始 |
| 电脑自动计时 | 安装 [桌面依赖](requirements.txt)，运行 `python desktop.pyw`，核对游戏映射后开始记录 |
| 使用 iPhone | [SwiftUI 源码和工程描述](ios/) 面向 iOS 17+，尚待 Xcode 与真机验证 |
| 已有旧档案 | 升级前阅读 [备份、恢复与回退](RELEASE_CHECKLIST.md)，保留未传队列和站点数据 |

### 在本机运行 Web

使用 Python 3.12，在仓库根目录打开 PowerShell 7.1+。生成并妥善保存至少 32 位随机 ASCII 密钥，在提示时输入。

~~~powershell
$env:PLAYLOG_KEY = Read-Host "PlayLog key" -MaskInput
python server.py
~~~

打开 [本机网页](http://127.0.0.1:8787)。需要同步时，在「我的 → 连接与同步」输入密钥。本机与服务器档案分开保留，合并前请核对目标。

<details>
<summary>Docker、多设备与数据保护</summary>

也可以在本地 .env 设置 PLAYLOG_KEY 并执行 `docker compose up -d`。容器与直接启动默认使用不同数据库，选择一种方式即可。跨设备访问使用 HTTPS 反向代理，避免将开发端口直接暴露到公网。设备优先用可撤销的独立连接码。

个人 JSON、场次导出和服务器完整备份覆盖范围不同。浏览器保留本地数据和待传记录，清除站点数据可能丢失未上传内容。不要将密钥、数据库、备份或本机游戏路径提交到仓库。

</details>

<details>
<summary>平台接入范围</summary>

Steam 账号同步依赖服务端配置。Epic / GOG 网页读取仍属实验性，Amazon 通过 Heroic 本机桥接。Xbox / PSN 未提供直接账号授权。详见 [平台能力与限制](PLATFORM_LIMITS.md)。

</details>

<a id="lab"></a>
## 让首页由你决定

**Web / PWA · 今天 → 编辑首页**　调整下方五个内置组件，查看预览后保存。设置按当前浏览器和档案分别保存，换设备不会同步。

| 想做什么 | 操作 |
|---|---|
| 只看七天趋势 | 隐藏今日时长、记录器、最近游玩和报告入口。隐藏会保留位置和大小 |
| 把最近游玩放在最前 | 点击置顶，或拖动标题。改成小卡后展示最近 3 场，宽卡展示 6 场 |
| 找回移除的组件 | 撤销上一次移除，或从组件库重新添加。移除不会删除游玩记录 |
| 从头整理 | 恢复默认后预览，点击保存才生效。取消会放弃整次编辑 |

窄屏按顺序单列展示，宽屏小卡可以并排。记录器需要连接服务，时长与趋势在有游玩记录后显示。即使全部隐藏，也能补录和重新编辑。

### 我的七天 · Web 内置小程序

打开 **我的 → 小程序 → 我的七天**，点击「启用」，阅读权限说明后选择「允许读取七天汇总」。详情展示近七天游玩分钟和活跃天数。点击「固定到首页」即可在「今天」查看，也可以只在详情使用。

| 操作 | 首页位置 | 七天汇总权限 |
|---|---|---|
| 隐藏 / 移除卡片 | 保留位置 / 移出首页 | 不变，详情仍可用 |
| 停用 | 保留位置，暂停展示 | 保留授权，停止读取 |
| 撤销授权 | 保留位置，暂停展示 | 再次允许后才恢复 |

设置按浏览器和档案分别保存，不通过服务器同步。

### 安装自己的小程序

打开 **我的 → 小程序 → 导入小程序**，任选一种来源。

| 来源 | 操作 |
|---|---|
| 公开 GitHub 仓库 | 打开具体的 JSON 文件，复制文件页或 Raw 链接，粘贴后点「从链接预览」 |
| 本地文件或私有仓库 | 下载原始 JSON，点「选择清单」。不用提供 GitHub 令牌 |
| 自己制作 | Web 点「下载示例 JSON」，或保存 [footprint.json](miniapps/examples/footprint.json)，修改 ID、名称和标签 |

核对来源、版本和指标，点「确认安装」→「启用」→「允许读取」→「固定到首页」。预览用示例数据。更新时保留 ID、提高 version 并重新导入，增加指标需要重新授权。卸载只移除当前档案的对应卡片、清单与授权。

Web v29 接受 API 1 的 UTF-8 JSON，最多 8192 字节，支持近七天总分钟数与活跃天数。待玩计数仅供工作台演示。iOS 原生入口已写入源码，尚待编译和真机验收。[查看 GitHub 分发和开发手册](miniapps/README.md)

**小程序工作台 · 独立演示**　使用虚构数据编辑卡片。打开清单、修改标题和指标、预览布局，最后下载自己的 JSON 文件。

| 我的七天 | 待玩清单 | 布局操作 |
|:---:|:---:|:---|
| **285 分钟** | **12 款** | 添加 · 隐藏 · 显示 |
| 近七天活跃 4 天 | 已标为待玩 | 上移 · 下移 · 移除 · 重置 |

~~~sh
python -m http.server 8765 --bind 127.0.0.1 --directory miniapps
~~~

访问 [本地工作台](http://127.0.0.1:8765/)，试着把「我的七天」改成「周末回顾」，再切换「全部为零」和「数据缺失」。刷新后布局重置，保留作品请先下载 JSON。

[从零做第一张卡片](miniapps/README.md) · [七天示例](miniapps/examples/week.json) · [待玩示例](miniapps/examples/backlog.json) · [正式接入计划](COMPONENT_PLAN.md)

## 记录如何流转

~~~mermaid
flowchart LR
  A[电脑自动记录] --> Q[桌面待传队列]
  B[Web 和 iOS 补录] --> L[本机档案]
  B --> W[已连接档案的待传队列]
  Q --> S[个人同步服务]
  W --> S
  S --> D[(SQLite 历史)]
  D --> R[已验证的增量记录]
  R --> V[游戏库 · 足迹 · 报告]
  L --> V
~~~

独立工作台目前只读取示例指标。Web 内置「我的七天」由客户端提供经过授权的汇总值，小程序无需接触密钥或原始场次。

## 开发与验收

~~~sh
python -m pip install -r requirements.txt
python verify_source.py
node miniapps/check.js miniapps/examples/week.json miniapps/examples/backlog.json
~~~

| 入口 | 内容 |
|---|---|
| [组件与小程序计划](COMPONENT_PLAN.md) · [开发手册](miniapps/README.md) | 首页定制、权限、示例、测试与接入顺序 |
| [产品路线](FUTURE_PLAN.md) · [开源对照](OPEN_SOURCE_RESEARCH.md) | 用户任务、取舍和长期方向 |
| [架构](ARCHITECTURE.md) · [UI 规范](UI_SPEC.md) | 数据契约、页面与跨端约定 |
| [发布检查](RELEASE_CHECKLIST.md) · [验收与回退](FINAL_HANDOFF.md) | 已验证范围、真实设备门槛和恢复步骤 |
| [开发日志](DEVELOPMENT_LOG.md) · [AI 交接](AI_HANDOFF.md) | 最新变更和下一步 |
| [原 README 完整归档](README_HISTORY.md) | 历次说明、平台配置、命令行和功能沿革，旧状态以最新交接为准 |

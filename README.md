<div align="center">
  <img src="web/app-icon.svg" alt="" width="92">
  <h1>PlayLog · 游迹</h1>
  <p><strong>上次玩到哪儿了？今晚接着玩什么？</strong></p>
  <p>把散落在不同平台的游戏、场次和进度，收进一份自己的游玩档案。</p>
  <p><a href="#start">快速开始</a> · <a href="#home">定制首页</a> · <a href="#lab">安装小程序</a> · <a href="miniapps/README.md">开发手册</a> · <a href="RELEASE_NOTES.md">版本说明</a></p>
</div>

## iOS 三项 P0 · 开发分支

本次改动在 [审阅分支](https://github.com/Darkspace-As/PlayLog/tree/fix/ios-build7-feedback)，尚未包含在下面的下载包中。 三项 P0 源码和自动化回归已完成，并继续实现跨设备恢复及 Android 选库。[iOS 42+5](https://github.com/Darkspace-As/PlayLog/actions/runs/51029116227) · [六平台/浏览器](https://github.com/Darkspace-As/PlayLog/actions/runs/51028829464) · [Android 模拟器](https://github.com/Darkspace-As/PlayLog/actions/runs/51028392796)。真实账号、设备和签名升级尚待验收。

| 想做什么 | 在哪里操作 |
|---|---|
| 快速记录一场 | 今天 → 加号 → 从游戏库选择或搜索。已有游玩记录时也可横滑「接着玩」 |
| 确认多平台数据 | 我的 → 游戏账号 → 对应玩家 → 核对入库。已有游戏可以只更新封面 |
| 调整首页 | 今天 → 左上角首页组件。支持显隐和拖动排序，每个档案单独保存 |
| 查看本周统计 | 我的 → 小程序 → 我的七天，安装后启用、授权并固定到首页 |
| 恢复中断的同步 | iPhone 跨设备同步 → 重新核对恢复；Android 在原目录中读取上一次写入状态 |
| Android 选择游戏 | 快速记录 → 从游戏库选择。搜索后保留所选平台、账号与商品 ID |

[五张 iOS 组件预览（测试数据，ZIP）](https://github.com/Darkspace-As/PlayLog/actions/runs/50995617074/artifacts/17521405353) · [开发计划](NEXT_WORK_PLAN.md) · [更新日志](DEVELOPMENT_LOG.md) · [账号与图片](IOS_ACCOUNTS.md) · [实机验收](IOS_ACCEPTANCE.md)

## 游迹 0.4 · 构建 7 · [预发布 v0.4.0-rc.2](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-rc.2)

| 平台 | 文件 | 使用前 |
|---|---|---|
| iPhone · iOS 17+ | [未签名 IPA](https://github.com/Darkspace-As/PlayLog/releases/download/v0.4.0-rc.2/PlayLog-iOS-unsigned.ipa) | 需要自行签名，升级保持原签名身份与应用标识 |
| Android · 9+ | [测试 APK](https://github.com/Darkspace-As/PlayLog/releases/download/v0.4.0-rc.2/PlayLog-Android-preview.apk) | 使用临时签名，先导出核对备份，无法覆盖时保留旧应用 |
| Web、桌面、自托管 | [全部下载与校验值](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-rc.2) | 需要 Python 3.12，先备份数据库与待传记录 |

账号核对页将本次读取与历史保留分开。Steam 自动更新只处理本次实际读取的已选、已入库项目。Android 在确认时使用刚才预览的合并结果。iPhone 检查目录文件改动，遇到外部改写先停止替换。真实账号和双机网盘验收仍在进行。

[安装说明](MOBILE.md) · [账号使用](IOS_ACCOUNTS.md) · [跨设备同步](MOBILE_SYNC.md) · [实机验收](IOS_ACCEPTANCE.md) · [版本说明](RELEASE_NOTES.md)

<table>
<tr><td width="33%" align="center"><img src="Accounts.svg" width="210" alt="游迹游戏账号选择界面设计稿"><br><sub>账号页设计稿</sub></td>
<td valign="top">
<h3>从一场游戏到一整年</h3>
<p><b>今天</b>　继续上次的游戏，确认起止时间，或用电脑记录器自动计时。</p>
<p><b>游戏库</b>　合并跨平台版本，整理收藏、待玩清单和不同周目的目标。</p>
<p><b>足迹</b>　按日期找回旧记录，查看月度高峰，导出默认隐藏游戏名的年度卡。</p>
<p><b>发现</b>　关注 Steam 地区报价、降价与发售提醒，查看数据更新时间。</p>
<p><b>我的</b>　选择六种布局和八种配色，管理同步、设备授权、备份和小程序。</p>
</td></tr>
</table>

<a id="start"></a>
## 快速开始

| 想做什么 | 选择哪个包 | 需要什么 |
|---|---|---|
| 用浏览器记录 | PlayLog-0.4.0-rc.2-web.pyz | Python 3.12 |
| 让电脑自动计时 | PlayLog-0.4.0-rc.2-desktop.zip | Python 3.12、Tk、psutil |
| 自托管、备份和迁移 | PlayLog-0.4.0-rc.2-portable.zip | Python 3.12 或 Docker Compose |
| 开发 iPhone 客户端 | [ios/](ios/) | macOS、Xcode、XcodeGen，目标 iOS 17+ |

### 启动 Web

从源码或解压后的整合包运行。密钥请使用自己保存的随机 ASCII 字符串，建议至少 32 位。不要将密钥写入仓库。

**PowerShell 7.1+**

~~~powershell
$env:PLAYLOG_KEY = Read-Host "PlayLog key" -MaskInput
python server.py
~~~

**macOS / Linux · Bash**

~~~bash
read -rs -p 'PlayLog key: ' PLAYLOG_KEY
export PLAYLOG_KEY
python3 server.py
~~~

使用单文件包时，把命令中的 server.py 换成 PlayLog-0.4.0-rc.2-web.pyz。每次在同一可写目录运行，以便打开原来的数据库。

1. 打开 [本机游迹](http://127.0.0.1:8787)，点「今天 → ＋记录」，保存第一场游玩。
2. 需要跨设备同步时，在「我的 → 连接与同步」确认服务器和密钥。本机档案与服务器档案分别保留。
3. 使用 Docker 时在本地配置 PLAYLOG_KEY 后运行 docker compose up -d。容器与直接运行默认使用不同的数据位置。跨设备访问建议通过 HTTPS 反向代理，设备优先使用可撤销的连接码。

<details>
<summary><strong>电脑记录器与平台接入</strong></summary>

在解压后的桌面包或仓库根目录运行以下命令。

~~~sh
python -m pip install -r requirements.txt
python desktop.pyw
~~~

先核对游戏映射，再开始自动记录。平台累计时长与实际场次分别显示。统计会合并重叠时段，避免同时运行的游戏重复计时。

Steam 使用官方登录。Epic、GOG 的网页读取仍处于试验期。Amazon 使用电脑上的 Heroic 桥接。Xbox 和 PSN 暂无直接授权。平台没有提供的数据会显示为未知。

</details>

<a id="home"></a>
## 把常用功能放到首页

在「今天 → 编辑首页」选择组件，拖动标题或用按钮排序，查看预览后保存。窄屏自动单列，宽屏的小卡可以并排。恢复默认也可以先预览再取消。

| 默认组件 | 可选组件 | 使用场景 |
|---|---|---|
| 今日时长 | 继续上一次 | 补录前确认时间，多账号重新填写 |
| 记录器 | 接下来玩 | 从未玩、待玩收藏夹和普通收藏中挑选 |
| 七天趋势 | 那年今天 | 回看历年同日，按需显示游戏名 |
| 最近游玩 | 月度回顾 | 找到最活跃的一天 |
| 报告入口 | 价格与发售 | 查看最近读取的地区价格和发售倒计时 |

**隐藏**保留位置和尺寸，**移除**只移走入口。导出的布局只含内置组件 ID、顺序、尺寸和显隐，不含私人记录或小程序授权。

<a id="lab"></a>
## 小程序与自定义指标

打开「我的 → 小程序」。可直接启用内置「我的七天」，也可导入自己的 API 1 清单。

| 来源 | 操作 |
|---|---|
| 公开 GitHub 仓库 | 复制具体 JSON 文件页或 Raw 链接，点「从链接预览」 |
| 私有仓库或本地文件 | 下载原始 JSON 后点「选择清单」。请勿粘贴 GitHub 令牌 |
| 从头制作 | 下载 [七天足迹](miniapps/examples/footprint.json)，改写 ID、名称和标签 |

核对来源、版本和权限后，依次选择「确认安装 → 启用 → 允许读取 → 固定到首页」。预览只使用示例值。更新保留 ID、提高 version 后重新导入，增加权限须重新授权。

| 近七天游玩 | 活跃日 | 接下来玩 |
|:---:|:---:|:---:|
| **285 分钟** | **4 天** | **12 款** |
| week.minutes | week.activeDays | library.backlog |

上表为[三指标示例](miniapps/examples/dashboard.json)的演示值。真实待玩只统计明确标记「未玩」或加入「待玩」收藏夹的作品，跨平台合并后只计一款。

清单最多 8192 字节，只能声明受支持的指标。自制清单不能执行脚本、联网或写入档案。详见[作者手册](miniapps/README.md)。

<details>
<summary><strong>启动独立开发工作台</strong></summary>

~~~sh
python -m http.server 8765 --bind 127.0.0.1 --directory miniapps
~~~

打开 [本地工作台](http://127.0.0.1:8765/)，检查正常、零值和缺失数据的表现。作品请下载保存。工作台不读取真实档案。

</details>

## 数据、隐私与升级

- **本机偏好**　布局、小程序、补录模板和周目按设备与档案保存，不随服务器档案迁移。
- **同步与冲突**　断网时保留待传记录。遇到冲突，在「我的 → 高级设置」核对本页收到的服务器快照。档案或历史改变后先暂停同步。
- **分享**　年度卡在本机生成。默认只含数字和月份图，显示游戏名需要主动勾选。检查预览后再下载 PNG 或 SVG。
- **升级**　先备份数据库、配置和待传数据，验证恢复后整体替换程序。不要清除浏览器站点数据。个人档案导出不能替代完整备份。[升级与恢复指南](RELEASE_CHECKLIST.md)

## 构建与验证

~~~sh
python -m pip install -r requirements.txt
python verify_source.py --integration --performance
python build_release.py
~~~

构建器只收录指定文件，启动打包后的 Web 服务校验资源，并检查桌面模块。生成的包和 SHA256SUMS 位于 dist/。构建检查需要本机 8787 端口空闲。

| 开发入口 | 内容 |
|---|---|
| [版本说明](RELEASE_NOTES.md) · [验收记录](M7_ACCEPTANCE.md) | 安装范围、实测结果及尚待验证的项目 |
| [架构](ARCHITECTURE.md) · [界面规范](UI_SPEC.md) | 客户端、数据边界与交互约定 |
| [组件计划](COMPONENT_PLAN.md) · [长期路线](FUTURE_PLAN.md) | 阶段目标与后续探索 |
| [接手说明](AI_HANDOFF.md) · [开发日志](DEVELOPMENT_LOG.md) | 当前状态和修改历史 |
| [历史 README](README_HISTORY.md) · [开源调研](OPEN_SOURCE_RESEARCH.md) | 早期用法与设计依据 |

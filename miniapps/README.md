# 游迹小程序开发手册 · 工作台、Web 与 iOS API 1

[返回项目](../README.md) · [正式接入与任务清单](../docs/development/COMPONENT_PLAN.md) · [示例目录](examples)

这里的“小程序”指游迹里的轻量工具。第一版让作者用 JSON 选择汇总指标，由工作台负责布局和展示。适合制作周报、待玩计数、个人游戏仪表卡。暂不支持执行作者脚本、联网、后台任务、跳转或写入档案。无需微信开发者账号。

**当前边界**　Web 候选壳 v34 和 iOS 支持声明式清单。iOS Build 9 已编译，单元与导航实测按相应源码提交记录。工作台使用虚构数据，桌面暂未接入。

测试示例和权限时，在仓库根目录运行 `node tests/javascript/miniapps.test.js`、`node tests/javascript/web-miniapps.test.js`。iOS 的 Swift 契约和引导流程随统一验证运行。声明式宿主只呈现允许的组件，并按安装实例获取用户同意。面向 App Store 的其他下载或扩展能力先按 [Apple 审核指南 2.5.2 与 4.7](https://developer.apple.com/app-store/review/guidelines/) 评估。

## 1 · 五分钟做出第一张卡片

1. 用 Python 3 启动隔离的静态目录。无需安装 npm 包或启动 PlayLog 同步服务。

   ~~~sh
   python -m http.server 8765 --bind 127.0.0.1 --directory miniapps
   ~~~

2. 打开 [工作台](http://127.0.0.1:8765/)。将下面的完整清单粘贴进编辑区，或打开 [footprint.json](examples/footprint.json)。
3. 点击「校验并预览」。默认数据应显示 **4 天** 和 **285 分钟**。试着交换两项顺序或修改标签。
4. 隐藏后再次显示，确认原顺序保留。移除再添加时排在末尾。点击「恢复示例布局」只重置排序和显隐。编辑器始终对应自定义位置，另有一个固定示例供布局对照。
5. 切换零值和缺失值。确认前者显示 0，后者显示“暂无数据”。点「下载 JSON」，刷新后重新打开下载文件核对。关闭服务按 Ctrl+C。

~~~json
{
  "api": 1,
  "id": "mygames.weekend",
  "name": "七天足迹",
  "version": 1,
  "cards": [
    {"label": "近七天活跃", "metric": "week.activeDays"},
    {"label": "近七天时长", "metric": "week.minutes"}
  ]
}
~~~

“七天足迹”是展示名称，当前只提供滚动七天指标，改名不会改变统计范围。工作台只预览一个自定义清单，加载第二份会替换该位置。选择文件会替换编辑区，先下载未保存内容。列表内置的待玩示例与自定义预览相互独立。

### 使用 GitHub 分发

1. 从 [footprint.json](examples/footprint.json) 开始，改成自己的 ID。把清单文件提交到你愿意公开的仓库，例如 tools/footprint.json。只发布清单，不上传档案、凭据或私人备份。
2. 在 GitHub 打开该文件，复制文件页或 Raw 链接。下面两行是格式示例，需替换为自己的仓库、分支和路径。

   ~~~text
   https://github.com/OWNER/REPO/blob/main/tools/footprint.json
   https://raw.githubusercontent.com/OWNER/REPO/main/tools/footprint.json
   ~~~

3. 在「我的 → 小程序」粘贴后点「从链接预览」。若要固定版本，把 main 换成对应提交的 SHA。分支链接可变，重新导入时请检查版本、来源和新增指标。ID 不能证明作者身份。
4. 链接只在用户点击时读取，不自动订阅。公开链接导入会从设备访问 GitHub。私有仓库或离线使用请提前下载原始 JSON，再点文件选择。不要粘贴含令牌的链接。仓库首页、目录、短链接、需要跳转或登录的地址不支持。
5. 若 Web 报网络错误，检查文件是否公开、路径是否正确和站点是否整体更新到 v30。反向代理如额外设置 CSP，应在 connect-src 中保留本站并允许 https://raw.githubusercontent.com。无法直连时可改用文件。

### 安装、发布更新和卸载

1. 在 Web「我的 → 小程序」下载示例，或使用上面的清单。换成自己的 ID，如 studio.week，再用「选择清单」打开 UTF-8 JSON。builtin 前缀由宿主保留。
2. 校对文件名、ID、版本和指标，预览显示的是示例值。点取消不会写入。确认安装后默认关闭，启用后另点「允许读取」。只会展示已声明的汇总，清单不能读取账号、标题、笔记或原始场次。
3. 点「固定到首页」。用「今天 → 编辑首页」调整顺序、尺寸和显隐。移除卡片后仍能在工具列表打开。撤权后不再显示数值，停用会保留授权和位置。
4. 验证更新时，先用 version 1 仅声明 week.activeDays，安装并授权，再加入 week.minutes，把 version 改为 2。重新选择文件，核对新增权限，确认更新后应提示重新授权。相同或更低版本会被拒绝。修复已发布版本时继续递增 version。更换 ID 会作为另一项安装。
5. 卸载前核对提示中的首页位置。取消会保留原设置。确认清除本档案中该工具的清单、启用状态、授权与卡片，不删除其他工具或场次。文件由作者或用户自行保管，换设备需重新安装。

没有远程市场或作者签名验证。不要用 ID 判断来源。Web v30 支持 library.backlog，旧版宿主需先升级。安装时出错请保留旧文件，检查剩余空间和当前档案。卸载中断后检查工具列表与首页位置，避免清空站点数据。

## 2 · 清单契约

保存为 UTF-8 JSON，一个文件一个对象，最多 8192 字节。字段全部必填，禁止额外字段。使用英文双引号，避免重复键、注释和尾逗号。

| 字段 | 类型与限制 | 使用建议 |
|---|---|---|
| api | 数字 1 | 工作台支持的协议代次 |
| id | 两段小写标识，如 mygames.weekend | 每段 1–24 字符，小写字母开头，后续可用小写字母、数字和短横线，两段用一个点分开。发布后保持稳定 |
| name | 1–24 个 Unicode 码点 | 名称不可有首尾空白、尖括号、控制字符或方向覆盖符 |
| version | 正的 JavaScript 安全整数 | 作者每次更新递增，当前校验器不记录历史 |
| cards | 1–3 个对象，指标不可重复 | 数组顺序就是显示顺序。当前只有三个指标，因此最多可用三项 |
| cards[].label | 同 name | 简短说明范围，单位由工作台补充 |
| cards[].metric | 下表枚举之一 | 填字段名，不写公式、URL 或 HTML |

| 指标 | 约定口径 | 有记录 | 全部为零 | 数据缺失 |
|---|---|---:|---:|---|
| week.minutes | 今天及前六个本地自然日，实际场次覆盖秒数合并去重后向下取整为分钟 | 285 分钟 | 0 分钟 | 暂无数据 |
| week.activeDays | 同一范围内实际时长大于零的自然日数，0–7 | 4 天 | 0 天 | 暂无数据 |
| library.backlog | 明确标记待玩的作品数，不能用未游玩数替代 | 12 款 | 0 款 | 暂无数据 |

工作台直接提供固定快照，不计算或请求真实档案。真实待玩按作品分组，任一版本明确标记「未玩」或加入「待玩」收藏夹即计一款。普通收藏、未记录时长和是否安装都不会单独增加计数。单位固定，负数、小数、超范围活跃天数和缺值按未知处理。

## 3 · 本地校验与提交

使用支持 TextEncoder 和 Object.hasOwn 的 Node，当前验证环境为 Node 24。

~~~sh
node miniapps/check.js miniapps/examples/*.json
node tests/javascript/miniapps.test.js
~~~

验证自己的文件时替换路径。多个路径一起校验可发现重复 ID，出错时进程返回非零。命令行会打印样例名称和模拟值，清单中勿填私人内容。手动打开文件与命令行共用 [core.js](core.js) 的校验、展示函数。

| 表现 | 排查办法 |
|---|---|
| 未应用，旧预览仍显示 | 检查编辑区提示、JSON 语法、大小及字段拼写。修复后再次点预览 |
| 校验成功但卡片没出现 | 在管理组件中重新添加或显示自定义组件 |
| 提示未知指标 | 仅能使用表中三个指标。新指标需在宿主单独评审和开发 |
| 刷新后恢复原样 | 布局仅保存在当前页面内存。下载仅包含清单，不含布局、权限和数据 |
| 不能下载 | 先通过校验，再检查浏览器的下载设置。也可手动复制 JSON 到本地文件 |

## 4 · 开发者如何扩展

- **增加一种组合**。复制示例，改 id、name、version 和 cards，放入 examples/，运行批量校验。同步说明计算范围、缺失值和示例输出。不要修改宿主代码来绕过清单限制。
- **需要全新指标**。提交用途、最小必要数据、统计口径、刷新条件、空值语义、隐私风险和三个边界样例。先为 core.js 指标表、view、preview.js 的三套模拟数据和根目录 miniapps.test.js 增加测试，再更新本表。生产指标还需经过 [接入门槛](../docs/development/COMPONENT_PLAN.md)。
- **需要自定义交互**。在提案中画出操作前后状态、失败和撤销路径。当前协议不会加载脚本，也不支持在清单中定义按钮事件。未来优先评估由宿主实现的固定动作。
- **提交前**。检查 320px、宽屏、长中文、键盘焦点、全部隐藏、排序边界、错误输入后旧卡保留、下载再导入。PR 附清单、无隐私的预览图、命令结果、未验证项和撤回方式。当前没有自动商店发布或自动安装步骤。

## 5 · 维护者参考

| 文件 | 责任 |
|---|---|
| [core.js](core.js) | parse 校验 JSON，view 将汇总值转为纯文本，edit 返回新布局 |
| [index.html](index.html) · [preview.js](preview.js) | 界面、模拟快照、导入导出、焦点与布局操作 |
| [check.js](check.js) | 本地文件批量校验及预览输出 |
| [miniapps.test.js](../tests/javascript/miniapps.test.js) | 规则、重复 ID、布局和最小 DOM 交互夹具 |

Web 已支持本地安装和版本检查。修改 core.js 后同步复制到 web/manifest-api.js，按 AGENTS.md 切换 Web 壳代次，并运行 node tests/javascript/web-local-tools.test.js。不要把工作台挂在含私人数据的服务目录中，开发期间只用本地独立端口。

## 对照内置实现 · M4

1. 在工作台打开 examples/week.json，核对 week.minutes 与 week.activeDays。示例 ID demo.week 与宿主保留 ID builtin.myWeek 独立，不要通过改名尝试安装。
2. Web 进入「我的 → 小程序 → 我的七天」，启用并授权。以两个跨午夜相交的场次做对照，第一场从 23:59 到 00:01，第二场从 00:00 到 00:02。若七天内仅有这两场，预期共 3 分钟、2 个活跃日。
3. 阅读 [宿主实现](../web/miniapps.js) 中的 miniMetrics 与 renderMini。宿主负责合并时间区间与校验权限，展示层只消费两个数字。作者只需声明受支持的指标和标签。
4. 从仓库根目录运行 node tests/javascript/web-miniapps.test.js 验证内置工具。自制清单仍使用 node miniapps/check.js 文件路径 校验，两套测试覆盖不同范围。

## 跨端回归 · M6

[共享样例](contract.json) 覆盖地址规范化、合法与非法清单、纽约夏令时的 23/25 小时自然日、跨午夜合并。仓库根目录运行 node tests/javascript/web-local-tools.test.js，具备 Swift 工具链时运行 python verify_source.py --swift-contract。浏览器执行 python verify_source.py --browser，链接测试拦截示例响应。真实 GitHub 网络、iOS 文件提供器、切档和读屏还需人工验收。

## M7 · 增加待玩指标

尝试 [dashboard.json](examples/dashboard.json) 的三个指标，或只安装 [backlog.json](examples/backlog.json)。只申请待玩计数时不会为该卡计算近七天时长。已授权周报增加待玩指标时，保留原 ID 并提高版本，更新后需再次允许。作者只能获得总数，无法读取游戏清单。远端档案缺少个人资料快照时展示暂无数据。

可复现样例：将同一作品两个平台版本分别设为未玩和待玩，合并后应显示 1 款。另一款只设为普通收藏，计数仍为 1。再为它加上待玩标签，计数变为 2。执行 node tests/javascript/web-recaps.test.js 检查分组、隐私和授权。

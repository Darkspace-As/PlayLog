# 整合记录

2026-12-24。首次读取 23 个远端分支、226 个可达提交。BookLog 随后上传至 feat/book-prototype，远端共 24 个分支。14 个 PR 已合并，没有开放 PR。3 个标签与对应预发行版本保持原状。初始 main 为 d0a4bc0def087dffe858d5c376ac1def0126105a，整合起点为 17c6eaa2786b09fcf62d55198266b401e663dd28。另有历史克隆，7 个工作树检查时均无修改，未在其上切换或更新分支。

Games 继承 work/ios-recovery。feat/agent-a1 已在 main 历史中。ci/runner-diagnostic 的独立诊断提交不在产品范围。游戏、影视、书籍首次合并基点依次为 d0a4bc0、3529fbe、17c6eaa。既有标签 v0.4.0-rc.1、v0.4.0-rc.2、v0.4.0-mobile.1 未更新。

每批重新 fetch，验证 origin/对应分支 是待合并 SHA 的祖先，审计从 merge-base 起的文件归属，再用 git merge-tree --write-tree 预检。按准确 SHA 普通 --no-ff 合并，提交前核对暂存树等于预检树。用户授权直接整合，未创建新 PR、未向 main 合并。提交信息含 [skip ci]，另核对实际工作流 push 分支过滤器均未匹配四个目标分支。未改工作流。

| 内容 | 输入或依据 | 整合提交 |
|---|---|---|
| 注册中心与合同 | 17c6eaa | 663a19e09f001c22f4b0e5a4c9026f57d798c628 |
| 切换器、恢复与测试 | 663a19e | 5e95610c20cd9b504b1769cb91762b4661406a42 |
| 游戏首次接入 | d8fd8c2eca28caf3576b85957c646d4706f5d9ce | e2cbd2eafe355db7175a60b3dbb66d96077aa2ae |
| 影视首次接入 | 4b2fe2373ff35678e137bcf4fb290ad391803e79 | 5ac2099b031f91f72349e6e9ed3bbeeff18adbb1 |
| 书籍首次接入 | 03652af7c5edd0bc171e0a5fe7bfb8308ecbb578 | 67de5c43ff71ab1bea8cb3fc891fd7b03fb51bd3 |
| 唯一宿主、工程、联编及 UI 测试 | 三个实际根 | 083e3302f5c489cf470172db4e0bdd833dc89f81 |
| 游戏、影视、书籍功能增量 | ffdf4f0、9a10f3f、b167400 | 9b626a9、4294a83、0a7cb38 |
| 组合备份 | 独立导出格式 | 645080a876d7342f1900b5720fe7401bca15cb52 |
| 游戏分组防护、书籍位置与月报、影视交接 | 0df32e3、4c73f39、b7c19fb | 934325e、6e209cd、a9ec7b4 |
| 书籍 V12、影视多页预览 | ebb66e1、617d1a3 | cba5e7b、d727610 |
| 备份头检查与窗口隔离 | d727610 | ba0db4a、d437e20 |
| Open Library 与书籍最终交接 | 8702e8c806b8ca5765238ac595a333929188a2d2、0580fc149efc2e6802823f8d2878299503611f50 | 2cfd771、7aa1e05 |

完整模块提交见 [当前交接](HANDOFF.md)。2cfd771 是第一轮整合回归的运行源码提交，7aa1e05 只合入书籍文档。未创建产品分支以外的新远端引用。

## 审查发现

两包均声明 CSQLite，已将书籍绑定改为 BookLogSQLite。以 1708801 与 4b2fe23 联编，实际观察到 ReedenStore 拒绝 FilmLog 备份时仍改变其字节。03652af 在启用 WAL 前做只读归属预检，写连接重验。重跑验证同名合成数据并发写入、双向错库打开与恢复均被安全处理、快照字节不变，各自恢复后的标识和账号隔离正确。

## 第二轮合并与宿主开发

起点 fd19b229ba555eaf42434bd0696c1fc4db0fcb64。本轮沿用原分支和 worktree。分批取回远端，对照祖先、目录与预期合并树。合并前已审查模块变更，宿主未暂存的独立修改与输入文件无交集。没有以目录替换历史成果。

| 输入或工作 | 整合提交 |
|---|---|
| feat/book-prototype · ea945c97ebafe2c9961cd1df9b42025263162063 | 963215658ec04e820849136808eb80fccf7fe2e2 |
| 组合包内层验证、分次添加和失败保留 | 5f54dfa2d9fc5c35a7366e0b77ac7ea6d57a4696 |
| 窗口偏好增量合并 | 3d4073abeaa708609339a4ef410b103a877fd562 |
| feat/book-prototype · 8ae91369dced830fd5040845f1b71d15237dc34e | 4a2475140ed10fad1d51bf02d772ed0baab27930 |
| feat/film-prototype · 3b0b4dd125e8d5ad8a264232b5eab7a2de3d0fe1 | 3a3d68a41605b38c762fb35a8730ff77f8d84725 |
| Games · e750c4a46498e408071d91ecabaa08173cfa06f5 | 4c8c33a847978b5e10a3bc31312483fe46ba7c5c |
| BookLog 授权阅读摘要 | 3baf5f5fceb3294fff4aad65b9690d03df5056f2 |
| feat/film-prototype · b4de17e4a3137b206266821a5808d0ccdfc0d495 | bace38ec7a2d6a68b26bba8fa6642a4b45f54624 |
| 三方案原生测试证据核对 | 820921b1d406504f92c0c49386eef354361d3f3f |
| Games · 6ffad1bd118165a86ef56703adca0f0fd9e54070 | 139711e9c21b01db22412c3b684aa659ea85d782 |
| feat/book-prototype · 649c2097171a69e1ea62d258a16d6454489d3136 | f4a587a929556d547910536a74e1cc189191cbec |
| feat/film-prototype · b559ce3138baf5adca0b722ab9b9939fd6d51567 | 2b8764f158728cb513c93667afea768f04bf7ddd |
| feat/book-prototype · 41f69eea820db2440008649b415a65c9fcef3826 | 2debfab9d7d4db60128aaf819c6f32c278a51e42 |
| Games · 5715481f4a2be812f1fd64911d47605af8abf248 | 83ed79beee971c9f1aae3c9386a807e35a8547b0 |
| 游戏个人资料预检 | ba8202f0c8717f7925cb91dd5178ee096314aa5f |
| iPad 多窗口声明及构建产物核对 | 2fabc6ff1b78efff6fe7c8a0680627143c6af510 |
| feat/book-prototype · 12a376033516ff5df53a3826d7e8d2e10fdeeaff | f3db670c86b573b6a1e5d94e805e2ec81372e5b4 |
| Games · 50affb4896f637ca91390c85126ec16998fa20eb | 10fd7f3972453a13092ca25a25705233f98c181c |
| Games · d64020c3de879c614eb6143e22843b4b870a277e | b82eec9b001b17019c70f073ca9b69df54b1153c |

复核发现旧备份中心未验证书籍 CRC，影视只比对摘要及文件头。现调用各模块公开校验接口。追加错误文件不再丢失之前的选择。并发逻辑测试还覆盖了旧授权、来源保护状态变化与非空影视合并并发冲突。Windows 单跑发现测试库句柄占用，修复范围仅在测试夹具。详见 [验证矩阵](TEST_MATRIX.md)。

## 第三轮合并与宿主开发

从 4816252b71c1e3caa8c1c85592aeba963c5c705b 继续。各模块基线见[第二轮交接](https://github.com/Darkspace-As/PlayLog/blob/4816252b71c1e3caa8c1c85592aeba963c5c705b/docs/integration/HANDOFF.md)。每批先获取远端引用、核对祖先和目录、执行差异检查与合并树预演。正式合并时比对暂存树和预演结果。未替换目录、未改主线或工作流。合并后的脚本与模块验证见[本轮矩阵](TEST_MATRIX.md)。

| 模块输入或宿主改动 | 整合分支提交 |
|---|---|
| 新窗口启动、辅助排序和未保存提醒 | b0a63310621e336485d2c635296d230ec048ca90 |
| 稳定文件读取、逐件审阅和真实互传编解码联测 | 36e8719428acc7dd1428676998664acd8ef419c5 |
| Games · aad946b904cf78b07c319c5f5c26a6a0355e1de7 | dc7d86c225399284c67aa095801ec162407c4ddd |
| feat/film-prototype · 18781563e3e612a70a3711c5d4296968ea4d2c5a | 216a5b1a4df781a79626ad2199f8f626696cb3da |
| feat/book-prototype · 154f0102837c1f38ab2001ab3accfeccf272cce6 | e72dadb46fbc70035f2f8d6f7e9a9214c4d3be28 |
| feat/film-prototype · dd64984a117fa767fd9f4df77077adae01cd53a8 | 8bcb2f6a112e3a8d8cf1f277afdfe7b075cfaee3 |
| feat/film-prototype · a0ecea6e4b711d7886e4139606e835a111b04811 | 1af52774c70c51bc205464dcb66a37af3554f1e1 |
| 摘要偏好、清单字段和临时文件保护 | fefed1eb2c0d6ba5d90cc6effa898aed2ce2ee4a |
| Games · 38e0e20495dd20096d17b6597df10d42b1008c86 | b5de8082328ccf5c227bd61c15f92b989aabfe1b |
| Games · ab228c88c8f4f0753e006b9a4660e2259ff2b4be | 118cc8234aaaa0f7f2977307a16565c596d98f66 |
| feat/book-prototype · 0d3bda6fe0fe7add244673cccc972e061fd0f197 | 50c7c020f9a6d815e8f53358d06f3ab7ad78bd1a |
| iOS 文件读取、拒绝损坏成员与帮助页返回用例 | a3a65ad5ebf337a61734cf503c966d5b45b12dd0 |
| feat/book-prototype · c6904c722d767073b087a7c3f75fc1ac48fc1171 | da3da65ba60a39fcdb26c567431489e4392f445a |
| Games · 2ae3f6015b0d67bdf913568efc5983c8d87ca652 | 8d69afce3756081f7cb23404cb783e61257dbd9c |
| Linux 联合回归入口 | 56fd182b436eed430d2fd18806cbaa82e0f7c03f |
| Games · dc15ea745ec458f205c88d28a097ad91c1e4c6ba | b3ba337aede0b8dc10791aa52bbcb324b162f375 |
| 双浏览器同步与笔记回写回归 | 6794b2fdfbb7dd29f7c2f09772f452cae8e1a60d |
| 加入书籍示例与无分类 Reeden 样本的命令行回归 | 340570aefd4852041d9b50ff81cec4e3266d706f |
| feat/book-prototype · c7fc77e3e26027668b850d22384ee087fa50a254 | 62b687f8a025f0748aa7cf1e001103e9192dd897 |
| 联测纳入 13 个 CLI 分类、隐私、跨年和分页样本 | c421af11c33fc9a11f570e511e3e31a41f0cb2c4 |
| feat/book-prototype · e21e3455d9485a928748fbece444c89710017c16 | f98a936d98f9c408a7f27333378e893dea587ec1 |
| 首屏资源失败诊断及并行双会话回归 | ab40641be0ecc0c53c5cf4465d9805a2611dbaf1 |
| Games · 6e8cf2126322b6299b1ea751eb53a2274f5cbc75 | d65b237aed6f38f9539d41e47f208a90ad3c1a40 |
| Games · 848f332c1624b6a951a32a8da7f89c564c91fafe | 5a1b3c9532070e8afc955ffa4b8c501470ada13c |

## 第四轮合并与宿主开发

起点 7c4c55ee02e6a0da6eeeff0bdd795a1c1faa1b66。合并前逐次获取远端，核对分支祖先、差异、归属、空白与合并树，再比较暂存区树。保留三条开发线的独立提交。326ef71b7d747425ce86963e9732cd6d2a7f60f7 包含最后一批模块文档。8847f3beeed64aa6931b2e23752b610b1f58df93 作为整合复测版本。main、独立 Agent、工作流与发行配置不变。

| 输入分支和提交或宿主工作 | 整合提交 |
|---|---|
| 自动检查状态、暂停与恢复确认 | ae4d2f4c6a40a5e601f6b5c13e4e6b61dc3a8317 |
| 失活窗口隐私遮挡及原生测试 | 45657222d7762ee3457eb3cd9534b240b766f2c0 |
| Games · 15279c68e6b50b596207c032f3699eb26203ba2c | beaba20b33da6121d16cd7132daef51c28d58464 |
| feat/film-prototype · ac6acd6293c8649df19b47a68512f5fc44b7b6d5 | 2cfb6b8cc7f12a1bce55bb4aeea0c8bb79598280 |
| 游戏与影视自动检查接线 | d9b2b57968589a196a95aee5d5ee935fa87effbd |
| Games · 97f072250c5bb39041f8c8d8e044e56f71c5e8e9 | 26e93adf3356595095ea6d033543094184e3f9b8 |
| 同标识并发读取、回放和恢复验证 | 3cdd474f9ba6eae14be65c9c0a5cf3c4325bb295 |
| Games · b5b31b3f69aed6597cc689d9ef6afc42ac97ccfd | 4266c849119215e8f2cbdbf7fd8365573dad001a |
| feat/film-prototype · 520b46985abb4f8979a1b6f2b6be02656eed69c8 | 49134cb4d66c96905a17c3f20675e32bcb0f7ab1 |
| feat/book-prototype · a951681bbdd7b43258e2fa9dfae86badcf2804a1 | c5b0df2694fc4bd0883986d4c7df051b31b2dc38 |
| 书籍接线与三个独立入口检查 | 1bb0d8d5671826174ed2af71a30a1e0af44853eb |
| feat/book-prototype · 30b958c25ebee275815434fc9f0348fb3ae85182 | 88d2fd686a16e18cc5674c5b5f8ee2bc468a8062 |
| feat/film-prototype · bcb925e60a00a76a53d5c6b2764c19b2c60be625 | e1ed4ceb620edcf7297a3a5384a6a745bd4a938a |
| Games · a049b4396e8153bf874f1f83dac56c1de46bd068 | 326ef71b7d747425ce86963e9732cd6d2a7f60f7 |
| 等待重载后的档案请求真正结束 | 97ccfc835be02767e87ba5ce234627d83d8e97b7 |
| 偏好写入失败、重新打开与失活重挂载的保护 | 8847f3beeed64aa6931b2e23752b610b1f58df93 |

## 第五轮合并与宿主开发

起点 f166092d13891dc854088f9f3d189042aeda9277。按提交核对最新远端、祖先、归属、差异、合并树和暂存区。保留独立分支历史，主线和工作流未改。首轮三应用整合回归使用 1370f3c，最后两个 Swift 源文件的改动为自动检查说明与 VoiceOver 标签。最终 Linux 复测和预检使用 df7452adaa468a277f8f45a01d6e74ec8fa2ac77。后续只更新项目文档。

| 输入分支和提交或宿主工作 | 整合提交 |
|---|---|
| 书籍后台调度状态、权限和时限 | 6b0043278bc89845aa7ed777b27335b424cee2a0 |
| Games · 6fed46ead3f6a8d03782fa7aaae50d7590a9c96c | f6c6bb3317b91634351e3a82d6d19ca48fcdfee4 |
| Games · 3c10cdb37139aea467dd8fe26f333c7db7bceec9 | 4fcabe552095033ede2e67a4ee4b52f1dbbdbf05 |
| feat/book-prototype · b7783ff4996ca69d1b2f3d97ff43ac0e3dfdfcf2 | f2be7a669519022f2a83a4749f69db56f124c930 |
| 系统注册、自动检查页面及宿主接线 | 81791a39035289e2c34d5bdde73d572202f11928 |
| HTTPS 联合回归与条件读取 | 66a2d30851720ac0ce983cf399c1e4cd781d6bd8 |
| 目录恢复及撤权测试接入 | 22c6793fac7fe4c28a035ff7f749b3eae86de26e |
| feat/book-prototype · 714adac0e5b14b0eba8427aa6f347c268b42fd5f | fc91ecc86ea98acbe6186f212f0ec01d944affac |
| feat/film-prototype · 51dd667e5b9ad62462d215a0435cf50af311ab21 | fa88ed7f1115ec139fdbdaf859e1c758da706cf2 |
| 公开 OAuth 发现配置检查 | 36c1096ff8412024f4e77dcc4433338263f6cf4a |
| 重启后拒绝过早投递与退避复测 | 370975b98792e4f47c428d4aba3873a665919dec |
| feat/film-prototype · b37c5665771032447d4dbf113a9885455bbd671f | 91397fdc452883e3c2420d2349c3cbee62bc7b97 |
| Games · 62a848ff5166117a8147700900278dc7608d13f3 | 1370f3cde09e02b1d7e4dd2375c0067efc036c99 |
| Simkl 暂停范围说明与后台状态辅助功能 | c0957a6042b4b5e54bc82170ddfbb9a4b27a8f8d |
| feat/film-prototype · 301bf982479ea7ecaac10ce1d78b4d110cf19e2c | 01ec94b9a90facf63ffde92ac1fc85bef368f875 |
| Games · 8c0b3416eaf9ed60815910f74c5e0f196dffea80 | df7452adaa468a277f8f45a01d6e74ec8fa2ac77 |

## 第六轮 · 2026-12-24

起点 767433b3b3084a256d05f78fd8f69a18548a34d5。每批接入前读取远端、检查祖先与路径归属、验证无删除和跨模块写入。预检合并树后逐个按 SHA 合并。一次影视文档合入时并发状态检查短暂持有索引锁，未删除锁或重置。重新核对 HEAD、MERGE_HEAD、写出树和暂存检查后完成。后续仅文档的合并保留已测试代码 b3ef8d4931e9d6c77408df8bf1410f0e4848e2c4。

| 输入或宿主工作 | 本轮整合提交 |
|---|---|
| 组合备份加密、恢复差异与互通测试 | e63380df480cfe3193727690a790c8b818f40bd5 |
| 后台间隔、重启保护与取消等待 | 70e09c77db69229f8c51fc059b0e7c78cc5dc8d7 |
| Games · c2c8ce038f627d66294f2d39c87e32978dadfe44 | 1cbe23bcda1a9e3262cb130f4c020c5abf0399fd |
| feat/film-prototype · 1f4b13a35960801283a29d0337c034c0ecc0d37c | e98d4f87d94a39750dcff6f6fbeef0927f208918 |
| Jellyfin 临时配对 HTTPS 联测和游戏交换回归 | b77d2e1bce743c38feeba4f379c013dda6fa7adb |
| Games · 046c6abb1ffd45889eba2a38ccd40e8aed649169 | f839fd9b75dc19560b09074d184da93f92605b9a |
| feat/book-prototype · ed82538e6d744a30ad1f4e79b72d1ae679bdae33 | 40e5276bd53f946072db2753bbd48895f5f7edd5 |
| 书籍回传增量、恢复和影视重复事件隔离 | 9633e86ee986e1443b17aa4e02789a339f2f5732 |
| Games · 549b880453707f868172b6b72bcd0e4cc2441820 | cef63d9fbe3c122d909c729581cb453f46c2ec0e |
| feat/film-prototype · ad8fb64ef6a53982bc6adfcd39b9f1c3f4ca2da7 | 2426abe5f2e0a350cddf6c0bcbe5976c2f7af334 |
| feat/book-prototype · dbc77252e844c0c0f688be1fb5d4b4851f9d028a | f90f449f0018981fe0c8044cb5bcb7b3e9ac1111 |
| feat/film-prototype · 6ffeec17c38726b7aa662a0ca4155a108c39e761 | 93bc25b11fc2c188208c0e01095c49d77f6ff921 |
| feat/book-prototype · a28e153cdb0392dd4ed56939b5315c3e33cf6e8d | 2018ea2c708a73165b0292f6a2383e25430c6948 |
| feat/film-prototype · bb3221ff26ffdb6737c85d16d86994ade7bb2a53 | f4f9d7f481d1d5dd3ef9f2510428b4601eccb1bb |
| Games · efadae55bb01a818c90d48c1306345c32b9f36e1 | ba4245da6e42a94aa61531badabe22f53869e1a9 |
| feat/book-prototype · 55367fdc305e8ca2df8e7848834d05350748c414 | d2b1873754c2391d4585cd23186a0fd829ec3ecd |
| 两种加密交换用途、授权会话、发现配置与联合测试 | b3ef8d4931e9d6c77408df8bf1410f0e4848e2c4 |
| Games · bb0eef97c5db5cbf2be231586fdc8654cd5792fc | d326b4a4f67991ca40b4f8cb03e21a2a27579783 |
| feat/book-prototype · 684b285b1d3d720ab6fb383090417a65572756bf | 118ac78c3746ea4504fcdf2314d8f9df377e02e2 |

## 第七轮 · 2026-12-24

起点为 2d12e589956e99d1df6583a7213f33c32415e2bd。三条输入分支从第六轮真实远端提交继续。每次合入前检查目标远端 SHA、祖先关系、增量归属、删除、工作流、合并树和暂存树。新增独立分支 feat/agent-windows-ready 使分支总数从 24 变为 25，首次数量断言因此停止。重新核对四条目标线、main 与新分支的专属工作流后继续。该分支自身的 Actions 不属于本次交付。未修改主线、历史版本、工作流或独立 Agent。复核与推送方法见本页开头。

| 输入或总控提交内容 | 整合 SHA |
|---|---|
| 四项独立调度与系统单任务分配 | 88307c9df30d8c324009ed23d5e74e9ce01b1ae3 |
| Games · c7d1e93d8f60a0b26df0ff29ebdaf41e3c23a4de | fd47e86437c696ec74198e5c55d2386369e033dd |
| feat/film-prototype · 74ce95b1429991dbf485b76089c6548e758c9864 | b23c79b6683892e6411883f77ea65d5fa533a0d6 |
| feat/book-prototype · cd73b2c501a23fc88f9f5443e0b7f56d05ed0325 | 4c53365099588d3b34d2cf729e6369d7e43cd75e |
| feat/book-prototype · d9da5fc27c16a1819f6e5036fd001bebf66eec2a | a951099162acdd76efe913f6f1a04493b2634c27 |
| feat/film-prototype · b5f74d39b7dbb4ee784e33cec31c920dabb52f85 | e4eeddb5e3afbc3e924d7efa6dc60a92218feb31 |
| Games · 7d9147643c59efac4c4b79fe2dd3b2095d86aecc | 4f739af465bfded427900f026d7de10bc8136361 |
| feat/film-prototype · 2d982f9a16ef9d3d704a41909a6ef2fd3329976d | 0f835778443f88943f96e3660fbdf88eeeb9d9bf |
| feat/book-prototype · 766449666dda237872683c1125e6ecc902ad6307 | 6d373777e12588264df4aef80a8eb1d525d689fa |
| 加密增量传输、授权与条件读写测试 | fe6ff7adeab4b1d3d3d20b417e3a88d61acd8bdb |
| Games · 6daf03e5e9522f794c71ee973d1e6390f51171d9 | 92409a62ccc8c9e0296e511ba41dd9009aef412b |
| Games · 121fb7d6caca124052c2c5ec35306eff85c3cca6 | 4b9c7529c88c4b69baed0c757449bf3737dfc428 |
| feat/book-prototype · 7722b5e39ba27b7fb961eaf55dbf6562c8ab5db4 | 7507d1e2f7a2f40c644f25ed2e80d76b7a111c18 |
| 宿主接入、云设置、冲突恢复、原生隐私验证 | 1370f7351b89ce9b147569626d356ee13c442f5c |
| feat/book-prototype · 2299b7f57e1b1d21a0ed333cb082f45ae5c6d5fb | 553de0eb5f1979e16089df055e89f54485f0732f |

## 第八轮 · 2026-12-24

起点 47a6feac7d4c069b4de97eb03998484c32250eae。四个开发与整合工作树，另设 OAuth 临时工作树。每次合并先获取远端并核对四个目标引用、主线、共同祖先、路径归属、空白和冲突，合并前用 merge-tree 生成预期树，提交前复核索引。FilmLog 分两次合入代码和交接文档。所有合并均保留原历史。

影视分支另含 OAuth 补丁 a3c5508bf25386d203a62dc7f1f4a1d81a88ca77，在 b07d4c7f3edb967ab6453cfb12c6350a0d41191e 经双亲合入。独立 Agent 分支在本轮有外部更新。未处理其草稿 PR #17，未合入 main、改动工作流、签名或发行。

| 输入 | 整合提交 |
|---|---|
| feat/book-prototype · 1dd26f712b418725becd1e490a5032c35bdad3c7 | 3a49cd9e9b1ed9bda98373df8d1ff3a1496beb05 |
| Games · 78bf70304c0f6692a2c0792e3bc679fbbed47798 | 5b20d05ebc738adf10cae5165a0932a11eb671d0 |
| feat/film-prototype · 005a998c4a8b5a562333f9c3fa9667b6a9c77403 | bb5bf059d72757a58a29d33eadf95bc8d08a3db1 |
| feat/film-prototype · 7c50937e5ccc7815b93dd35281c71c4ee79067b1 | 7654123172232bfa6f7883fdcab453f5f135767a |
| 宿主接入、五任务调度、书籍独立加密备份与加密影视双库回归 | 36efab839f037aac8a12e96aa9ed50e2dc49a4c3 |
| 影视 4,096 事件本地双端测试和回归入口 | 3941266b50ca39f7349271db6f7a47c7771de516 |

## 第九轮 · 2026-12-24

整合起点 dc63c9587fea33c07c9c6ce84c60969deb7a965a。保留各分支既有历史，沿用普通合并。每批先检查远端分支、共同祖先、变更清单、路径归属、工作区、空白错误和预合并树，合并后比对实际树。未改动 main、工作流及独立 Agent。独立开发的 Simkl 补丁经影视分支接收。

| 应用分支 | 上轮远端 | 本轮交接 |
|---|---|---|
| Games | 78bf70304c0f6692a2c0792e3bc679fbbed47798 | af036426b98672b9b62b542789e126b8d4dfcc54 |
| feat/book-prototype | 1dd26f712b418725becd1e490a5032c35bdad3c7 | a9b8363195be892304fc8e8ddccf1a93a761a0f7 |
| feat/film-prototype | 7c50937e5ccc7815b93dd35281c71c4ee79067b1 | dc74d5c203b46ff60b6724951210fd8837209d2c |

| 顺序与内容 | 整合分支提交 | 合入提交 |
|---|---|---|
| 1 · 游戏交换准备与收件 | eaeb01473f00eb6903c3e7df58b30998c4b3aa55 | d3208a17895d1bab4bc098a0134e1f2c660b6197 |
| 2 · 书籍旧配对保护和网络偏好 | dc9dcef6f5042c0f05d46c32a24705e00b8f74ac | 8fbe3aaca4c7f84c8d0c700d9d78c6558465c97e |
| 3 · 影视配对索引、Simkl 与独立备份 | 2efe4435ed93787accafff3617c393210c4379d9 | 8efffcf26803a2059e0492b8ea4c78e77d32a55e |
| 4 · 宿主密文条件读取、任务与授权 | 2a9c8b2c011cf9c6528460407f96158402e3eabb | 宿主提交 |
| 5 · 书籍恢复和档案容量 | a9aad05916dffe40e8b05787d114ebfd73a09aae | a9b8363195be892304fc8e8ddccf1a93a761a0f7 |
| 6 · 游戏账号和本机校验 | 206e4ae7d84ba4fc4d372fab921adbff836587da | 9858e994ecfde1ee37bf6836d0f5586788fc0697 |
| 7 · 影视冲突和容量检查 | 5fa7b8b01a1073d7a5ac651fc6d586fe33d138e6 | 91a0845c15f0a749f11793439d3029720756680f |
| 8 · 宿主加密备份与联合回归 | 2fa4599ff7f09fb92119ff784355337307140e73 | 宿主提交 |
| 9 · 游戏交接 | c64313d4ae6052b0d0f978b95f27f2cce9fbb73c | af036426b98672b9b62b542789e126b8d4dfcc54 |
| 10 · 影视交接 | 93001568174c60892f695ab30b54c874bdbafecb | dc74d5c203b46ff60b6724951210fd8837209d2c |

### 分支内提交

| 范围 | 提交 | 内容 |
|---|---|---|
| Games | cac358263b07c185dab69ec84c603d76632b9e30 | Fence off-main Games cloud checks and notify when manual pairing supersedes a grant |
| Games | c93edb54c3d81ccbb131685d5f31de0d2c41a1db | Prepare Games mailbox replies and exact retries outside the main actor |
| Games | d3208a17895d1bab4bc098a0134e1f2c660b6197 | Compare incoming game records in background and preserve ordered recovery writes |
| Games | 53bf9794e14e85e4402aac377cffa0cb087ce9e9 | Offer per-account public checks and stop other windows on opt-in revocation |
| Games | 9858e994ecfde1ee37bf6836d0f5586788fc0697 | Reuse v1 validation without redundant decoding and verify large-library cancellation |
| Games | af036426b98672b9b62b542789e126b8d4dfcc54 | Document Games background checks, mailbox recovery and multiwindow acceptance |
| feat/book-prototype | 750d3e19b632c76dcb843de690c911f2ec31f7f4 | BookLog: retire old pair identities, announce committed disconnections and measure large mailbox rounds |
| feat/book-prototype | fee394e43c60754148ec9848cd0f5d77c783aa2c | BookLog: reserve empty replies atomically and limit retry checks to the exact pending records |
| feat/book-prototype | 8fbe3aaca4c7f84c8d0c700d9d78c6558465c97e | Respect automatic cellular opt-out and recheck saved Reeden reads through commit |
| feat/book-prototype | 79a5f7688b02a50799a0f0a5ef7620988c756fdf | Preflight BookLog recovery, backups and manual merges and show archive file sizes |
| feat/book-prototype | a9b8363195be892304fc8e8ddccf1a93a761a0f7 | Document BookLog disconnection scope, cloud timings and recovery checks |
| feat/film-prototype | a430e028a8dd38e3cfdb2a1763a07e715859049c | Recheck Simkl grants on every page and honor foreground opt-out during renewal |
| feat/film-prototype | 0ef70a04568b973657558d331cded3a4da74517b | Index FilmLog acknowledgements and avoid rescanning unchanged archives |
| feat/film-prototype | be55932f49185a31cd59630f4fda64d50f5e3098 | Integrate revocable Simkl automatic reads |
| feat/film-prototype | 8efffcf26803a2059e0492b8ea4c78e77d32a55e | Add purpose-bound FilmLog backup encryption, consent and restore preview |
| feat/film-prototype | 91a0845c15f0a749f11793439d3029720756680f | Bound film snapshots and restore recent reviewed versions with stale-state checks |
| feat/film-prototype | dc74d5c203b46ff60b6724951210fd8837209d2c | Document FilmLog backup protection, sync measurements and migration evidence |

[联合回归基线](https://github.com/Darkspace-As/PlayLog/commit/2fa4599ff7f09fb92119ff784355337307140e73)包含全部运行时代码、回环和测试用例，后续两次合并仅同步模块文档。见[测试矩阵](TEST_MATRIX.md)、[交接](HANDOFF.md)和[文件归属](OWNERSHIP.md)。留存本轮完整远端结果时，以推送后的四个分支头、Actions 查询与独立验收报告为准。没有签名或发行。

## 第十轮 · 2026-12-24

整合起点 477dc579b1a7b9a6df9448f9ce94fac0e8a6191f。沿用应用开发分支和独立工作树。预先核对远端、共同祖先、变更清单、文件归属、工作区和预合并树，普通合并后比对实际树。一次远端查询时 TLS 连接中断，合并当即停止。重新读取各分支后校验通过。未改动 main、工作流、历史分支或独立 Agent。

| 分支 | 第九轮远端 | 第十轮交接 |
|---|---|---|
| Games | af036426b98672b9b62b542789e126b8d4dfcc54 | b0978821e3317ac76b645f4e8d398f129bdaebbe |
| feat/book-prototype | a9b8363195be892304fc8e8ddccf1a93a761a0f7 | 092a769d6f74a4d1e1e8c4ffe99432115531585c |
| feat/film-prototype | dc74d5c203b46ff60b6724951210fd8837209d2c | f4f72f589046570296a353fa7807284a772f4f3b |

| 次序与内容 | 整合分支提交 | 合入提交 |
|---|---|---|
| 1 · 游戏分块回执 | 9d6f73e9e6951b9c227eecfb1a04d9bd3c06bd82 | bcbc8d0651c4c03a7242d443939b532fc1852cdd |
| 2 · 书籍分轮发送 | bca81ffe1bd02c96977668dd880cf665cf24fff2 | e8553f2ca9ab8ea2c2b985b49bb40f3b4561d686 |
| 3 · 游戏档案预编码 | 59f4b7dba1d809760cac48075157ab9352885c07 | d9113cb12764badcbb4c4acbaa41df32b4490567 |
| 4 · 书籍中断核对 | babe0f6059d8e6d0e73c48fe5b9787a6884ade9b | bffe51d70a7e839a9486d27df0b28a9f43060f64 |
| 5 · 按应用暂停与服务器等待 | 45084920df72848d6bf8a67d794d51040c30da49 | 宿主提交 |
| 6 · 影视分页及 Simkl 接入 | 1467f2636af038e66dfc11e03c374bc4ede2e92f | be525dfed53e2e2bb8bda051eb65b919ff1cdcdb |
| 7 · 单项备份加密导出 | e7c54b3cd57587ca6de5c838d8fdde8e202c4316 | 宿主提交 |
| 8 · 书籍拒绝访问保护 | a20ea21889c75003da439d74cf7e1918ecaf15b3 | 20963d8687ec1deffc6c5f98baa7c9cb93c64f4b |
| 9 · 书籍行数边界与交接 | ffdf757a4235a25bd1497811621aa3c2cf77a316 | 092a769d6f74a4d1e1e8c4ffe99432115531585c |
| 10 · 游戏限流及日期上限 | 3b982c2138a15987b524f0e83a1c904d9df9b369 | cdffc1a1a00a2b45672e809c63f279d78bf5bed4 |
| 11 · 游戏导入取消 | 3a8ec63821be9434ba1ca2929d21b09aae75775c | 114b29f3f5022d0fef6e456b0afbc6f22139db3c |
| 12 · 本机诊断与大书库密文联测 | 935819669cd8195ff2c438ae51e9621316326ca4 | 宿主提交 |
| 13 · 影视恢复与容量回滚 | 9e09d51c839af67fb9f03a487e08840e580fff64 | 27e06cccf5dd7262aeffd592a41e1e8adbc8120f |
| 14 · 游戏交接 | f3a8cdb89daec141bbc3cac5befadb25a05eaa14 | b0978821e3317ac76b645f4e8d398f129bdaebbe |
| 15 · 影视交接 | 96742388186047b3c86c5ec041b371fe4be0ef70 | f4f72f589046570296a353fa7807284a772f4f3b |

### 业务提交

| 分支 | 提交 | 内容 |
|---|---|---|
| Games | bcbc8d0651c4c03a7242d443939b532fc1852cdd | Prepare game receipts once and finish the durable step on cancellation |
| Games | d9113cb12764badcbb4c4acbaa41df32b4490567 | Stage cloud journal revisions in memory and recheck exact source before publishing |
| Games | 9deb034bcf44f5ae64b31e0013abe6260b784ea5 | Honor GOG Retry-After across authorized accounts and surface retry time |
| Games | cdffc1a1a00a2b45672e809c63f279d78bf5bed4 | Bound GOG retries to one day and repair excessive saved delays once |
| Games | 114b29f3f5022d0fef6e456b0afbc6f22139db3c | Cancel inactive game imports and discard obsolete file previews |
| Games | b0978821e3317ac76b645f4e8d398f129bdaebbe | Record Games receipt, large-library and provider delay evidence |
| feat/book-prototype | e8553f2ca9ab8ea2c2b985b49bb40f3b4561d686 | Stream oversized BookLog note libraries through bounded existing exchange turns |
| feat/book-prototype | bffe51d70a7e839a9486d27df0b28a9f43060f64 | Recover interrupted manual sends with local file verification before advancing the BookLog cursor |
| feat/book-prototype | 20963d8687ec1deffc6c5f98baa7c9cb93c64f4b | Pause saved Reeden automation after denied access until a verified manual refresh |
| feat/book-prototype | d51d6bc8e17bcd449df32890b58265cf3f90e840 | Reject BookLog merges exceeding the live library row limit before creating a snapshot |
| feat/book-prototype | 092a769d6f74a4d1e1e8c4ffe99432115531585c | Document BookLog batch bounds, interrupted-save recovery and denied access validation |
| feat/film-prototype | 8b535c28ebf9c45d25c819054589fe886c44f83e | Coordinate Simkl automatic retry intervals and disconnect across windows |
| feat/film-prototype | cf78b0a2c7c39621f7cf6a27c28cfec0a785eb63 | Stream ordered film archive pages and resume only verified acknowledgements |
| feat/film-prototype | be525dfed53e2e2bb8bda051eb65b919ff1cdcdb | Integrate Simkl scheduling and cross-window cancellation |
| feat/film-prototype | 27e06cccf5dd7262aeffd592a41e1e8adbc8120f | Review overlapping film watches and keep restored archives exportable |
| feat/film-prototype | f4f72f589046570296a353fa7807284a772f4f3b | Record FilmLog transfer benchmarks, restore safeguards and test scope |

[联合回归基线](https://github.com/Darkspace-As/PlayLog/commit/9e09d51c839af67fb9f03a487e08840e580fff64)已含全部运行时代码和联测。后两次合并只更新游戏与影视交接文件。随后提交 [74419ce412b0b600dba8b099e367e7207c3089aa](https://github.com/Darkspace-As/PlayLog/commit/74419ce412b0b600dba8b099e367e7207c3089aa)，运行 bash tests/integration/check_cloud_upgrade.sh 跨版本验证 180 组云授权回执，全部通过。最终整合文档提交以 git rev-parse HEAD 及远端报告为准。详见[测试矩阵](TEST_MATRIX.md)、[交接](HANDOFF.md)与[文件归属](OWNERSHIP.md)。无签名、无发行。

## 第十一轮 · 2026-12-24

整合起点 f60327c5a6cd0cdf7d364728c4f0bfd4264af09f。保留既有开发分支。合并前逐次核对远端、祖先、变动范围、文件归属、未提交文件和预合并树，提交前核对暂存树。未合并 main，未修改独立 Agent、工作流或历史标签。独立 Windows Agent 分支在此期间有外部提交。

| 分支 | 第十轮远端 | 第十一轮交接 |
|---|---|---|
| Games | b0978821e3317ac76b645f4e8d398f129bdaebbe | ee0e103c823ac4208a9735c6fbac769b4cdd0868 |
| feat/book-prototype | 092a769d6f74a4d1e1e8c4ffe99432115531585c | 36d114a5494e9c1bba89a4c047411c2a53ae4121 |
| feat/film-prototype | f4f72f589046570296a353fa7807284a772f4f3b | d5b49783341690e9db1330c37da2c8981b3e651a |

### 整合分支提交

| SHA | 内容 | 已审查的输入 |
|---|---|---|
| 5049aba6f8e2044adf1417c48ef694c6dbff3d0e | 合入 feat/film-prototype | e86d37d3f338794af78757301bd4191439e45a05 |
| da216c1f65eeeb94ca8c1f24bb446363a5bbadf5 | 合入 Games | 4d16a57fac0902d5249983a72176f4f20addd4d1 |
| c2292a193676a390311e1e27fb30d524c501db2e | 合入 feat/book-prototype | 5b7b3de6e4fd974a0f62a65f9178835d50950cea |
| f504ebba765361205c351e172e3104ea37649435 | Park Simkl reads awaiting review and share the module retry deadline with system refresh | 宿主 |
| f7c5595ee2c33517ed212764dfec541391ea4e9e | Reconcile automatic WebDAV write races once against a freshly authenticated version | 宿主 |
| 73dcfbc42f5ff357ab2be41da28fe0e05f978335 | 合入 Games | eaee9674aa96073eb96f687040a43a96c99ef871 |
| 884212490ad475fa2292abb3ca46c1bd6ff64ed4 | 合入 feat/book-prototype | 9d9af5547ec6d8a7952cd8ff21db6be8d3c6ca5e |
| ca8c2d0891109bff199f4d78c1304733c05f7210 | Compare saved encrypted backups with a transient export digest using stable streamed reads | 宿主 |
| f362829e15180854de9552a77b7944e5465223c7 | 合入 feat/film-prototype | d5b49783341690e9db1330c37da2c8981b3e651a |
| f79f36eb98ac384a3581af9723921bb6e0bd36dd | 合入 feat/book-prototype | aae3e7709b831c6688788cc777a7703897cbd857 |
| 8e46d7e8507f53e8b366471062f0e5b1c8bc7f72 | 合入 Games | a38358b4bb929607be8fffb6d14680a6ac0d2de8 |
| ec96b0681ed442f4472b8cacb8a78220833e4d44 | Exercise a conditional race over TLS and replay legacy receipts through the current client | 宿主 |
| fb9a6cb5bbf3cb3c91c3d25fcb8ffa5ff253026e | 合入 Games | ee0e103c823ac4208a9735c6fbac769b4cdd0868 |
| bd964cf0a7f22077940d826bd2c7e88f158f51af | 合入 feat/book-prototype | 2575724cae616557f7a6cfd818c1f6f99f8d9ef5 |
| 86ee351401b76a55d50a87eb32d680734990d5c0 | 合入 feat/book-prototype | 36d114a5494e9c1bba89a4c047411c2a53ae4121 |

### 应用分支提交

| 开发分支 | SHA | 内容 |
|---|---|---|
| Games | 4d16a57fac0902d5249983a72176f4f20addd4d1 | Reserve Games receive progress before writes and review ambiguous outcomes |
| Games | eaee9674aa96073eb96f687040a43a96c99ef871 | Prepare cloud account ledgers off the main actor and publish against exact bytes |
| Games | a38358b4bb929607be8fffb6d14680a6ac0d2de8 | Pause interrupted Games public opt-outs and let players revoke a single account |
| Games | ee0e103c823ac4208a9735c6fbac769b4cdd0868 | Record Games interruption, ledger and consent validation evidence |
| feat/book-prototype | 5b7b3de6e4fd974a0f62a65f9178835d50950cea | Batch large BookLog catalogs with parent-aware ordering, whole histories and cursor budgets |
| feat/book-prototype | 9d9af5547ec6d8a7952cd8ff21db6be8d3c6ca5e | Identify the latest BookLog exchange file without advancing either device or cloud read-back |
| feat/book-prototype | aae3e7709b831c6688788cc777a7703897cbd857 | Filter BookLog conflicts while confirming whole-plan effects and bounding cursor keys |
| feat/book-prototype | 2575724cae616557f7a6cfd818c1f6f99f8d9ef5 | Preflight both the accepted and projected BookLog receipt before a cross-device merge |
| feat/book-prototype | 36d114a5494e9c1bba89a4c047411c2a53ae4121 | Record BookLog structural batch contracts, whole-plan review and two-device capacity tests |
| feat/film-prototype | 0faca38c23c4282669edc10db9538b832be9a2df | Recheck Simkl account before reading or applying and expose review and retry scheduling |
| feat/film-prototype | 980f9a4a3e1d99f20e7684e3d6a1bf380a2b0912 | Avoid empty cross-archive commits and test real FilmLog capacity limits |
| feat/film-prototype | e86d37d3f338794af78757301bd4191439e45a05 | Integrate Simkl identity and background scheduling checks |
| feat/film-prototype | 6ef1b631d0cf11bb67d3ca87bb8f75af008781d8 | Preview FilmLog recovery evictions and verify packet limits across restart |
| feat/film-prototype | d5b49783341690e9db1330c37da2c8981b3e651a | Document FilmLog capacity evidence, idle measurements and recovery review |

[回归基线](https://github.com/Darkspace-As/PlayLog/commit/bd964cf0a7f22077940d826bd2c7e88f158f51af)包含全部运行时代码和测试。后续书籍分支合并与总控提交只更新文档。合并完毕的实际 SHA 以 Git 与最终验收报告为准。详见[矩阵](TEST_MATRIX.md)、[交接](HANDOFF.md)和[文件归属](OWNERSHIP.md)。

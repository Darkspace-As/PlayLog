# 研究记录
- Jellyfin UserItemDataDto: https://typescript-sdk.jellyfin.org/interfaces/generated-client.UserItemDataDto.html 。Played、PlayCount、LastPlayedDate、PlaybackPositionTicks 是状态快照字段。ticks 转换为播放位置秒，不是观测时长，不由累计次数编造历史。
- Trakt sync history: https://trakt.docs.apiary.io/reference/sync 。稳定 64 位历史 ID、观看日期、电影/剧集身份。保留不同重看 ID，时长未知。OAuth、分页未实现。
- Trakt 元数据缓存：https://developer.trakt.tv/docs/caching-and-fresh-data 。
- Plex、Emby、Simkl、Bangumi、TMDB 仍需真实接口授权、套餐、限流、条款与署名验证；没有真实账号连接。
- 生产数据库候选：https://github.com/groue/GRDB.swift 。依赖与许可证待审计。当前原型采用系统 SQLite 与原创 Swift，不引入外部源码。
- 用户提供十张参考截图，提取的原创产品与 UI 决策见 UI_SPEC.md，原图和私有记录不入库。

## F0-09
TMDB 官方接口参考：https://developer.themoviedb.org/reference/search-multi 、https://developer.themoviedb.org/docs/authentication-application 、https://developer.themoviedb.org/docs/image-basics 。请求使用用户 API Read Access Token，HTTPS Bearer，钥匙串保存，无内置密钥。电影/TV ID 分离，过滤人物及成人标志，动漫手动归类，海报路径校验。真实账户联网、配额、商用许可及正式署名/logo仍待核验。未引入外部代码。

## F0-10
TMDB TV详情 https://developer.themoviedb.org/reference/tv-series-details 、季详情 https://developer.themoviedb.org/reference/tv-season-details 、周热门 https://developer.themoviedb.org/reference/trending-all 。外部ID稳定映射，片长不当观看时长；只把明确手动单集记录计入当前进度。原生视觉参考见 UI_SPEC.md。

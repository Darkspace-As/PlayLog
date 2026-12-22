/* Steam store and regional price watch. Authenticated same-origin gateway only. */
const shopRegions={cn:'中国大陆',hk:'中国香港',tw:'中国台湾',jp:'日本',us:'美国'}
const initialShopState=()=>({region:shopRegions[localStorage.shopRegion]?localStorage.shopRegion:'cn',mode:'推荐',group:'热销',query:'',searchDraft:'',returnRegion:null,id:null,detail:null,groups:{},loaded:false,watch:null,watchReady:false,followBusy:false,watches:[],watchFilter:'',alerts:null,seenBusy:false,pane:'概览',fromLibrary:null,followed:[],news:null,newsError:'',subpage:'',language:'all',order:'0',kind:'0',reviews:null,rating:null,ratingStale:false,recentStale:false,ratingAttempt:0,reviewError:"",players:null,recent:null,error:'',busy:false})
const shopState=initialShopState()
let shopEpoch=0,shopPolling=null,shopScope=null
function currentShopScope(){return JSON.stringify([archiveCredential()||'',typeof activeArchive==='undefined'?'':activeArchive,typeof archiveMismatch==='undefined'?false:archiveMismatch])}
function ensureShopScope(){
 const scope=currentShopScope()
 if(shopScope!==null&&shopScope!==scope){Object.assign(shopState,initialShopState());shopEpoch++;shopPolling=null}
 shopScope=scope;return scope
}
const shopRoot=()=>document.querySelector('#discoverPage')
function shopMoney(amount,currency){return amount==null||!currency?'—':new Intl.NumberFormat('zh-CN',{style:'currency',currency}).format(amount/100)}
function shopURL(path,params={}){return path+'?'+new URLSearchParams(params)}
async function shopAPI(path,body){
 const key=archiveCredential(),scope=ensureShopScope()
 if(!key)throw Error('请先连接个人服务器')
 const r=await (typeof archiveFetch==='function'?archiveFetch:fetch)(path,{headers:protectedHeaders(key,body===undefined?{}:{'Content-Type':'application/json'}),...(body===undefined?{}:{method:'POST',body:JSON.stringify(body)})})
 if(scope!==currentShopScope())throw Error('连接已变更')
 if(r.status===412&&typeof pauseHistory==='function'){
  const failure=await r.json().catch(()=>({}))
  if(scope===currentShopScope())pauseHistory(failure.error==='history_changed')
  throw Error('档案连接已变更，请先确认同步')
 }
 if(!r.ok)throw Error(r.status===429?'Steam 请求较多，请稍后重试':r.status===401?'连接已失效，请重新连接':'暂时无法读取数据，请稍后重试')
 const data=await r.json()
 if(scope!==currentShopScope())throw Error('连接已变更')
 return data
}
function shopAlive(epoch){return epoch===shopEpoch&&shopScope===currentShopScope()&&shopRoot()!=null}
function shopArt(g){return '<img class="storeArt" loading="lazy" alt="" src="'+esc(g.image||'')+'">'}
function shopPrice(g){return '<span class="storePrice">'+esc(g.price||'价格未提供')+'</span>'+(g.discount>0?'<small class="discount">−'+g.discount+'%</small>':'')}
function shopOwned(id){return Object.values(state.data).some(x=>!x.deleted&&x.kind==='library'&&x.platform==='Steam'&&String(x.appId)===String(id))}
function shopCard(g,compact=false){return '<button type="button" class="storeTile '+(compact?'compact':'')+'" data-shop-game="'+esc(g.id)+'">'+shopArt(g)+'<div class="storeTileText"><strong>'+esc(g.name)+'</strong><div>'+shopPrice(g)+'</div>'+(g.coming_soon===true?'<small>即将发行'+(g.release?' · '+esc(g.release):'')+'</small>':'')+(shopOwned(g.id)?'<small class="owned">已入库</small>':'')+'</div></button>'}
function shopMetric(v,t){return '<div class="shopMetric"><strong>'+esc(v)+'</strong><small>'+esc(t)+'</small></div>'}
function shopRate(r){return r&&r.count>0&&Number.isInteger(r.positive)&&r.positive>=0&&r.positive<=r.count?Math.round(100*r.positive/r.count)+'%':'—'}
function shopDate(stamp){return stamp?new Date(stamp*1000).toLocaleDateString('zh-CN'):'—'}
function shopStamp(stamp){return stamp?new Date(stamp*1000).toLocaleString('zh-CN',{month:'numeric',day:'numeric',hour:'2-digit',minute:'2-digit'}):'尚未获取'}
function shopCount(n){return n==null?'—':Number(n).toLocaleString('zh-CN')}
function marketStatus(a){return '<div class="shopFresh"><small><span class="liveDot '+(!a||a.stale?'stale':'')+'"></span>'+(!a||a.players==null?'在线数据暂无':a.stale?'上次成功 · ':'更新于 ')+esc(shopStamp(a?.checked))+'</small><button data-shop-refresh>刷新</button></div>'}
function marketChart(a){
 const points=a?.history||[]
 if(!points.length)return '<p>暂无有效采样。打开详情或收藏后开始记录在线人数。</p>'
 const first=points[0].stamp,last=points.at(-1).stamp,lo=0,hi=Math.max(1,...points.map(v=>v.players)),width=310
 const coords=points.map(v=>[39+(last===first?125:(v.stamp-first)/(last-first)*260),9+80*(1-v.players/hi)])
 const path=coords.map((p,i)=>(i&&points[i].stamp-points[i-1].stamp<=7200?'L':'M')+p.map(n=>n.toFixed(1)).join(' ')).join(' ')
 const short=n=>n>=100000?(n/10000).toFixed(0)+'万':n>=1000?(n/1000).toFixed(1)+'k':String(n)
 return '<svg class="marketChart" viewBox="0 0 '+width+' 112" role="img" aria-label="最近七天 PlayLog 采集的 Steam 在线人数">'+[0,.5,1].map(t=>'<line class="gridline" x1="39" x2="300" y1="'+(9+80*t)+'" y2="'+(9+80*t)+'"/><text x="1" y="'+(13+80*t)+'">'+esc(short(Math.round(hi*(1-t))))+'</text>').join('')+'<path d="'+path+'" stroke="currentColor" stroke-width="2" fill="none" stroke-linecap="round"/>'+coords.map((p,i)=>'<circle cx="'+p[0]+'" cy="'+p[1]+'" r="2.1" fill="currentColor"><title>'+esc(shopStamp(points[i].stamp)+' · '+shopCount(points[i].players))+'</title></circle>').join('')+'<text x="39" y="107">'+esc(shopDate(first))+'</text><text x="300" y="107" text-anchor="end">'+esc(shopDate(last))+'</text></svg><small>每小时已观测最高值；缺失时段不连线。仅 PlayLog 自开始采样的记录。</small>'
}
function reviewFresh(s){
 const label=(r,stale)=>r?.checked?(stale?'上次成功 ':'更新于 ')+esc(shopStamp(r.checked)):'尚未获取'
 return '<small class="reviewFresh">总体 · '+label(s.rating,s.ratingStale)+'<br>近30天 · '+label(s.recent,s.recentStale)+'</small>'
}
function marketOverview(s){
 return '<div class="shopMetrics">'+shopMetric(shopCount(s.players?.players),'当前在线（Steam）')+shopMetric(shopRate(s.rating),'Steam 总体好评率')+shopMetric(shopRate(s.recent),'近30天好评率')+shopMetric(shopCount(s.players?.peak24),'24小时采样峰值')+'</div>'+marketStatus(s.players)+reviewFresh(s)
}
function marketData(s){
 return '<h2>Steam 在线人数</h2><div class="shopMetrics">'+shopMetric(shopCount(s.players?.players),'当前在线')+shopMetric(shopCount(s.players?.peak24),'24小时采样峰值')+shopMetric(shopCount(s.players?.peak7),'7天采样峰值')+shopMetric(shopCount(s.players?.history?.length),'小时采样点')+'</div>'+marketStatus(s.players)+'<div class="shopMetrics">'+shopMetric(shopRate(s.rating),'Steam 总体好评率')+shopMetric(shopRate(s.recent),'近30天好评率')+'</div>'+reviewFresh(s)+marketChart(s.players)
}
function panel(html){return '<section class="shopPanel detailPanel">'+html+'</section>'}
function shopNews(){
 const s=shopState
 if(s.newsError)return '<p>'+esc(s.newsError)+'</p><button data-news-retry>重试</button>'
 if(!s.news)return '<p>正在加载 Steam 公告…</p>'
 return '<small>更新于 '+esc(shopStamp(s.news.checked))+'</small>'+s.news.entries.map(n=>'<a class="shopNews" href="'+esc(n.url)+'" rel="noopener noreferrer" target="_blank"><strong>'+esc(n.title)+'</strong><small>'+esc(n.source)+' · '+shopDate(n.date)+'</small>'+(n.excerpt?'<p>'+esc(n.excerpt)+'</p>':'')+'</a>').join('')+(s.news.entries.length?'':'<p>暂无公告。</p>')
}
function shopLinks(g){
 return '<a class="shopLink" href="https://store.steampowered.com/recommended/morelike/app/'+g.id+'/" rel="noopener noreferrer" target="_blank">类似游戏 · Steam ↗</a>'+
 (g.dlc?.length?'<a class="shopLink" href="https://store.steampowered.com/dlc/'+g.id+'/" rel="noopener noreferrer" target="_blank">DLC 与扩展 · '+g.dlc.length+' 项 ↗</a>':'')+
 '<a class="shopLink" href="https://steamdb.info/app/'+g.id+'/" rel="noopener noreferrer" target="_blank">在 SteamDB 查看更多数据 ↗</a>'
}
function shopHistory(w){
 const rows=w?.history||[]
 if(!rows.length)return '<p>收藏后开始采集该地区的售价。暂无有效报价。</p>'
 const min=Math.min(...rows.map(x=>x.amount)),max=Math.max(...rows.map(x=>x.amount)),a=rows[0].stamp,b=rows.at(-1).stamp
 const points=rows.map((x,i)=>[12+(b===a?0:296*(x.stamp-a)/(b-a)),12+64*(max===min ? .5 :(max-x.amount)/(max-min))])
 const path=points.map((p,i)=>(i?'L':'M')+p.map(v=>v.toFixed(1)).join(' ')).join(' ')
 return '<div class="shopMetrics">'+shopMetric(w.price?.label||'—','最近报价')+shopMetric(w.lowest?.label||'—','已记录最低价')+'</div><svg class="priceChart" viewBox="0 0 320 88" role="img" aria-label="记录范围内的售价趋势，'+rows.length+' 个观测点"><path d="'+path+'" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>'+points.map(p=>'<circle cx="'+p[0]+'" cy="'+p[1]+'" r="2.4" fill="currentColor"/>').join('')+'</svg><section class="shopChartDates"><small>'+shopDate(a)+'</small><small>'+shopDate(b)+'</small></section><p>报价更新：'+esc(shopStamp(w.checked))+'。仅显示 PlayLog 已采集价格，不代表 Steam 全历史最低价。'+(w.failed?' 最近报价未获取成功，保留旧数据。':'')+'</p>'
}
function shopDetail(){
 const s=shopState,g=s.detail
 if(!g)return '<button data-shop-back>‹ 返回</button><p>'+(s.error?esc(s.error):'正在读取游戏详情…')+'</p>'+(s.error?'<button data-shop-retry>重试</button>':'')
 const screenshots=[g.image,...(g.shots||[])].filter(Boolean)
 const price='<div class="shopDetailPrice"><div><small>'+esc(shopRegions[s.region])+' · Steam 报价</small><div>'+shopPrice(g)+(g.original?'<span class="original"><s>'+esc(g.original)+'</s></span>':'')+'</div></div><a href="https://store.steampowered.com/app/'+g.id+'/" rel="noopener noreferrer" target="_blank">Steam 商店 ↗</a></div>'
 if(s.subpage){
  let info=''
  if(s.subpage==='完整简介')info='<p class="shopDescription">'+esc(g.full_description||g.description||'暂无简介')+'</p>'
  if(s.subpage==='游戏特性')info='<div class="shopLabelRow">'+(g.features||[]).map(v=>'<span>'+esc(v)+'</span>').join('')+'</div><h2>支持语言</h2><p>'+esc(g.languages||'Steam 暂未提供')+'</p>'
  if(s.subpage==='系统配置')info=(g.requirements||[]).map(([title,desc])=>'<h2>'+esc(title)+'</h2><p class="shopDescription">'+esc(desc)+'</p>').join('')||'<p>Steam 暂未提供系统配置。</p>'
  if(s.subpage==='游戏公告')info=shopNews()
  return '<button class="backLink" data-shop-sub-back>‹ '+esc(g.name)+'</button><h1>'+esc(s.subpage)+'</h1>'+panel(info)
 }
 let html='<button class="backLink" data-shop-back>‹ 返回</button><div class="shopGallery">'+screenshots.map(src=>'<img class="galleryArt" loading="lazy" src="'+esc(src)+'" alt="">').join('')+'</div><div class="shopMetaHero"><h1 class="shopTitle">'+esc(g.name)+'</h1>'+price+'<div class="shopLabelRow">'+[...(g.genres||[]).slice(0,4),...(g.capabilities||[]).slice(0,4)].map(v=>'<span>'+esc(v)+'</span>').join('')+'</div><section class="shopActions"><button class="'+(s.watch?'':'primary')+'" data-shop-follow '+(!s.watchReady||s.followBusy?'disabled':'')+'>'+(s.watch?'已收藏 · 取消追踪':'收藏并追踪')+'</button>'+(shopOwned(g.id)?'<small class="owned">已入库</small>':'')+'</section></div>'
 if(s.error)html+='<p role="alert">'+esc(s.error)+'</p>'
 html+='<div class="shopTabs detailTabs">'+['概览','数据','评测','我的数据'].map(p=>'<button data-shop-pane="'+p+'" aria-pressed="'+(s.pane===p)+'">'+p+'</button>').join('')+'</div>'
 if(s.pane==='概览'){
  html+='<div data-market-live>'+marketOverview(s)+'</div>'
  html+=panel('<div class="shopSection"><h2>游戏简介</h2><button data-shop-sub="完整简介">全文 ›</button></div><p class="shopDescription">'+esc(g.description||'暂无简介')+'</p>'+
  [['发行日期',g.release],['开发商',g.developers],['发行商',g.publishers],['类型',(g.genres||[]).join(' · ')],['支持系统',(g.systems||[]).join(' / ')],['发售状态',g.coming_soon==null?'':g.coming_soon?'即将推出':'已发行'],['游戏模式',(g.capabilities||[]).join(' · ')||'Steam 未标注']].filter(x=>x[1]).map(([k,v])=>'<div class="shopInfo"><small>'+k+'</small><span>'+esc(v)+'</span></div>').join(''))
  html+=panel('<h2>更多游戏资料</h2>'+['游戏特性','系统配置','游戏公告'].map(v=>'<button class="row" data-shop-sub="'+v+'">'+v+' <span>›</span></button>').join('')+shopLinks(g))
 }else if(s.pane==='数据'){
  html+=panel('<div data-market-live>'+marketData(s)+'</div>')+panel('<h2>地区价格趋势</h2>'+ (s.watch?shopHistory(s.watch):'<p>收藏后开始持续追踪当前地区价格。</p>'))+
   panel('<h2>其他指标</h2><div class="shopMetrics">'+shopMetric(shopCount(g.achievement_total),'Steam 成就数')+shopMetric(g.metacritic==null?'—':g.metacritic+'/100','Metacritic')+'</div><small>商店资料更新于 '+esc(shopStamp(g.checked))+'</small>'+shopLinks(g))
 } else if(s.pane==='评测'){
  const r=s.reviews
  html+='<section class="shopFilters"><label>语言<select '+((s.busy||s.followBusy)?'disabled':'')+' data-shop-filter="language"><option value="all">全部</option><option value="schinese" '+(s.language==='schinese'?'selected':'')+'>简体中文</option></select></label><label>排序<select '+((s.busy||s.followBusy)?'disabled':'')+' data-shop-filter="order"><option value="0">有帮助</option><option value="1" '+(s.order==='1'?'selected':'')+'>最新</option></select></label><label>评价<select '+((s.busy||s.followBusy)?'disabled':'')+' data-shop-filter="kind"><option value="0">全部</option><option value="1" '+(s.kind==='1'?'selected':'')+'>好评</option><option value="2" '+(s.kind==='2'?'selected':'')+'>差评</option></select></label></section>'
  html+='<div class="shopFresh"><small>'+esc(r?.checked?'评测更新于 '+shopStamp(r.checked):'评测尚未获取')+'</small><button data-shop-review-retry '+(s.busy?'disabled':'')+'>刷新评测</button></div>'
  if(r?.count!=null)html+='<div class="shopMetrics">'+shopMetric(shopRate(r),'好评率')+shopMetric(r.count.toLocaleString('zh-CN'),'评测数')+'</div>'
  html+=r?r.entries.map(x=>'<article class="shopReview"><strong class="'+(x.positive?'owned':'')+'">'+(x.positive?'推荐':'不推荐')+'</strong><small> · '+shopDate(x.created)+(x.minutes==null?'':' · 评测时 '+fmt(x.minutes*60))+'</small><div class="shopDescription">'+esc(x.text)+'</div><small>'+(x.helpful??0)+' 人觉得有用</small></article>').join('')||'<p>暂无符合条件的评测</p>':s.reviewError?'<p>'+esc(s.reviewError)+' <button data-shop-review-retry>重试</button></p>':'<p>正在读取评测…</p>'
  if(r?.cursor&&r.entries.length)html+='<button data-shop-more '+((s.busy||s.followBusy)?'disabled':'')+'>更多评测</button>'
 } else {
  const entries=Object.values(state.data).filter(x=>!x.deleted),identity=gameIdentity(entries),all=entries.filter(x=>x.platform==='Steam'&&identity.appID(x)===String(g.id)),versions=all.filter(x=>x.kind==='library'),sessions=all.filter(x=>x.kind!=='library')
  html+='<div class="shopMetrics">'+shopMetric(fmt(total(sessions)),'本地记录')+shopMetric(sessions.length,'游玩场次')+'</div>'
  if(versions.length){
   const activity=steamActivityIndex(state.steamActivity)
   html+='<h2>Steam 平台游玩数据</h2>'+versions.map(v=>{
    const observation=steamObservation(v,activity),minutes=observation?observation.minutes:v.minutes
    return panel('<strong>'+esc(v.account||'Steam')+'</strong><div class="shopMetrics">'+shopMetric(minutes==null?'未提供':fmt(minutes*60),'累计时长')+shopMetric(observation?.recentMinutes==null?'未提供':fmt(observation.recentMinutes*60),'平台近两周')+'</div><div class="shopInfo"><span>平台最后游玩</span><strong>'+esc(observation?.lastPlayed?shopDate(observation.lastPlayed):'未提供')+'</strong></div><small>'+(observation?'截至 '+esc(shopStamp(observation.synced))+(observation.failed?' · 最近同步失败':observation.automatic?'':' · 自动同步暂停'):'暂无平台活动快照')+'</small>')
   }).join('')
  }
  else html+='<p>登录账号同步游戏库后可查看平台累计时长。</p>'
  html+='<p>平台累计时长不与本地记录相加。</p>'
 }
 return html
}
function shopUnread(a){return (a?.unread||0)+(a?.releaseUnread||0)}
function shopResult(rows,empty,missing='商店暂未提供此分类。'){
 const s=shopState
 if(!s.loaded||s.busy||s.error)return ''
 if(!Array.isArray(rows))return '<p>'+missing+'</p>'
 return rows.map(g=>shopCard(g,true)).join('')||'<p>'+empty+'</p>'
}
function paintShop(){
 const root=shopRoot();if(!root)return
 ensureShopScope()
 const s=shopState,field=root.querySelector?.('#shopSearch input'),focused=field&&document.activeElement===field
 document.querySelector('nav').hidden=Boolean(s.id)
 if(!archiveCredential()){root.innerHTML='<h1>发现</h1><p>连接个人服务器后，即可浏览 Steam 商店及跨端收藏。未连接时仍可使用本机游戏库与足迹。</p><button class="primary" data-tab="3">前往我的</button>';return}
 if(typeof archiveMismatch!=='undefined'&&archiveMismatch){root.innerHTML='<h1>发现</h1><p>档案连接已变更，请先确认同步。</p><button data-tab="3">前往我的</button>';return}
 if(s.id){root.innerHTML=shopDetail();return}
 let html='<div class="shopHeading"><h1>发现</h1><select aria-label="Steam 商店地区" data-shop-region>'+Object.entries(shopRegions).map(([r,label])=>'<option value="'+r+'" '+(s.region===r?'selected':'')+'>'+label+'</option>').join('')+'</select></div><div class="shopTabs">'+['推荐','榜单','收藏','提醒'].map(p=>'<button data-shop-mode="'+p+'" aria-pressed="'+(s.mode===p)+'">'+p+(p==='提醒'&&shopUnread(s.alerts)?' · '+shopUnread(s.alerts):'')+'</button>').join('')+'</div>'
 if(!s.error)html+='<div class="shopSearchMeta"><small>'+(s.mode==='收藏'||s.mode==='提醒'?'服务器追踪数据':'Steam 商店数据可能缓存')+'</small><button data-shop-retry '+(s.busy||s.seenBusy?'disabled':'')+'>刷新</button></div>'
 if(s.error)html+='<div class="prefBlock" role="alert"><p>'+esc(s.error)+'</p><button data-shop-retry>重试</button></div>'
 if(s.mode==='收藏'){
  const rows=s.watches.filter(w=>!s.watchFilter||w.region===s.watchFilter)
  html+='<p>服务器定时检查地区售价与发行状态。</p><select aria-label="收藏地区" data-watch-region><option value="">全部地区</option>'+Object.entries(shopRegions).map(([r,label])=>'<option value="'+r+'" '+(s.watchFilter===r?'selected':'')+'>'+label+'</option>').join('')+'</select>'+rows.map(w=>shopCard({id:w.appid,name:w.name,image:w.image,price:w.price?.label},true).replace('data-shop-game="'+w.appid+'"','data-shop-game="'+w.appid+'" data-shop-entry-region="'+esc(w.region)+'"').replace('</button>','<small>'+(typeof watchCaption==='function'?esc(watchCaption(w)):esc(shopRegions[w.region])+(w.comingSoon===true?' · 即将发行 '+esc(w.release||'日期待定'):'')+(w.failed?' · 报价未更新':''))+'</small></button>')).join('')+(rows.length||!s.loaded||s.busy||s.error?'':'<p>该地区暂无收藏。</p>')
 } else if(s.mode==='提醒'){
  html+=(shopUnread(s.alerts)?'<button data-shop-seen '+(s.seenBusy?'disabled':'')+'>全部标为已读</button>':'')+(s.alerts?.releases||[]).map(a=>'<button class="row shopAlert" data-shop-game="'+a.appid+'" data-shop-entry-region="'+esc(a.region)+'"><div><strong>'+esc(a.name)+'</strong><small>'+esc(shopRegions[a.region])+' · '+shopDate(a.stamp)+(a.seen?'':' · 未读')+'</small></div><span class="owned">已发行</span></button>').join('')+(s.alerts?.entries||[]).map(a=>'<button class="row shopAlert" data-shop-game="'+a.appid+'" data-shop-entry-region="'+esc(a.region)+'"><div><strong>'+esc(a.name)+'</strong><small>'+esc(shopRegions[a.region])+' · '+shopDate(a.stamp)+(a.seen?'':' · 未读')+'</small></div><span class="owned">'+esc(shopMoney(a.old,a.currency))+' → '+esc(a.label)+'</span></button>').join('')+((!s.loaded||s.busy||s.error||s.alerts?.entries?.length||s.alerts?.releases?.length)?'':'<p>暂无追踪提醒。</p>')
 } else {
  html+='<form id="shopSearch"><input type="search" name="q" value="'+esc(s.searchDraft)+'" maxlength="120" aria-label="搜索 Steam 游戏" placeholder="搜索 Steam 游戏"><button type="submit">搜索</button></form><div class="shopSearchMeta"><small>Steam · '+esc(shopRegions[s.region])+' · 地区报价</small>'+'<button type="button" data-shop-clear>清除搜索</button>'+'</div>'
  if(s.query||s.mode==='榜单'){
   if(s.query)html+='<h2>搜索：'+esc(s.query)+'</h2>'
   if(!s.query)html+='<div class="shopTabs shopBoards">'+['热销','特惠','新品','即将推出','关注在线'].map(p=>'<button data-shop-group="'+p+'" aria-pressed="'+(s.group===p)+'">'+p+'</button>').join('')+'</div>'
   if(!s.query&&s.group==='关注在线'){
    html+='<p>按已收藏游戏最近一次 Steam 在线数据排序；非全站排行。</p>'+s.followed.map(g=>shopCard({id:g.appid,name:g.name,image:g.image,price:shopCount(g.players)+' 在线'},true).replace('</button>','<small>'+esc(g.stale?'上次成功':'更新于')+' '+esc(shopStamp(g.checked))+'</small></button>')).join('')+(s.followed.length||!s.loaded||s.busy||s.error?'':'<p>尚无关注游戏。</p>')+'<a class="shopLink" href="https://store.steampowered.com/charts/mostplayed" target="_blank" rel="noopener noreferrer">Steam 官方全站在线排行 ↗</a>'
   }else{
    const result=s.groups[s.query?'搜索':s.group]
    if(!s.busy&&!s.error&&Array.isArray(result))html+='<p role="status">显示 '+result.length+' 款游戏'+(result.length===60?'（最多 60 款）':'')+'</p>'
    html+=shopResult(result,s.query?'没有匹配的游戏，试试其他关键词。':'该分类暂无游戏。')
   }
  }else if(s.loaded&&!s.busy&&!s.error)for(const name of ['特惠','热销','新品','即将推出']){
   const items=s.groups[name];html+='<section class="shopSection"><h2>'+name+'</h2><button data-shop-group="'+name+'">更多 ›</button></section><div class="storeGrid">'+(items?.length?items.slice(0,4).map(g=>shopCard(g)).join(''):'')+'</div>'+(!items?'<p>商店暂未提供此分类。</p>':items.length?'':'<p>该分类暂无游戏。</p>')
  }
 }
 if(s.busy)html+='<p role="status" aria-live="polite">正在读取 Steam 数据…</p>'
 root.innerHTML=html
 if(focused){const next=root.querySelector?.('#shopSearch input');next?.focus();if(next&&field.selectionStart!=null)next.setSelectionRange?.(field.selectionStart,field.selectionEnd)}
}
async function loadShop(){
 ensureShopScope()
 const s=shopState,e=++shopEpoch
 s.busy=true;s.loaded=false;s.error='';s.groups={};s.watches=[];if(s.mode==='提醒')s.alerts=null;s.followed=[];s.seenBusy=false;paintShop()
 if(!archiveCredential()||(typeof archiveMismatch!=='undefined'&&archiveMismatch)){s.busy=false;return}
 try{
  if(s.mode==='收藏'){const rows=await shopAPI('/watch/list');if(shopAlive(e))s.watches=rows}
  else if(s.mode==='提醒'){const a=await shopAPI('/watch/alerts');if(shopAlive(e))s.alerts=a}
  else if(s.mode==='榜单'&&s.group==='关注在线'&&!s.query){const list=await shopAPI('/store/followed');if(shopAlive(e))s.followed=list}
  else {const groups=await shopAPI(shopURL('/store/browse',{region:s.region,q:s.query}));if(shopAlive(e))s.groups=groups}
 }catch(err){if(shopAlive(e))s.error=err.message}
 finally{if(shopAlive(e)){s.loaded=!s.error;s.busy=false;paintShop()}}
}
async function openShop(id,region=shopState.region){
 ensureShopScope()
 const s=shopState,e=++shopEpoch
 if(!s.id)s.returnRegion=s.region
 s.seenBusy=false;s.id=Number(id);s.region=region;s.pane='概览';s.subpage='';s.news=null;s.newsError='';s.detail=s.watch=s.reviews=s.rating=s.players=s.recent=null;s.reviewError='';s.ratingAttempt=Date.now()/1000;s.ratingStale=false;s.recentStale=false;s.error='';s.busy=true;s.watchReady=false;s.followBusy=false;s.language='all';s.kind='0';s.order='0'
 paintShop();scrollTo(0,0)
 const params={id:s.id,region:s.region}
 // Independent sources: review or player-count failures don't hide the shop game.
 const requests=[
  ['/store/details','detail',params],['/watch/item','watch',params],
  ['/store/activity','players',{id:s.id}],['/store/reviews','reviews',{id:s.id}],['/store/reviews','recent',{id:s.id,days:30,order:1}]
 ]
 const run=async([path,key,q])=>{
  try{const value=await shopAPI(shopURL(path,q));if(shopAlive(e)){s[key]=value;if(key==='reviews'){s.rating=value;s.ratingStale=false}if(key==='recent')s.recentStale=false;if(key==='watch')s.watchReady=true;paintShop()}}
  catch(err){if(shopAlive(e)){if(key==='reviews'){s.reviewError=err.message;s.ratingStale=true}else if(key==='recent')s.recentStale=true;else if(key==='detail'||key==='watch')s.error=err.message;paintShop()}}
 }
 await Promise.allSettled(requests.slice(0,3).map(run))
 if(shopAlive(e))await Promise.allSettled(requests.slice(3).map(run))
 if(shopAlive(e)){s.busy=false;paintShop()}
}
async function shopReviews(append=false){
 const s=shopState;if(s.busy||s.followBusy)return;const e=++shopEpoch,old=s.reviews,cursor=append?old?.cursor:'*'
 s.busy=true;s.error='';s.reviewError='';if(!append)s.reviews=null;paintShop()
 try{
  const res=await shopAPI(shopURL('/store/reviews',{id:s.id,language:s.language,order:s.order,kind:s.kind,cursor:cursor||'*'}))
  if(!shopAlive(e))return
  if(append&&old){
   const ids=new Set(old.entries.map(r=>r.id)),newRows=res.entries.filter(r=>{if(ids.has(r.id))return false;ids.add(r.id);return true})
   s.reviews={...old,entries:[...old.entries,...newRows],cursor:newRows.length&&res.cursor!==cursor?res.cursor:null}
  }else {s.reviews=res;if(s.language==='all'&&s.kind==='0'&&res.count!=null&&(!s.rating?.checked||res.checked>=s.rating.checked)){s.rating=res;s.ratingStale=false}}
 }catch(err){if(shopAlive(e)){s.error=err.message;s.reviewError=err.message}}
 finally{if(shopAlive(e)){s.busy=false;paintShop()}}
}
function mountDiscover(){
 if(!shopRoot())return
 ensureShopScope()
 if(!archiveCredential()){paintShop();return}
 if(shopState.id||shopState.busy||shopState.loaded)paintShop();else loadShop()
}
document.addEventListener('click',async e=>{
 const b=e.target.closest('button');if(!b||!shopRoot()?.contains(b))return
 const s=shopState
 if(b.dataset.shopGame){openShop(b.dataset.shopGame,b.dataset.shopEntryRegion||s.region);return}
 if(b.hasAttribute('data-shop-back')){s.id=null;if(s.returnRegion){s.region=s.returnRegion;s.returnRegion=null}shopEpoch++;if(s.fromLibrary){tab=1;detail=s.fromLibrary;s.fromLibrary=null;draw()}else loadShop();scrollTo(0,0);return}
 if(b.dataset.shopMode){s.mode=b.dataset.shopMode;s.query=s.searchDraft='';loadShop();return}
 if(b.dataset.shopGroup){s.group=b.dataset.shopGroup;s.mode='榜单';s.query=s.searchDraft='';loadShop();return}
 if(b.hasAttribute('data-shop-clear')){s.query=s.searchDraft='';loadShop();return}
 if(b.dataset.shopPane){s.pane=b.dataset.shopPane;paintShop();return}
 if(b.dataset.shopSub){s.subpage=b.dataset.shopSub;paintShop();scrollTo(0,0);if(s.subpage==='游戏公告'&&!s.news)loadNews();return}
 if(b.hasAttribute('data-shop-sub-back')){s.subpage='';paintShop();scrollTo(0,0);return}
 if(b.hasAttribute('data-news-retry')){loadNews();return}
 if(b.hasAttribute('data-shop-refresh')){refreshMarket(true);return}
 if(b.hasAttribute('data-shop-retry')){if(s.id)openShop(s.id);else loadShop();return}
 if(b.hasAttribute('data-shop-review-retry')){shopReviews();return}
 if(b.hasAttribute('data-shop-more')){shopReviews(true);return}
 if(b.hasAttribute('data-shop-follow')){
  if(!s.watchReady||s.followBusy)return
  if(s.watch&&!confirm('取消收藏并删除该游戏在此地区的价格追踪记录？'))return
  const epoch=shopEpoch;s.followBusy=true;paintShop()
  try{const result=await shopAPI(s.watch?'/watch/remove':'/watch/add',{id:s.id,region:s.region});if(shopAlive(epoch))s.watch=result?.appid?result:null}
  catch(err){if(shopAlive(epoch))s.error=err.message}
  finally{if(shopAlive(epoch)){s.followBusy=false;paintShop()}}
  return
 }
 if(b.hasAttribute('data-shop-seen')){
  if(s.seenBusy||s.busy)return
  const epoch=shopEpoch,through=Math.max(0,...(s.alerts?.entries||[]).map(a=>a.id)),release=Math.max(0,...(s.alerts?.releases||[]).map(a=>a.id))
  s.seenBusy=true;paintShop()
  try{if(through)await shopAPI('/watch/seen',{through});if(!shopAlive(epoch))return;if(release)await shopAPI('/watch/release-seen',{through:release});if(shopAlive(epoch))loadShop()}
  catch(err){if(shopAlive(epoch)){s.error=err.message;paintShop()}}
  finally{if(shopAlive(epoch)){s.seenBusy=false;paintShop()}}
 }
})
document.addEventListener('submit',e=>{
 if(e.target.id!=='shopSearch')return
 e.preventDefault();shopState.query=shopState.searchDraft=e.target.elements.q.value.trim().slice(0,120);loadShop()
})
document.addEventListener('input',e=>{if(e.target.form?.id==='shopSearch'&&e.target.name==='q')shopState.searchDraft=e.target.value})
document.addEventListener('change',e=>{
 const target=e.target
 if(target.hasAttribute('data-shop-region')){shopState.region=target.value;localStorage.shopRegion=target.value;shopState.groups={};loadShop()}
 if(target.hasAttribute('data-watch-region')){shopState.watchFilter=target.value;paintShop()}
 if(target.dataset.shopFilter){shopState[target.dataset.shopFilter]=target.value;shopReviews()}
})

async function loadNews(){
 const s=shopState,id=s.id,e=shopEpoch;s.newsError='';paintShop()
 try{const data=await shopAPI(shopURL('/store/news',{id}));if(shopAlive(e)&&id===s.id)s.news=data}
 catch(err){if(shopAlive(e)&&id===s.id)s.newsError=err.message}
 finally{if(shopAlive(e)&&s.subpage==='游戏公告')paintShop()}
}
async function refreshMarket(force=false){
 ensureShopScope()
 const s=shopState,id=s.id,e=shopEpoch
 if(!id||!shopRoot()||document.hidden||shopPolling||s.busy||s.subpage)return
 const poll={};shopPolling=poll
 const host=shopRoot().querySelector('[data-market-live]')
 if(host?.querySelector('[data-shop-refresh]'))host.querySelector('[data-shop-refresh]').disabled=true
 try{
  try{const result=await shopAPI(shopURL('/store/activity',{id}));if(shopAlive(e)&&s.id===id)s.players=result}
  catch(err){if(shopAlive(e)&&s.id===id)s.players={...s.players,stale:true}}
  if(shopAlive(e)&&s.id===id&&(force||!s.ratingAttempt||Date.now()/1000-s.ratingAttempt>=600)){
   s.ratingAttempt=Date.now()/1000
   for(const [key,query] of [['rating',{id}],['recent',{id,days:30,order:1}]]){
    try{const value=await shopAPI(shopURL('/store/reviews',query));if(shopAlive(e)&&s.id===id){s[key]=value;s[key+'Stale']=false}}
    catch{if(shopAlive(e)&&s.id===id)s[key+'Stale']=true}
   }
  }
 }
 finally{
  if(shopPolling===poll)shopPolling=null
  if(shopAlive(e)&&s.id===id&&!s.subpage){
   const current=shopRoot().querySelector('[data-market-live]')
   if(current)current.innerHTML=s.pane==='数据'?marketData(s):marketOverview(s)
  }
 }
}
setInterval(refreshMarket,90000)
document.addEventListener('visibilitychange',()=>{if(!document.hidden&&shopState.id&&(!shopState.players?.checked||Date.now()/1000-shopState.players.checked>90))refreshMarket()})

/* Today/library/detail presentation and shared session rows. */
function art(x){
 let c=x.title.codePointAt(0)%360
 const fallback=personalMetadata.get(personalKey(personalIdentity(x)))?.cover
 const cover=/^https:\/\//.test(x.cover)?x.cover:fallback
 return /^https:\/\//.test(cover)?'<img class="art" alt="" src="'+esc(cover)+'"'+(fallback&&fallback!==cover?' data-cover-fallback="'+esc(fallback)+'"':'')+'>':'<span class="art" style="background:linear-gradient(145deg,hsl('+c+' 62% 65%),hsl('+(c+55)+' 57% 32%))">'+esc([...x.title][0])+'</span>'
}
function rows(list){
 const stream=typeof appearance==='function'&&appearance().layout==='stream'
 let previous=''
 return list.map(x=>{
  const date=local(x.start).slice(0,10)
  const heading=stream&&date!==previous?'<h3 class="streamDate">'+esc(date)+'</h3>':''
  previous=date
  return heading+'<button class="row sessionRow" data-id="'+esc(x.id)+'">'+art(x)+'<div>'+esc(x.title)+'<small>'+esc(x.platform)+' · '+local(x.start).slice(5,16).replace('T',' ')+'</small><small>'+esc(x.achievement||x.note||x.device)+'</small></div><em>'+fmt(x.end-x.start)+'</em></button>'
 }).join('')||'<p>暂无记录，点右上角「＋ 记录」添加一次游玩。</p>'
}
function todayPage(list,games){
 const summary=todaySummary(list),today=summary.days[6].day,layout=typeof appearance==='function'?appearance().layout:'journal'
 const dashboard=layout==='arena'||layout==='studio',peak=Math.max(1,...summary.days.map(d=>d.seconds))
 const dateLabel=d=>(d.getMonth()+1)+'月'+d.getDate()+'日'
 const recorder='<div id="liveRecorder">'+recorderMarkup()+'</div>'
 const links='<div class="homeLinks"><button id="openReport">游玩统计 ›</button><button data-tab="7">年度游戏报告 ›</button></div>'
 const heading='<div class="pageHeading"><h1>今天</h1><small>'+today.getFullYear()+'年'+dateLabel(today)+' · 周'+'日一二三四五六'[today.getDay()]+'</small></div>'
 if(!list.length)return heading+recorder+'<div class="pageEmpty prefBlock"><h2>开始记录你的游玩</h2><p>'+(games.size?'游戏库已有 '+games.size+' 款游戏，尚无实际游玩记录。':'还没有游玩记录。')+'</p><div class="actionRow"><button class="primary" id="emptyAdd">记录第一场游玩</button>'+(localStorage.key?'':'<button data-tab="3">连接与导入 ›</button>')+'</div></div>'+(games.size?'<button class="row" data-tab="1"><div>游戏库<small>已入库 '+games.size+' 款</small></div>›</button>':'')+links
 const metrics=dashboard?'<div class="dashboardMetrics"><div><small>今日时长</small><strong>'+fmt(summary.today)+'</strong></div><div><small>近七天活跃</small><strong>'+summary.active+' 天</strong></div><div><small>游戏库</small><strong>'+games.size+' 款</strong></div></div>':'<div class="todayLead"><small>今日已记录</small><strong>'+fmt(summary.today)+'</strong></div>'
 const week='<div class="hero weeklyHero"><small>近七天 · '+dateLabel(summary.days[0].day)+' – '+dateLabel(today)+'</small><b>'+fmt(summary.seconds)+'</b>'+
 (summary.active?'<div class="bars todayBars" role="list" aria-label="近七天每日游玩时长">'+summary.days.map(({day,seconds},i)=>'<span role="listitem" aria-label="'+dateLabel(day)+' '+fmt(seconds)+'" title="'+dateLabel(day)+' '+fmt(seconds)+'"><i aria-hidden="true" class="'+(seconds?'':'barZero')+'" style="height:'+(seconds?Math.max(3,65*seconds/peak):2)+'px"></i><span aria-hidden="true"'+(i===6?' class="todayBarLabel"':'')+'>'+ (i===6?'今':'日一二三四五六'[day.getDay()])+'</span></span>').join('')+'</div>':'<p class="weekEmpty">近七天没有游玩记录</p>')+'</div>'
 return heading+metrics+recorder+week+'<div class="sectionHeading"><h2>最近游玩</h2><button data-tab="2">查看足迹 ›</button></div>'+rows(list.slice(0,6))+links
}
function detailRecordSeed(members){
 const chosen=chosenPersonalVersion(members)
 if(!chosen)return {}
 const matching=members.filter(row=>personalKey(personalIdentity(row))===chosen[0])
 const accounts=[...new Set(matching.map(row=>row.account).filter(Boolean))]
 return {...chosen[1],account:accounts.length===1?accounts[0]:''}
}
function platformSnapshot(row,activity){
 const observation=steamObservation(row,activity),minutes=observation?observation.minutes:row.minutes
 const time=value=>Number.isInteger(value)&&value>=0?fmt(value*60):'未提供'
 const account=row.account?(row.platform==='Steam'&&/^\d{17}$/.test(row.account)?'Steam 账号尾号 '+row.account.slice(-6):row.account):'未标记账号'
 return '<div class="prefBlock platformSnapshot"><h3>'+esc(row.platform)+' · '+esc(account)+'</h3><small>'+esc(row.title+(row.appId?' · '+row.appId:''))+'</small><dl class="snapshotMetrics"><div><dt>累计时长</dt><dd>'+time(minutes)+'</dd></div><div><dt>平台近两周</dt><dd>'+time(observation?.recentMinutes)+'</dd></div><div><dt>平台最后游玩</dt><dd>'+(Number.isFinite(observation?.lastPlayed)&&observation.lastPlayed>0?esc(local(observation.lastPlayed).slice(0,10)):'未提供')+'</dd></div></dl><small>'+(observation?(Number.isFinite(observation.synced)&&observation.synced>0?'截至 '+esc(local(observation.synced).replace('T',' ')):'同步时间未提供')+(observation.failed?' · 最近同步失败':observation.automatic?'':' · 自动同步暂停'):'暂无平台活动快照，累计为已保存的历史数据')+'</small></div>'
}
function gameDetailPage(members,identity,activity){
 const sessions=members.filter(row=>row.kind!=='library'),versions=members.filter(row=>row.kind==='library'),platforms=[...new Set(members.map(row=>row.platform))]
 const eligible=[...new Map(versions.filter(x=>x.platform==='Steam'&&/^[0-9]{17}$/.test(x.account||'')&&/^[1-9][0-9]{0,9}$/.test(x.appId||'')).map(row=>[row.account+'/'+row.appId,row])).values()]
 const achievements=localStorage.key&&eligible.length?'<details id="gameAchievements"><summary>Steam 成就</summary><label>账号与游戏版本<select id="achievementAccount">'+eligible.map(x=>'<option value="'+esc(x.account+'/'+x.appId)+'">'+esc('Steam · '+x.account.slice(-6)+' · '+x.title+' · '+x.appId)+'</option>').join('')+'</select></label><div id="achievementEntries" aria-live="polite"></div></details>':''
 const storeProducts=[...new Map(members.filter(row=>row.platform==='Steam'&&/^[1-9][0-9]{0,9}$/.test(identity.appID(row))).map(row=>[identity.appID(row),row])).entries()]
 const storeLinks=localStorage.key?storeProducts.map(([id,row])=>'<button data-open-store="'+id+'">Steam 商店 · '+esc(row.title+' · '+id)+' ›</button>').join(''):''
 const minutes=platformMinutes(members,activity),known=knownPlatformMinutes(members,activity),cover=members.find(row=>row.cover)||members[0]
 return '<button class="detailBack" data-tab="1">‹ 游戏库</button><div class="gameDetailIntro">'+art(cover)+'<div><h1>'+esc(identity.title(members))+'</h1><p>'+esc(platforms.join(' / '))+'</p></div></div>'+
 '<div class="gameDetailMetrics"><div><small>PlayLog 实际记录</small><strong>'+(sessions.length?fmt(total(sessions)):'暂无记录')+'</strong><small>'+sessions.length+' 场 · 重叠只计一次</small></div><div><small>平台累计'+(known.length>1?'（最长）':'')+'</small><strong>'+(minutes===null?'未提供':fmt(minutes*60))+'</strong><small>不与实际记录相加</small></div></div>'+
 '<div class="actionRow detailActions"><button class="primary" id="detailAdd">添加游玩记录</button><button data-group-page>版本管理 ›</button></div>'+
 profilePanel(members)+
 '<div class="sectionHeading"><h2>平台账号数据</h2></div>'+(steamActivityError?'<p>平台活动暂时无法刷新，显示已保留的快照或未提供。</p>':'')+
 (versions.length?versions.map(row=>platformSnapshot(row,activity)).join(''):'<p>暂无已导入的平台账号数据。</p>')+achievements+metadataPanel(members)+(storeLinks?'<div class="actionRow detailActions">'+storeLinks+'</div>':'')+
 '<div class="sectionHeading"><h2>游玩记录</h2><small>'+sessions.length+' 场</small></div>'+(sessions.length?rows(sessions):'<div class="pageEmpty prefBlock"><p>还没有实际游玩记录。可通过上方按钮添加。</p></div>')
}
function libraryPage(archive,games,identity,activity){
   const platforms=[...new Set(archive.map(x=>x.platform))].sort()
   if(shelfPlatform&&!platforms.includes(shelfPlatform))platforms.push(shelfPlatform)
   const filtered=[...identity.groups(archive.filter(x=>!shelfPlatform||x.platform===shelfPlatform))].filter(([,rows])=>personalMatches(rows))
   filtered.sort((a,b)=>{
    let diff=shelfOrder==='platform'?(platformMinutes(b[1],activity)??-1)-(platformMinutes(a[1],activity)??-1):shelfOrder==='tracked'?total(b[1])-total(a[1]):shelfOrder==='platformRecent'?(steamRecentMinutes(b[1],activity)??-1)-(steamRecentMinutes(a[1],activity)??-1):shelfOrder==='recent'?lastGameActivity(b[1],activity)-lastGameActivity(a[1],activity):0
    return diff||identity.title(a[1]).localeCompare(identity.title(b[1]),'zh-CN')
   })
   const choices=[['recent','最近活动'],['platform','平台时长'],['platformRecent','平台近两周'],['tracked','记录时长'],['title','名称']]
   const searchText=(g)=>[identity.title(g),...g.map(r=>r.title+' '+r.platform)].join(' ')
   const matched=filtered.filter(([,g])=>shelfSearchMatches(searchText(g))).length
   return '<div class="pageHeading"><h1>游戏库</h1><button id="toggleShelf" aria-label="切换到'+(shelfGrid?'列表':'封面墙')+'">'+(shelfGrid?'列表':'封面墙')+'</button></div>'+
    '<div class="librarySearch"><input type="search" aria-label="搜索游戏或平台" placeholder="搜索游戏或平台" id="q" value="'+esc(query)+'"><button id="clearShelfSearch"'+(query?'':' hidden')+' aria-label="清除搜索">清除</button></div>'+
    '<div class="shelfTools shelfFilterGrid"><select id="shelfPlatform" aria-label="平台"><option value="">全部平台</option>'+platforms.map(p=>'<option value="'+esc(p)+'" '+(p===shelfPlatform?'selected':'')+'>'+esc(p)+'</option>').join('')+'</select><select id="shelfOrder" aria-label="排序">'+choices.map(([key,label])=>'<option value="'+key+'" '+(key===shelfOrder?'selected':'')+'>'+label+'</option>').join('')+'</select></div>'+personalOptions()+
    '<div class="libraryActions"><small id="shelfResultCount" role="status" aria-live="polite">'+matched+' / '+games.size+' 款</small><button data-shelf-page>收藏夹</button><button data-group-page>版本管理</button></div>'+
    (archive.length?'<div class="pageEmpty prefBlock" id="shelfNoResults"'+(matched?' hidden':'')+'><h2>没有匹配的游戏</h2><p>尝试修改搜索词或筛选条件。</p><button class="primary" id="clearShelfFilters">清除筛选</button></div>':'<div class="pageEmpty prefBlock"><h2>游戏库还是空的</h2><p>添加一次游玩记录，或通过「我的」连接并导入游戏。</p><div class="actionRow"><button class="primary" id="emptyAdd">添加游玩记录</button><button data-tab="3">连接与导入 ›</button></div></div>')+
    '<div class="'+(shelfGrid?'tiles':'shelfList')+'" id="shelfResults" data-total="'+games.size+'">'+filtered.map(([id,g])=>{
    let t=identity.title(g),minutes=platformMinutes(g,activity),plays=g.filter(x=>x.kind!=='library')
    let meta=esc([...new Set(g.map(x=>x.platform))].join(' · '))+esc(profilesFor(g).some(p=>p.revision)?' · '+[...new Set(profilesFor(g).map(p=>p.status))].join(' / '):'')+' · '+(minutes!==null?(knownPlatformMinutes(g,activity).length>1?'平台最长 ':'平台 ')+fmt(minutes*60):plays.length?'记录 '+fmt(total(plays)):'已入库')
    const recent=steamRecentMinutes(g,activity),recentCount=g.filter(x=>steamObservation(x,activity)?.recentMinutes!=null).length
    const extra=(minutes!==null&&plays.length?'<small>记录 '+fmt(total(plays))+'</small>':'')+(recent!==null?'<small>Steam 近两周'+(recentCount>1?'最长 ':' ')+fmt(recent*60)+'</small>':'')
    return '<button class="'+(shelfGrid?'':'row')+'" data-game="'+esc(id)+'" data-search="'+esc(searchText(g))+'"'+(shelfSearchMatches(searchText(g))?'':' hidden')+'>'+art(g.find(x=>x.cover)||g[0])+'<div><strong>'+esc(t)+'</strong><small>'+meta+'</small>'+extra+'</div></button>'
   }).join('')+'</div>'
}
function versionGroupPage(archive){
 const identity=gameIdentity(archive,currentGameGroups()),items=identity.groups(archive)
 const candidates=[...items].filter(([id,rows])=>rows.some(r=>identity.member(r))).sort((a,b)=>identity.title(a[1]).localeCompare(identity.title(b[1]),'zh-CN'))
 const active=currentGameGroups()
 return '<button data-tab="1">‹ 游戏库</button><h1>版本管理</h1><p>将同一款游戏的多个平台版本合并为一个档案，原始记录、账号及成就不会改变。</p>'+
 (active.length?'<div class="prefBlock"><h2>已合并</h2>'+active.map(g=>'<div class="row"><div>'+esc(g.title)+'<small>'+g.members.length+' 个版本 · '+esc([...new Set(g.members.map(m=>m.platform))].join(' / '))+'</small></div><button data-unmerge="'+esc(g.id)+'">解除合并</button></div>').join('')+'</div>':'')+
 '<h2>合并游戏版本</h2><input type="search" id="groupQuery" aria-label="搜索游戏" placeholder="搜索游戏" value="'+esc(groupQuery)+'"><div class="prefBlock">'+candidates.map(([id,rows])=>'<button class="row groupChoice" data-group-choice="'+esc(id)+'" data-group-search="'+esc([identity.title(rows),...rows.map(r=>r.title+' '+r.platform)].join(' '))+'" aria-pressed="'+groupSelected.has(id)+'">'+art(rows.find(r=>r.cover)||rows[0])+'<div>'+esc(identity.title(rows))+'<small>'+esc([...new Set(rows.map(r=>r.platform))].join(' · '))+'</small></div><strong>'+(groupSelected.has(id)?'✓':'○')+'</strong></button>').join('')+'</div><button class="primary" id="mergeVersions" '+(groupSelected.size<2||groupSaving?'disabled':'')+'>合并所选版本 ('+groupSelected.size+')</button><p>仅支持带平台商品 ID 的版本；不同账号的累计时长仍独立显示。</p>'
}
function shelfSearchMatches(text){return text.toLowerCase().includes(query.trim().toLowerCase())}
function filter(){
 let matched=0
 document.querySelectorAll('#shelfResults [data-search]').forEach(b=>{b.hidden=!shelfSearchMatches(b.dataset.search);if(!b.hidden)matched++})
 const count=$('#shelfResultCount'),results=$('#shelfResults'),empty=$('#shelfNoResults'),clear=$('#clearShelfSearch')
 if(count&&results)count.textContent=matched+' / '+results.dataset.total+' 款'
 if(empty)empty.hidden=matched>0
 if(clear)clear.hidden=!query
}

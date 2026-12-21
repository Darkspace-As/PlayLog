function playable(x){
 return x&&!x.deleted&&x.kind!=='library'&&Number.isFinite(x.start)&&Number.isFinite(x.end)&&x.start>=0&&x.end>x.start
}
// Build the interval union once for a calendar or rolling report. Query each
// local-day boundary against the sorted disjoint intervals rather than
// re-filtering and sorting the entire history for every cell.
function mergedPlayIntervals(rows){
 const merged=[]
 for(const x of rows.filter(playable).sort((a,b)=>a.start-b.start)){
  const last=merged[merged.length-1]
  if(last&&x.start<=last[1])last[1]=Math.max(last[1],x.end)
  else merged.push([x.start,x.end])
 }
 return merged
}
function intervalSeconds(merged,a=0,b=Infinity){
 if(!(b>a))return 0
 let lo=0,hi=merged.length,sum=0
 // First interval with end > a; intervals are sorted and non-overlapping.
 while(lo<hi){const mid=Math.floor((lo+hi)/2);if(merged[mid][1]<=a)lo=mid+1;else hi=mid}
 for(let i=lo;i<merged.length&&merged[i][0]<b;i++){
  const [start,end]=merged[i];sum+=Math.min(end,b)-Math.max(start,a)
 }
 return sum
}
function total(rows,a=0,b=Infinity){return intervalSeconds(mergedPlayIntervals(rows),a,b)}
// Calendar days, not fixed 86400-second buckets (DST and midnight aware).
function todaySummary(rows,anchor=new Date()){
 const d=new Date(anchor);d.setHours(0,0,0,0);d.setDate(d.getDate()-6)
 const merged=mergedPlayIntervals(rows)
 const days=Array.from({length:7},()=>{
  const day=new Date(d),a=+d/1000;d.setDate(d.getDate()+1)
  return {day,seconds:intervalSeconds(merged,a,+d/1000)}
 })
 return {days,today:days[6].seconds,seconds:days.reduce((sum,day)=>sum+day.seconds,0),active:days.filter(day=>day.seconds>0).length}
}
function calendarInterval(year,month){
 return {start:new Date(year,month??0,1),stop:month==null?new Date(year+1,0,1):new Date(year,month+1,1)}
}
// Zero-duration entries remain editable, but do not contribute to playtime.
function sessionTouches(x,a,b){
 return x&&!x.deleted&&x.kind!=='library'&&Number.isFinite(x.start)&&Number.isFinite(x.end)&&x.start>=0&&x.end>=x.start&&x.start<b&&(x.end>a||(x.end===x.start&&x.start===a))
}
function footprintRows(rows,platform='',query=''){
 const q=normalizedGameValue(query)
 return rows.filter(x=>x&&!x.deleted&&x.kind!=='library'&&(!platform||x.platform===platform)&&(!q||[x.title,x.device,x.platform].some(v=>normalizedGameValue(v).includes(q))))
}
let footprintPlatform='',footprintQuery='',footprintDraft='',footprintAll=false
function resetFootprint(){
 footprintPlatform=footprintQuery=footprintDraft='';footprintAll=false;period='month';anchor=new Date();windowDays=7;selectedBar=-1;sourceFilter=reportGame=''
}
function footprintPanel(list,context=list,day=''){
 const filtered=footprintRows(list,footprintPlatform,footprintQuery)
 const filtering=Boolean(footprintPlatform||footprintQuery)
 const clear='<button type="button" id="clearFootprint">清除筛选</button>'
 const empty=filtering?'<p>没有匹配的记录。请调整筛选条件。</p>':list.length?'<p>这段时间没有游玩记录。</p>':'<p>还没有游玩记录。<button id="emptyAdd" class="primary">添加游玩记录</button></p>'
 const results=g=>g.length?rows(g):empty
 if(day){
  const d=new Date(day+'T00:00:00'),a=d/1000;d.setDate(d.getDate()+1);const b=d/1000,g=filtered.filter(x=>sessionTouches(x,a,b))
  return '<button class="backLink" id="backStats">‹ 足迹</button><h1>当日足迹</h1><input type="date" aria-label="足迹日期" id="day" value="'+esc(day)+'"><h2>'+fmt(total(g,a,b))+' · '+g.length+' 场</h2><p>时长只计当天覆盖的部分（重叠不重复）；列表展示完整场次。</p>'+(filtering?'<p>当前筛选：'+esc([footprintPlatform,footprintQuery].filter(Boolean).join(' · '))+' '+clear+'</p>':'')+results(g)
 }
 const {start,stop}=calendarInterval(anchor.getFullYear(),period==='year'?null:anchor.getMonth())
 const a=start/1000,b=stop/1000
 const g=footprintAll?filtered:filtered.filter(x=>sessionTouches(x,a,b))
 const platforms=[...new Set(list.map(x=>x.platform).filter(Boolean))].sort()
 if(footprintPlatform&&!platforms.includes(footprintPlatform))platforms.push(footprintPlatform)
 return '<h1>足迹</h1>'+(typeof memoryPanel==='function'?memoryPanel(filtered):'')+'<form id="footprintSearchForm" class="footprintSearch"><input id="footprintQuery" type="search" maxlength="120" aria-label="搜索游戏、设备或平台" placeholder="搜索游戏、设备或平台" value="'+esc(footprintDraft)+'"><button type="submit">搜索</button></form><div class="footprintTools"><select id="footprintPlatform" aria-label="足迹平台"><option value="">全部平台</option>'+platforms.map(p=>'<option value="'+esc(p)+'" '+(footprintPlatform===p?'selected':'')+'>'+esc(p)+'</option>').join('')+'</select>'+clear+'</div>'+
 analytics(filtered,context)+'<div class="sectionHeading"><h2>游玩记录</h2><small role="status">'+g.length+' 场</small></div><div class="footprintScope"><button data-footprint-scope="period" aria-pressed="'+!footprintAll+'">当前'+(period==='year'?'年份':'月份')+'</button><button data-footprint-scope="all" aria-pressed="'+footprintAll+'">全部记录</button></div>'+(!footprintAll?'<small>与上方日历期间一致；列表保留完整场次。</small>':'<small>跨全部日期；上方日历仍仅统计当前期间。</small>')+results(g)
}
function report(rows,year,month,identityRows=rows){
 const {start,stop}=calendarInterval(year,month)
 const a=start/1000,b=stop/1000
 const list=rows.filter(x=>playable(x)&&x.start<b&&x.end>a)
 const merged=mergedPlayIntervals(list),days=[]
 for(let d=new Date(start);d<stop;){
  const day=new Date(d)
  d.setDate(d.getDate()+1)
  days.push({day,seconds:intervalSeconds(merged,day/1000,d/1000)})
 }
 const identity=gameIdentity(identityRows,currentGameGroups()),groups=identity.groups(list)
 const ranking=Array.from(groups,([id,g])=>({id,title:identity.title(g),platform:[...new Set(g.map(x=>x.platform))].join(" · "),seconds:total(g,a,b)})).sort((x,y)=>y.seconds-x.seconds)
 return {days,ranking,seconds:intervalSeconds(merged,a,b),active:days.filter(x=>x.seconds).length}
}
let period='month',anchor=new Date()
function analytics(list,context=list){
 const y=anchor.getFullYear(),m=period==='month'?anchor.getMonth():null
 const r=report(list,y,m,context),now=local(Date.now()/1000).slice(0,10)
 const label=y+' 年'+(m===null?'':' '+(m+1)+' 月')
 const cells=r.days.map(({day,seconds})=>{
  const date=local(day/1000).slice(0,10)
  const level=seconds?Math.min(4,Math.ceil(seconds/3600)):0
  return '<button data-date="'+date+'" aria-label="'+date+' '+fmt(seconds)+'" title="'+date+' '+fmt(seconds)+'" '+(date===now?'aria-current="date" ':'')+'class="level'+level+'">'+(m===null?'':day.getDate())+'</button>'
 }).join('')
 return (m!==null&&typeof monthPanel==='function'?monthPanel(list,anchor,r):'')+'<section class="period"><button data-move="-1" aria-label="上一期">‹</button><b>'+label+'</b><button data-move="1" aria-label="下一期">›</button><button data-period="toggle">'+(m===null?'按月':'按年')+'</button><button id="footprintToday">回到今天</button></section>'+
 '<h2>'+fmt(r.seconds)+' · '+r.active+' 天活跃</h2><div class="heat '+(m===null?'year':'month')+'">'+
 (m===null?'':'一二三四五六日'.split('').map(v=>'<small class="weekday">'+v+'</small>').join(''))+'<i></i>'.repeat(m===null?0:(r.days[0].day.getDay()+6)%7)+cells+'</div><small>颜色越深，记录越久 · 重叠只计一次 · 点按查看当日足迹</small>'+
 (r.ranking.length?'<h2>游戏排行</h2>'+r.ranking.map(x=>'<button class="row" data-game="'+esc(x.id)+'"><div>'+esc(x.title)+'<small>'+esc(x.platform)+'</small>'+'</div><em>'+fmt(x.seconds)+'</em></button>').join(''):'')
}

let windowDays=7,selectedBar=-1,sourceFilter='',reportGame=''
function rolling(rows,count,index=-1,source='',anchor=new Date(),identityRows=rows){
 const width=count===7?1:count/6
 const end=new Date(anchor)
 end.setHours(0,0,0,0)
 end.setDate(end.getDate()+1)
 const stamp=i=>new Date(end.getFullYear(),end.getMonth(),end.getDate()-count+i)/1000
 const active=rows.filter(x=>playable(x)&&(!source||x.platform===source))
 const merged=mergedPlayIntervals(active)
 const bars=Array.from({length:count/width},(_,i)=>{
  const a=stamp(i*width),b=stamp((i+1)*width)
  return {a,b,seconds:intervalSeconds(merged,a,b)}
 })
 const selected=bars[index]
 const a=selected?selected.a:stamp(0),b=selected?selected.b:stamp(count)
 const sessions=active.map(x=>({...x,start:Math.max(a,x.start),end:Math.min(b,x.end)})).filter(x=>x.end>x.start)
 const identity=gameIdentity(identityRows,currentGameGroups()),groups=identity.groups(sessions)
 const ranking=[...groups].map(([id,items])=>({id,title:identity.title(items),platform:[...new Set(items.map(x=>x.platform))].join(' · '),items,seconds:total(items)})).sort((l,r)=>r.seconds-l.seconds)
 let days=0
 for(let i=0;i<count;i++)if(intervalSeconds(merged,Math.max(a,stamp(i)),Math.min(b,stamp(i+1))))days++
 return {a,b,bars,days,ranking,seconds:intervalSeconds(merged,a,b),sessions}
}
function reportPanel(list,context=list){
 const r=rolling(list,windowDays,selectedBar,sourceFilter,new Date(),context)
 const date=t=>local(t).slice(5,10).replace('-','/')
 const top=Math.max(1,...r.bars.map(b=>b.seconds))
 const game=r.ranking.find(g=>g.id===reportGame)
 const heading='<button id="closeReport">‹ 今天</button><h1>游玩统计</h1>'
 const interval=local(r.a).slice(0,10)+' – '+local(r.b-1).slice(0,10)
 if(game)return '<button id="backReport">‹ 游玩统计</button><h1>'+esc(game.title)+'</h1><p>'+interval+' · '+fmt(game.seconds)+'</p><small>以下时长为所选区间内的实际重叠时长，各场可能重叠。</small>'+game.items.map(x=>'<div class="row"><div>'+esc(x.platform)+' · '+esc(x.device)+'<small>'+local(x.start).slice(5,16).replace("T"," ")+'</small></div>'+fmt(x.end-x.start)+'</div>').join('')
 return heading+'<section>'+[7,30,90].map(n=>'<button data-span="'+n+'" aria-pressed="'+(n===windowDays)+'" class="'+(n===windowDays?'primary':'')+'">近'+n+'天</button>').join('')+'</section><select aria-label="平台" id="sourceFilter"><option value="">全部平台</option>'+[...new Set(list.map(x=>x.platform))].map(p=>'<option '+(sourceFilter===p?'selected':'')+' value="'+esc(p)+'">'+esc(p)+'</option>').join('')+'</select><div class="hero">'+interval+'<b>'+fmt(r.seconds)+'</b>'+r.days+' 天活跃 · '+r.ranking.length+' 款游戏 · '+r.sessions.length+' 场<div class="bars reportBars">'+r.bars.map((x,i)=>'<button data-bar="'+i+'" aria-pressed="'+(selectedBar===i)+'" aria-label="'+date(x.a)+' 至 '+date(x.b-1)+' · '+fmt(x.seconds)+'"><i style="height:'+(4+88*x.seconds/top)+'px"></i>'+date(x.a)+'</button>').join('')+'</div></div><p>实际记录 · 重叠只计一次。每柱 '+(windowDays===7?1:windowDays/6)+' 天，点按筛选，再点取消。</p><h2>游戏排行</h2>'+(r.ranking.map(g=>'<button class="row" data-reportgame="'+esc(g.id)+'"><div>'+esc(g.title)+'<small>'+esc(g.platform)+'</small>'+'</div><em>'+fmt(g.seconds)+' ›</em></button>').join('')||'<p>这段时间没有游玩记录</p>')
}

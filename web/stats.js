function playable(x){
 return x&&!x.deleted&&x.kind!=='library'&&Number.isFinite(x.start)&&Number.isFinite(x.end)&&x.start>=0&&x.end>x.start
}
function total(rows,a=0,b=Infinity){
 let end=a,sum=0
 for(let x of rows.filter(playable).sort((x,y)=>x.start-y.start)){
  sum+=Math.max(0,Math.min(x.end,b)-Math.max(end,x.start))
  end=Math.max(end,x.end)
 }
 return sum
}
// Calendar days, not fixed 86400-second buckets (DST and midnight aware).
function todaySummary(rows,anchor=new Date()){
 const d=new Date(anchor);d.setHours(0,0,0,0);d.setDate(d.getDate()-6)
 const days=Array.from({length:7},()=>{
  const day=new Date(d),a=+d/1000;d.setDate(d.getDate()+1)
  return {day,seconds:total(rows,a,+d/1000)}
 })
 return {days,today:days[6].seconds,seconds:days.reduce((sum,day)=>sum+day.seconds,0),active:days.filter(day=>day.seconds>0).length}
}
function report(rows,year,month,identityRows=rows){
 const start=new Date(year,month??0,1)
 const stop=month==null?new Date(year+1,0,1):new Date(year,month+1,1)
 const a=start/1000,b=stop/1000
 const list=rows.filter(x=>playable(x)&&x.start<b&&x.end>a)
 const days=[]
 for(let d=new Date(start);d<stop;){
  const day=new Date(d)
  d.setDate(d.getDate()+1)
  days.push({day,seconds:total(list,day/1000,d/1000)})
 }
 const identity=gameIdentity(identityRows,currentGameGroups()),groups=identity.groups(list)
 const ranking=Array.from(groups,([id,g])=>({id,title:identity.title(g),platform:[...new Set(g.map(x=>x.platform))].join(" · "),seconds:total(g,a,b)})).sort((x,y)=>y.seconds-x.seconds)
 return {days,ranking,seconds:total(list,a,b),active:days.filter(x=>x.seconds).length}
}
let period='month',anchor=new Date()
function analytics(list,context=list){
 const y=anchor.getFullYear(),m=period==='month'?anchor.getMonth():null
 const r=report(list,y,m,context)
 const label=y+' 年'+(m===null?'':' '+(m+1)+' 月')
 const cells=r.days.map(({day,seconds})=>{
  const date=local(day/1000).slice(0,10)
  const level=seconds?Math.min(4,Math.ceil(seconds/3600)):0
  return '<button data-date="'+date+'" aria-label="'+date+' '+fmt(seconds)+'" title="'+date+' '+fmt(seconds)+'" class="level'+level+'">'+(m===null?'':day.getDate())+'</button>'
 }).join('')
 return '<section class="period"><button data-move="-1" aria-label="上一期">‹</button><b>'+label+'</b><button data-move="1" aria-label="下一期">›</button><button data-period="toggle">'+(m===null?'按月':'按年')+'</button></section>'+
 '<h2>'+fmt(r.seconds)+' · '+r.active+' 天活跃</h2><div class="heat '+(m===null?'year':'month')+'">'+
 '<i></i>'.repeat((r.days[0].day.getDay()+6)%7)+cells+'</div><small>颜色越深，游玩越久 · 点击日期查看足迹</small>'+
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
 const bars=Array.from({length:count/width},(_,i)=>{
  const a=stamp(i*width),b=stamp((i+1)*width)
  return {a,b,seconds:total(active,a,b)}
 })
 const selected=bars[index]
 const a=selected?selected.a:stamp(0),b=selected?selected.b:stamp(count)
 const sessions=active.map(x=>({...x,start:Math.max(a,x.start),end:Math.min(b,x.end)})).filter(x=>x.end>x.start)
 const identity=gameIdentity(identityRows,currentGameGroups()),groups=identity.groups(sessions)
 const ranking=[...groups].map(([id,items])=>({id,title:identity.title(items),platform:[...new Set(items.map(x=>x.platform))].join(' · '),items,seconds:total(items)})).sort((l,r)=>r.seconds-l.seconds)
 let days=0
 for(let i=0;i<count;i++)if(total(sessions,stamp(i),stamp(i+1)))days++
 return {a,b,bars,days,ranking,seconds:total(sessions),sessions}
}
function reportPanel(list,context=list){
 const r=rolling(list,windowDays,selectedBar,sourceFilter,new Date(),context)
 const date=t=>local(t).slice(5,10).replace('-','/')
 const top=Math.max(1,...r.bars.map(b=>b.seconds))
 const game=r.ranking.find(g=>g.id===reportGame)
 const heading='<button id="closeReport">‹ 今天</button><h1>游玩统计</h1>'
 const interval=date(r.a)+' – '+date(r.b-1)
 if(game)return '<button id="backReport">‹ 游玩统计</button><h1>'+esc(game.title)+'</h1><p>'+interval+' · '+fmt(game.seconds)+'</p>'+game.items.map(x=>'<div class="row"><div>'+esc(x.platform)+' · '+esc(x.device)+'<small>'+local(x.start).slice(5,16).replace("T"," ")+'</small></div>'+fmt(x.end-x.start)+'</div>').join('')
 return heading+'<section>'+[7,30,90].map(n=>'<button data-span="'+n+'" class="'+(n===windowDays?'primary':'')+'">近'+n+'天</button>').join('')+'</section><select aria-label="平台" id="sourceFilter"><option value="">全部平台</option>'+[...new Set(list.map(x=>x.platform))].map(p=>'<option '+(sourceFilter===p?'selected':'')+' value="'+esc(p)+'">'+esc(p)+'</option>').join('')+'</select><div class="hero">'+interval+'<b>'+fmt(r.seconds)+'</b>'+r.days+' 天活跃 · '+r.ranking.length+' 款游戏 · '+r.sessions.length+' 场<div class="bars reportBars">'+r.bars.map((x,i)=>'<button data-bar="'+i+'" aria-pressed="'+(selectedBar===i)+'" aria-label="'+date(x.a)+'起 '+fmt(x.seconds)+'"><i style="height:'+(4+88*x.seconds/top)+'px"></i>'+date(x.a)+'</button>').join('')+'</div></div><p>每柱 '+(windowDays===7?1:windowDays/6)+' 天，点按筛选，再点取消。</p><h2>游戏排行</h2>'+(r.ranking.map(g=>'<button class="row" data-reportgame="'+esc(g.id)+'"><div>'+esc(g.title)+'<small>'+esc(g.platform)+'</small>'+'</div><em>'+fmt(g.seconds)+' ›</em></button>').join('')||'<p>这段时间没有游玩记录</p>')
}

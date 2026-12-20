function total(rows,a=0,b=Infinity){
 let end=a,sum=0
 for(let x of [...rows].sort((x,y)=>x.start-y.start)){
  sum+=Math.max(0,Math.min(x.end,b)-Math.max(end,x.start))
  end=Math.max(end,x.end)
 }
 return sum
}
function report(rows,year,month){
 const start=new Date(year,month??0,1)
 const stop=month==null?new Date(year+1,0,1):new Date(year,month+1,1)
 const a=start/1000,b=stop/1000
 const list=rows.filter(x=>x.start<b&&x.end>a&&x.end>x.start)
 const days=[]
 for(let d=new Date(start);d<stop;){
  const day=new Date(d)
  d.setDate(d.getDate()+1)
  days.push({day,seconds:total(list,day/1000,d/1000)})
 }
 const groups=new Map()
 for(let x of list){
  if(!groups.has(x.title))groups.set(x.title,[])
  groups.get(x.title).push(x)
 }
 const ranking=Array.from(groups,([title,g])=>({title,seconds:total(g,a,b)})).sort((x,y)=>y.seconds-x.seconds)
 return {days,ranking,seconds:total(list,a,b),active:days.filter(x=>x.seconds).length}
}
let period='month',anchor=new Date()
function analytics(list){
 const y=anchor.getFullYear(),m=period==='month'?anchor.getMonth():null
 const r=report(list,y,m)
 const label=y+' 年'+(m===null?'':' '+(m+1)+' 月')
 const cells=r.days.map(({day,seconds})=>{
  const date=local(day/1000).slice(0,10)
  const level=seconds?Math.min(4,Math.ceil(seconds/3600)):0
  return '<button data-date="'+date+'" aria-label="'+date+' '+fmt(seconds)+'" title="'+date+' '+fmt(seconds)+'" class="level'+level+'">'+(m===null?'':day.getDate())+'</button>'
 }).join('')
 return '<section class="period"><button data-move="-1" aria-label="上一期">‹</button><b>'+label+'</b><button data-move="1" aria-label="下一期">›</button><button data-period="toggle">'+(m===null?'按月':'按年')+'</button></section>'+
 '<h2>'+fmt(r.seconds)+' · '+r.active+' 天活跃</h2><div class="heat '+(m===null?'year':'month')+'">'+
 '<i></i>'.repeat((r.days[0].day.getDay()+6)%7)+cells+'</div><small>颜色越深，游玩越久 · 点击日期查看足迹</small>'+
 (r.ranking.length?'<h2>游戏排行</h2>'+r.ranking.map(x=>'<button class="row" data-game="'+esc(x.title)+'"><div>'+esc(x.title)+'</div><em>'+fmt(x.seconds)+'</em></button>').join(''):'')
}

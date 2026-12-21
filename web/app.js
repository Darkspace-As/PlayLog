const $=s=>document.querySelector(s),main=$('main'),editor=$('#editor'),modal=$('dialog')
const tabs=['今天','游戏库','足迹','我的']
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>'&#'+c.charCodeAt(0)+';')
const local=t=>{let d=new Date(t*1000);return new Date(d-d.getTimezoneOffset()*60000).toISOString().slice(0,19)}
const now=()=>Math.floor(Date.now()/1000)
const fmt=s=>Math.floor(s/3600)+'h '+Math.floor(s%3600/60)+'m'
let state=JSON.parse(localStorage.playlog||'{"data":{},"queue":{},"cursor":0}'),tab=0,detail='',day='',query='',busy=false,editing
const save=()=>localStorage.playlog=JSON.stringify(state)
function change(x){
 state.data[x.id]=state.queue[x.id]=x
 save();modal.close();draw();sync()
}
async function sync(){
 if(busy||!localStorage.key)return
 busy=true
 const headers={Authorization:'Bearer '+localStorage.key}
 try{
  for(let x of Object.values(state.queue)){
   let r=await fetch('/events',{method:'POST',headers,body:JSON.stringify(x)})
   if(r.status===409){$('#sync').textContent='版本冲突 · 我的';state.conflict=x.id;save();return}
   if(!r.ok)throw r
   let y=await r.json()
   if(state.queue[x.id]===x){delete state.queue[x.id];state.data[x.id]=y}
   else state.queue[x.id].rev=y.rev
   save()
  }
  let dirty=false
  while(true){
   let r=await fetch('/events?after='+state.cursor,{headers})
   if(!r.ok)throw r
   let list=await r.json()
   for(let x of list){
    if(!state.queue[x.id])state.data[x.id]=x
    state.cursor=x.rev;dirty=true
   }
   save();if(list.length<500)break
  }
  $('#sync').textContent=Object.keys(state.queue).length?'待上传':'已同步'
  if(dirty&&!$('main :focus'))draw()
 }catch(e){$('#sync').textContent=e.status===401?'密钥无效':e.status?'同步失败':'离线'}
 finally{busy=false}
}
function art(x){
 let c=x.title.codePointAt(0)%360
 return /^https:\/\//.test(x.cover)?'<img class="art" alt="" src="'+esc(x.cover)+'">':'<span class="art" style="background:linear-gradient(145deg,hsl('+c+' 62% 65%),hsl('+(c+55)+' 57% 32%))">'+esc([...x.title][0])+'</span>'
}
function rows(list){
 return list.map(x=>'<button class="row" data-id="'+esc(x.id)+'">'+art(x)+'<div>'+esc(x.title)+'<small>'+esc(x.platform)+' · '+local(x.start).slice(5,16).replace('T',' ')+'</small><small>'+esc(x.achievement||x.note||x.device)+'</small></div><em>'+fmt(x.end-x.start)+'</em></button>').join('')||'<p>暂无记录，点右上角「＋ 记录」添加一次游玩。</p>'
}
function draw(){
 const archive=Object.values(state.data).filter(x=>!x.deleted).sort((a,b)=>b.start-a.start)
 const list=archive.filter(x=>x.kind!=="library")
 const games=[...new Set(archive.map(x=>x.title))]
 $('nav').innerHTML=tabs.map((t,i)=>'<button data-tab="'+i+'" aria-current="'+(tab===i?'page':'false')+'" class="'+(tab===i?'on':'')+'">'+playlogIcon(['today','library','footprint','profile'][i])+'<span>'+t+'</span></button>').join('')
 let html='<h1>'+tabs[tab]+'</h1>'
 if(tab===4){html=reportPanel(list)}else if(tab===0){
  let d=new Date();d.setHours(0,0,0,0);d.setDate(d.getDate()-6)
  let weeks=Array.from({length:7},()=>{let a=+d/1000,label='日一二三四五六'[d.getDay()];d.setDate(d.getDate()+1);return [label,total(list,a,+d/1000)]})
  let peak=Math.max(1,...weeks.map(x=>x[1]))
  html+='<div class="hero">近七天 · 今日 '+fmt(weeks[6][1])+'<b>'+fmt(weeks.reduce((s,x)=>s+x[1],0))+'</b><div class="bars">'+weeks.map(([l,v])=>'<span><i style="height:'+(3+65*v/peak)+'px"></i>'+l+'</span>').join('')+'</div></div><button class="row" id="openReport">游玩统计　›</button><h2>最近游玩</h2>'+rows(list.slice(0,6))
 }else if(tab===1){
  if(detail){
   let g=list.filter(x=>x.title===detail)
   let versions=archive.filter(x=>x.title===detail&&x.kind==="library")
   let eligible=versions.filter(x=>x.platform==='Steam'&&/^[0-9]{17}$/.test(x.account||'')&&/^[1-9][0-9]{0,9}$/.test(x.appId||''))
   let achievements=localStorage.key&&eligible.length?'<details id="gameAchievements"><summary>Steam 成就</summary><label>Steam 账号<select id="achievementAccount">'+eligible.map(x=>'<option value="'+esc(x.account+'/'+x.appId)+'">Steam · '+esc(x.account.slice(-6))+'</option>').join('')+'</select></label><div id="achievementEntries" aria-live="polite"></div></details>':''
   let snapshots=versions.map(x=>'<div class="row"><div>'+esc(x.platform)+' · '+esc(x.account)+'<small>平台累计 · 单独统计</small></div>'+ (x.minutes==null?'未提供':fmt(x.minutes*60))+'</div>').join('')
   html='<button data-tab="1">‹ 游戏库</button><h1>'+esc(detail)+'</h1><div class="hero">PlayLog 记录<b>'+fmt(total(g))+'</b>'+g.length+' 条记录 · '+esc([...new Set(g.map(x=>x.platform))].join(' / '))+'</div>'+snapshots+achievements+rows(g)
  }else{
   html+='<input type="search" placeholder="搜索游戏或平台" id="q" value="'+esc(query)+'"><div class="tiles">'+games.map(t=>{
    let g=archive.filter(x=>x.title===t)
    return '<button data-game="'+esc(t)+'" data-search="'+esc([t,...g.map(x=>x.platform)].join(' '))+'">'+art(g.find(x=>x.cover)||g[0])+esc(t)+'<small>'+(g.some(x=>x.kind!=='library')?fmt(total(g)):'已入库')+'</small></button>'
   }).join('')+'</div>'
  }
 }else if(tab===2){
  if(day){
   let d=new Date(day+'T00:00:00'),a=d/1000
   d.setDate(d.getDate()+1)
   let b=d/1000,g=list.filter(x=>x.start<b&&x.end>a)
   html+='<button id="backStats">‹ 统计</button><input type="date" id="day" value="'+day+'"><h2>当日 '+fmt(total(g,a,b))+'</h2><small>以下展示完整场次</small>'+rows(g)
  }else html+=analytics(list)+'<h2>全部记录</h2>'+rows(list)
 }else{
  html+='<div class="hero">'+games.length+' 款游戏 · '+list.length+' 条记录<b>'+fmt(total(list))+'</b>已合并重叠时段</div>'+(localStorage.key?'<h2>游戏账号</h2><div id="steamLinks"></div><button data-steam="start">登录 Steam</button>':'')+'<details><summary>高级设置</summary><h2>个人服务器</h2><input id="key" type="password" placeholder="输入同步密钥"><button id="connect">连接并同步本机记录</button> <button id="stop">断开</button><p>仅连接当前站点。断开后仍保留本机档案，待上传 '+Object.keys(state.queue).length+' 条。</p>'+(state.conflict?'<button id="resolve">导出本机冲突记录并采用服务器版本</button>':'')+'<h2>数据导出</h2><button id="json">JSON 档案</button> <button id="csv">CSV 表格</button></details><h2>平台时长</h2>'+[...new Set(list.map(x=>x.platform))].map(p=>'<div class="row"><div>'+esc(p)+'</div>'+fmt(total(list.filter(x=>x.platform===p)))+'</div>').join('')
 }
 main.innerHTML=html
 if(tab===3)showAccounts()
 if($('#q'))filter()
 const achievementPanel=$('#gameAchievements')
 if(achievementPanel)achievementPanel.addEventListener('toggle',()=>{if(achievementPanel.open&&!achievementPanel.dataset.loaded)showAchievements()})
}
function filter(){document.querySelectorAll('[data-search]').forEach(b=>b.hidden=!b.dataset.search.toLowerCase().includes(query.toLowerCase()))}
function edit(x){
 editing=x
 for(let k of ['title','device','platform','account','note','cover','achievement','status','start','end'])
  editor.elements[k].value=['start','end'].includes(k)?local(x[k]):x[k]||(k==='status'?'在玩':'')
 $('#remove').hidden=!state.data[x.id];modal.showModal()
}
function download(body,name){
 let a=document.createElement('a');a.href=URL.createObjectURL(new Blob([body]));a.download=name;a.click();setTimeout(()=>URL.revokeObjectURL(a.href),1000)
}
document.onclick=e=>{
 let b=e.target.closest('button');if(!b)return
 if(b.id==='openReport'){tab=4;reportGame='';selectedBar=-1;sourceFilter='';draw();scrollTo(0,0)}
 if(b.id==='closeReport'){tab=0;draw()}
 if(b.dataset.span){windowDays=+b.dataset.span;selectedBar=-1;draw()}
 if(b.dataset.bar!==undefined){selectedBar=selectedBar===+b.dataset.bar?-1:+b.dataset.bar;draw()}
 if(b.dataset.reportgame||b.id==='backReport'){reportGame=b.dataset.reportgame||'';draw();scrollTo(0,0)}
 let {id,tab:i,game}=b.dataset
 if(i!==undefined){day='';tab=+i;detail='';draw();scrollTo(0,0)}
 if(game){tab=1;detail=game;draw();scrollTo(0,0)}
 if(b.dataset.period){period=period==='year'?'month':'year';draw()}
 if(b.dataset.move){anchor=new Date(anchor.getFullYear(),anchor.getMonth()+Number(b.dataset.move)*(period==='year'?12:1),1);draw()}
 if(b.dataset.date){day=b.dataset.date;draw();scrollTo(0,0)}
 if(b.id==='backStats'){day='';draw()}
 if(id)edit(state.data[id])
 let data=Object.values(state.data).filter(x=>!x.deleted)
 switch(b.id){
 case 'add': edit({id:crypto.randomUUID(),rev:0,title:detail,device:'本机',platform:Object.values(state.data).find(x=>!x.deleted&&x.title===detail)?.platform||'本地',start:now()-1800,end:now()});break
 case 'cancel': modal.close();break
 case 'remove': if(confirm('确认删除该记录？'))change({...editing,deleted:true});break
 case 'connect': if($('#key').value){localStorage.key=$('#key').value;$('#key').value='';draw();sync()}break
 case 'stop':delete localStorage.key;$('#sync').textContent='本机';draw();break
 case 'resolve':if(!busy){let k=state.conflict;download(JSON.stringify(state.queue[k]),'conflict.json');delete state.queue[k];delete state.conflict;state.cursor=0;save();draw();sync()}break
 case 'json':download(JSON.stringify(data,null,2),'PlayLog.json');break
 case 'csv':{
 let keys=['title','platform','device','start','end','account','status','achievement','note']
 download('\uFEFF'+[keys.join(','),...data.map(x=>keys.map(k=>'"'+String(x[k]??'').replace(/^[=+@-]/,"'$&").replaceAll('"','""')+'"').join(','))].join('\r\n'),'PlayLog.csv')
 }}
}
document.oninput=e=>{if(e.target.id==='q'){query=e.target.value;filter()}}
document.onchange=e=>{if(e.target.id==='achievementAccount')showAchievements();if(e.target.id==='sourceFilter'){sourceFilter=e.target.value;draw()}if(e.target.id==='day'){day=e.target.value;draw()}}
editor.onsubmit=e=>{
 e.preventDefault()
 let x={...editing,...Object.fromEntries(new FormData(editor))}
 for(let k of ['start','end'])x[k]=Date.parse(x[k])/1000
 if(!x.title.trim()||!x.platform.trim()||!x.device.trim()||x.end<x.start||x.end>now()+300)return alert('检查名称、平台、设备及起止时间')
 change(x)
}
draw();sync();setInterval(sync,20000);window.ononline=sync

document.addEventListener('error',e=>{
 if(e.target instanceof HTMLImageElement){
  let label=document.createElement('span')
  label.className='art';label.style.background='#137779';label.innerHTML=playlogIcon('library')
  e.target.replaceWith(label)
 }
},true)

async function steamAPI(path,method='GET'){
 const key=localStorage.key
 if(!key)throw Error('请先连接个人服务器')
 const response=await fetch('/steam/'+path,{method,headers:{Authorization:'Bearer '+key}})
 if(localStorage.key!==key)throw Error('连接已变更')
 if(!response.ok)throw Error(response.status===503?'服务器尚未配置 Steam 登录':'操作失败，请检查连接或游戏隐私设置')
 return response.json()
}
async function showAccounts(){
 const host=$('#steamLinks')
 if(!host||!localStorage.key)return
 try{
  const links=await steamAPI('accounts')
  host.innerHTML=links.map(a=>'<div class="steamAccount"><strong>Steam · '+esc(a.uid)+'</strong><p>'+Number(a.games)+' 款游戏 · '+(a.automatic?'每 6 小时同步':'自动同步已暂停')+'<br>上次成功 '+local(a.synced).replace('T',' ')+(a.failed?'<br>最近同步失败，已保留原档案':'')+'</p>'+
   [['refresh','立即同步'],a.automatic?['pause','暂停']:['resume','恢复'],['unlink','解绑']].map(([verb,label])=>'<button data-steam="'+esc(a.uid)+'/'+verb+'">'+label+'</button>').join(' ')+'</div>').join('')
 }catch(e){host.textContent=e.message}
}
document.addEventListener('click',async event=>{
 const button=event.target.closest('[data-steam]')
 if(!button)return
 const path=button.dataset.steam
 if(path.endsWith('/unlink')&&!confirm('停止同步此账号？已导入的游戏和记录将保留。'))return
 button.disabled=true
 try{
  const result=await steamAPI(path,'POST')
  if(path==='start'){
   const target=new URL(result.url)
   if(target.origin!=='https://steamcommunity.com')throw Error('登录地址无效')
   location.assign(target.href)
   return
  }
  await showAccounts()
  await sync()
 }catch(e){alert(e.message);await showAccounts()}
 finally{button.disabled=false}
})
window.addEventListener('pageshow',()=>{if(tab===3){showAccounts();sync()}})

async function showAchievements(){
 const panel=$('#gameAchievements'),select=$('#achievementAccount'),host=$('#achievementEntries')
 if(!panel||!select||!host)return
 const value=select.value, parts=value.split('/')
 if(parts.length!==2||!/^\d{17}$/.test(parts[0])||!/^\d+$/.test(parts[1]))return
 const secret=localStorage.key
 panel.dataset.loaded='true'
 host.textContent='正在读取成就…'
 const relevant=()=>host.isConnected&&select.value===value&&secret===localStorage.key
 try{
  const response=await fetch('/steam/'+parts[0]+'/achievements/'+parts[1],{headers:{Authorization:'Bearer '+secret}})
  if(!response.ok)throw Error('成就暂不可读取')
  const data=await response.json()
  if(!relevant())return
  const entries=data.entries, unlocked=entries.filter(x=>x.unlocked).length
  const percent=entries.length?100*unlocked/entries.length:0
  host.innerHTML='<section class="achievementHeadline"><strong>'+unlocked+'/'+entries.length+'</strong><span>'+ (entries.length?percent.toFixed(1)+'%':'暂无成就')+'</span></section><progress max="100" value="'+percent+'"></progress><p>'+ (data.stale?'上次成功 · ':'同步于 ')+esc(local(data.updated).replace('T',' '))+'</p><label>筛选<select id="achievementFilter"><option value="all">全部</option><option value="unlocked">已解锁</option><option value="locked">未解锁</option></select></label><div id="achievementRows"></div>'
  const filter=host.querySelector('#achievementFilter'), table=host.querySelector('#achievementRows')
  const paint=()=>{const rows=entries.filter(row=>filter.value==='all'||row.unlocked===(filter.value==='unlocked'))
   table.innerHTML=rows.map(row=>'<div class="row achievementRow">'+(/^https:\/\//.test(row.icon)?'<img class="art" alt="" src="'+esc(row.icon)+'">':'<span class="art">'+playlogIcon('footprint')+'</span>')+'<div><strong>'+esc(row.name)+'</strong><small>'+esc(row.description)+'</small><small>'+ (row.unlocked?(row.unlockTime?esc(local(row.unlockTime).slice(0,10)):'已解锁'):'未解锁')+'</small></div>'+(row.rarity!=null?'<em>'+Number(row.rarity).toFixed(1)+'%</em>':'')+'</div>').join('')||'<p>暂无此类成就</p>'
  }
  filter.addEventListener('change',paint);paint()
 }catch(error){
  if(!relevant())return
  host.textContent='成就暂不可读取，请检查 Steam 游戏详情隐私。'
  const retry=document.createElement('button')
  retry.textContent='重试';retry.addEventListener('click',showAchievements);host.append(retry)
 }
}

const $=s=>document.querySelector(s),main=$('main'),editor=$('#editor'),modal=$('dialog')
const tabs=['今天','游戏库','足迹','我的','游玩统计','发现']
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>'&#'+c.charCodeAt(0)+';')
const local=t=>{let d=new Date(t*1000);return new Date(d-d.getTimezoneOffset()*60000).toISOString().slice(0,19)}
const now=()=>Math.floor(Date.now()/1000)
const fmt=s=>Math.floor(s/3600)+'h '+Math.floor(s%3600/60)+'m'
let state=JSON.parse(localStorage.playlog||'{"data":{},"queue":{},"cursor":0}'),tab=0,detail='',day='',query='',profilePane='',busy=false,editing
if(state.conflict){state.conflicts??={};state.conflicts[state.conflict]=409;delete state.conflict}
const save=()=>localStorage.playlog=JSON.stringify(state)
function change(x){
 state.data[x.id]=state.queue[x.id]=x
 if(state.conflicts)delete state.conflicts[x.id]
 save();modal.close();draw();sync()
}
async function sync(){
 if(busy||!localStorage.key)return
 busy=true
 const credential=localStorage.key,headers={Authorization:'Bearer '+credential,'Content-Type':'application/json'}
 const current=()=>credential===localStorage.key
 try{
  for(let x of Object.values(state.queue)){
   if(state.conflicts?.[x.id])continue
   let r=await fetch('/events',{method:'POST',headers,body:JSON.stringify(x)})
   if(!current())return
   if(r.status===409||r.status===400){state.conflicts??={};state.conflicts[x.id]=r.status;save();continue}
   if(!r.ok)throw r
   let y=await r.json()
   if(!current())return
   if(state.queue[x.id]===x){delete state.queue[x.id];state.data[x.id]=y}
   else state.queue[x.id].rev=y.rev
   save()
  }
  let dirty=false
  while(true){
   let r=await fetch('/events?after='+state.cursor,{headers})
   if(!r.ok)throw r
   let list=await r.json()
   if(!current())return
   for(let x of list){
    if(!state.queue[x.id])state.data[x.id]=x
    state.cursor=x.rev;dirty=true
   }
   save();if(list.length<500)break
  }
  $('#sync').textContent=Object.keys(state.conflicts||{}).length?'有冲突 · 我的':Object.keys(state.queue).length?'待上传':'已同步'
  if(dirty&&tab!==5&&!(tab===3&&profilePane)&&!$('main :focus')&&!$('#deviceToken'))draw()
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
function profilePage(games,list){
 const back='<button class="backLink" data-profile-pane="home">‹ 我的</button>'
 if(profilePane==='appearance')return back+'<h1>外观与主题</h1>'+appearancePanel()
 if(profilePane==='accounts')return back+'<h1>游戏账号</h1>'+(localStorage.key?'<div id="steamLinks"></div><button class="primary" data-steam="start">登录 Steam</button>':'<p>连接个人服务器后可登录 Steam。</p><button data-profile-pane="advanced">连接个人服务器 ›</button>')+'<div class="prefBlock"><h2>其他平台</h2><p>Epic、GOG 通过 iPhone 登录页面读取或通过桌面 Heroic 游戏库同步，Amazon Games 通过桌面游戏库同步。网页版当前只开放 Steam 直接登录。</p></div>'
 if(profilePane==='advanced')return back+'<h1>高级设置</h1><div class="prefBlock"><h2>个人服务器</h2><input id="key" type="password" placeholder="输入同步密钥"><button id="connect">连接并同步本机记录</button> <button id="stop">断开</button><p>待上传 '+Object.keys(state.queue).length+' 条。断开后保留本机档案。</p></div>'+
 (localStorage.key?'<div class="prefBlock"><h2>设备授权</h2><div id="deviceAccess"></div><button id="loadDevices">管理设备授权</button></div>':'')+
 (Object.keys(state.conflicts||{}).length?'<div class="prefBlock"><h2>待处理同步记录</h2>'+Object.entries(state.conflicts).map(([id,code])=>'<div class="row"><div>'+esc(state.queue[id]?.title||'记录')+'<small>'+ (code===409?'其他设备已修改':'记录格式需要修正')+'</small></div>'+(code===409&&!state.queue[id]?.deleted?'<button data-copy-pending="'+esc(id)+'">另存副本</button>':'')+'<button data-discard-pending="'+esc(id)+'">放弃修改</button></div>').join('')+'</div>':'')+'<div class="prefBlock"><h2>数据导出</h2><button id="json">JSON 档案</button> <button id="csv">CSV 表格</button></div>'
 return '<h1>我的</h1><div class="hero profileHero"><small>个人游戏档案</small><b>'+fmt(total(list))+'</b><div class="profileCounts"><span><strong>'+games.size+'</strong><small>游戏</small></span><span><strong>'+list.length+'</strong><small>游玩记录</small></span><span><strong>'+new Set(list.map(x=>x.platform)).size+'</strong><small>记录平台</small></span></div></div><div class="prefBlock menuGroup"><button data-profile-pane="accounts">游戏账号 <small>'+ (localStorage.key?'管理与同步':'未连接服务器')+' ›</small></button><button data-profile-watch>收藏与降价提醒 <small>›</small></button><button data-profile-pane="appearance">外观与主题 <small>›</small></button><button data-profile-pane="advanced">高级设置 <small>›</small></button></div><h2>平台时长</h2>'+[...new Set(list.map(x=>x.platform))].map(p=>'<div class="row"><div>'+esc(p)+'</div>'+fmt(total(list.filter(x=>x.platform===p)))+'</div>').join('')
}
function draw(){
 const archive=Object.values(state.data).filter(x=>!x.deleted).sort((a,b)=>b.start-a.start)
 const list=archive.filter(x=>x.kind!=="library")
 const identity=gameIdentity(archive),games=identity.groups(archive)
 $('nav').innerHTML=[0,5,1,2,3].map(i=>'<button data-tab="'+i+'" aria-current="'+(tab===i?'page':'false')+'" class="'+(tab===i?'on':'')+'">'+playlogIcon(['today','library','footprint','profile','today','discover'][i])+'<span>'+tabs[i]+'</span></button>').join('')
 let html='<h1>'+tabs[tab]+'</h1>'
 if(tab===5){html='<div id="discoverPage"></div>'}else if(tab===4){html=reportPanel(list,archive)}else if(tab===0){
  let d=new Date();d.setHours(0,0,0,0);d.setDate(d.getDate()-6)
  let weeks=Array.from({length:7},()=>{let a=+d/1000,label='日一二三四五六'[d.getDay()];d.setDate(d.getDate()+1);return [label,total(list,a,+d/1000)]})
  let peak=Math.max(1,...weeks.map(x=>x[1]))
  html+='<div class="hero">近七天 · 今日 '+fmt(weeks[6][1])+'<b>'+fmt(weeks.reduce((s,x)=>s+x[1],0))+'</b><div class="bars">'+weeks.map(([l,v])=>'<span><i style="height:'+(3+65*v/peak)+'px"></i>'+l+'</span>').join('')+'</div></div><button class="row" id="openReport">游玩统计　›</button><h2>最近游玩</h2>'+rows(list.slice(0,6))
 }else if(tab===1){
  if(detail){
   let members=games.get(detail)||[]
   let g=members.filter(x=>x.kind!=="library")
   let versions=members.filter(x=>x.kind==="library")
   let eligible=versions.filter(x=>x.platform==='Steam'&&/^[0-9]{17}$/.test(x.account||'')&&/^[1-9][0-9]{0,9}$/.test(x.appId||''))
   let achievements=localStorage.key&&eligible.length?'<details id="gameAchievements"><summary>Steam 成就</summary><label>Steam 账号<select id="achievementAccount">'+eligible.map(x=>'<option value="'+esc(x.account+'/'+x.appId)+'">Steam · '+esc(x.account.slice(-6))+'</option>').join('')+'</select></label><div id="achievementEntries" aria-live="polite"></div></details>':''
   let snapshots=versions.map(x=>'<div class="row"><div>'+esc(x.platform)+' · '+esc(x.account)+'<small>平台累计 · 单独统计</small></div>'+ (x.minutes==null?'未提供':fmt(x.minutes*60))+'</div>').join('')
   const id=members[0]&&members[0].platform==='Steam'?identity.appID(members[0]):''
   const storeLink=localStorage.key&&/^[1-9][0-9]{0,9}$/.test(id)?'<button data-open-store="'+id+'">Steam 游戏详情 ›</button>':''
   html='<button data-tab="1">‹ 游戏库</button><h1>'+esc(gameTitle(members))+'</h1><div class="hero">PlayLog 记录<b>'+fmt(total(g))+'</b>'+g.length+' 条记录 · '+esc([...new Set(g.map(x=>x.platform))].join(' / '))+'</div>'+storeLink+snapshots+achievements+rows(g)
  }else{
   html+='<input type="search" placeholder="搜索游戏或平台" id="q" value="'+esc(query)+'"><div class="tiles">'+[...games].map(([id,g])=>{
    let t=gameTitle(g)
    return '<button data-game="'+esc(id)+'" data-search="'+esc([t,...g.map(x=>x.platform)].join(' '))+'">'+art(g.find(x=>x.cover)||g[0])+esc(t)+'<small>'+esc(g[0].platform)+' · '+(g.some(x=>x.kind!=='library')?fmt(total(g)):'已入库')+'</small></button>'
   }).join('')+'</div>'
  }
 }else if(tab===2){
  if(day){
   let d=new Date(day+'T00:00:00'),a=d/1000
   d.setDate(d.getDate()+1)
   let b=d/1000,g=list.filter(x=>x.start<b&&x.end>a)
   html+='<button id="backStats">‹ 统计</button><input type="date" id="day" value="'+day+'"><h2>当日 '+fmt(total(g,a,b))+'</h2><small>以下展示完整场次</small>'+rows(g)
  }else html+=analytics(list,archive)+'<h2>全部记录</h2>'+rows(list)
 }else{
  html=profilePage(games,list)

 }
 main.innerHTML=html
 $('nav').hidden=tab===4||(tab===1&&Boolean(detail))||(tab===2&&Boolean(day))||(tab===3&&Boolean(profilePane))
 if(tab===5)mountDiscover()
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
 if(i!==undefined){if(tab===5)shopEpoch++;day='';tab=+i;detail='';profilePane='';if(tab===5){shopState.id=null;shopState.fromLibrary=null}draw();scrollTo(0,0)}
 if(b.dataset.profilePane){profilePane=b.dataset.profilePane==='home'?'':b.dataset.profilePane;draw();scrollTo(0,0)}
 if(b.hasAttribute('data-profile-watch')){tab=5;profilePane='';shopState.id=null;shopState.fromLibrary=null;shopState.mode='收藏';draw();scrollTo(0,0)}
 if(b.dataset.openStore){shopState.fromLibrary=detail;shopState.id=Number(b.dataset.openStore);tab=5;draw();openShop(b.dataset.openStore);return}
 if(game){tab=1;detail=game;draw();scrollTo(0,0)}
 if(b.dataset.period){period=period==='year'?'month':'year';draw()}
 if(b.dataset.move){anchor=new Date(anchor.getFullYear(),anchor.getMonth()+Number(b.dataset.move)*(period==='year'?12:1),1);draw()}
 if(b.dataset.date){day=b.dataset.date;draw();scrollTo(0,0)}
 if(b.id==='backStats'){day='';draw()}
 if(id)edit(state.data[id])
 const pending=b.dataset.copyPending||b.dataset.discardPending
 if(pending&&!busy&&state.queue[pending]&&confirm(b.dataset.copyPending?'保存为独立记录，保留服务器版本？':'放弃未提交的修改？')){
  if(b.dataset.copyPending){const copy={...state.queue[pending],id:crypto.randomUUID(),rev:0,deleted:false};state.queue[copy.id]=state.data[copy.id]=copy}
  delete state.queue[pending];delete state.data[pending];delete state.conflicts[pending];state.cursor=0;save();draw();sync();return
 }
 let data=Object.values(state.data).filter(x=>!x.deleted)
 switch(b.id){
 case 'add': {const items=gameIdentity(data).groups(data).get(detail)||[],g=items.find(x=>x.kind==='library')||items[0];edit({id:crypto.randomUUID(),rev:0,title:g?.title||'',device:'本机',platform:g?.platform||'本地',account:g?.account||'',appId:g?.appId||'',cover:g?.cover||'',start:now()-1800,end:now()});break}
 case 'cancel': modal.close();break
 case 'remove': if(confirm('确认删除该记录？'))change({...editing,deleted:true});break
 case 'connect': if(busy)return alert('正在同步，请稍后再连接');if($('#key').value){localStorage.key=$('#key').value;$('#key').value='';draw();sync()}break
 case 'stop':if(busy)return alert('正在同步，请稍后断开');delete localStorage.key;$('#sync').textContent='本机';draw();break
 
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
 if(x.title!==editing.title||x.platform!==editing.platform)delete x.appId
 if(!x.title.trim()||!x.platform.trim()||!x.device.trim()||x.end<x.start||x.end>now()+300)return alert('检查名称、平台、设备及起止时间')
 change(x)
}
draw();sync();setInterval(sync,20000);window.ononline=sync

document.addEventListener('error',e=>{
 if(e.target instanceof HTMLImageElement){
  let label=document.createElement('span')
  label.className=e.target.classList.contains('galleryArt')?'galleryFallback':e.target.classList.contains('storeArt')?'storeArt storeArtFallback':'art';label.style.background='#137779';label.innerHTML=playlogIcon('library')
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

async function deviceAPI(path,body){
 const secret=localStorage.key
 const response=await fetch('/devices'+path,{headers:{Authorization:'Bearer '+secret,...(body===undefined?{}:{'Content-Type':'application/json'})},...(body===undefined?{}:{method:'POST',body:JSON.stringify(body)})})
 if(!response.ok||secret!==localStorage.key)throw Error(response.status===403?'仅档案所有者可以管理设备授权':'暂时无法管理设备授权')
 return response.json()
}
async function showDevices(){
 const host=$('#deviceAccess');if(!host)return
 try{
  const role=await deviceAPI('/me')
  if(!host.isConnected)return
  if(!role.owner){host.textContent='当前为独立授权设备。请在档案所有者设备管理授权。';return}
  const rows=await deviceAPI('')
  if(!host.isConnected)return
  host.innerHTML='<label>新设备名称<input id="deviceName" maxlength="80"></label><button id="issueDevice">生成新设备连接码</button><p>新设备使用相同服务器地址及连接码，不必共享所有者密钥。</p><div id="issuedDevice"></div>'+rows.map(d=>'<div class="row"><div>'+esc(d.name)+'<small>'+(d.revoked?'已撤销':d.seen?'最近连接 '+esc(local(d.seen).replace('T',' ')):'从未连接')+'</small></div>'+(d.revoked?'':'<button data-device-revoke="'+esc(d.id)+'">撤销</button>')+'</div>').join('')
 }catch(e){host.textContent=e.message}
}
document.addEventListener('click',async e=>{
 const b=e.target.closest('button')
 if(!b)return
 if(b.id==='loadDevices')showDevices()
 if(b.id==='issueDevice'){
  const name=$('#deviceName')?.value.trim()
  if(!name)return
  b.disabled=true
  try{
   const result=await deviceAPI('/issue',{name});await showDevices()
   const host=$('#issuedDevice');if(!host)return
   host.innerHTML='<p>连接码仅显示一次，复制后妥善保存：</p><input readonly aria-label="新设备连接码" id="deviceToken" value="'+esc(result.token)+'"><button id="copyDevice">复制</button>'
  }catch(e){alert(e.message)}finally{b.disabled=false}
 }
 if(b.id==='copyDevice'){
  const input=$('#deviceToken');if(!input)return
  try{await navigator.clipboard.writeText(input.value);b.textContent='已复制'}catch{input.select()}
 }
 if(b.dataset.deviceRevoke&&confirm('撤销这台设备的后续同步权限？')){
  try{await deviceAPI('/revoke',{id:b.dataset.deviceRevoke});showDevices()}catch(e){alert(e.message)}
 }
})

if('serviceWorker' in navigator&&window.isSecureContext)navigator.serviceWorker.register('/sw.js').catch(()=>{})

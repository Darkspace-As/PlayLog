// Optional first-party panels. Preferences, replay journals and exports stay local.
const recapCards=new Map([['builtin.continue','继续上一次'],['builtin.next','接下来玩'],['builtin.memories','那年今天'],['builtin.month','月度回顾'],['builtin.market','价格与发售']])
let nextOffset=0,showMemoryTitles=false
const conflictViews=new Map()
function resetRecaps(){nextOffset=0;showMemoryTitles=false;conflictViews.clear()}
function recapButton(action,label,id=''){
 return '<button type="button" data-recap="'+action+'" data-ref="'+esc(id)+'">'+esc(label)+'</button>'
}
function recapArchive(){return Object.values(state.data).filter(x=>!x.deleted)}
function isWaiting(profile){return profile.status==='未玩'||profile.collections.includes('待玩')}
function nextGames(games){
 const result=[],names=new Map(currentGameGroups().map(g=>['group:'+g.id,g.title]))
 for(const [id,rows] of games){
  const profiles=profilesFor(rows)
  const tagged=profiles.some(p=>p.collections.includes('待玩'))
  const waiting=profiles.some(isWaiting)
  const favorite=profiles.some(p=>p.favorite&&!['通关','放弃'].includes(p.status))
  if(!tagged&&!waiting&&!favorite)continue
  result.push({id,title:names.get(id)||gameTitle(rows),backlog:tagged||waiting,reason:tagged?'待玩收藏夹':waiting?'标记为未玩':'收藏且未通关'})
 }
 return result.sort((a,b)=>Number(b.backlog)-Number(a.backlog)||a.title.localeCompare(b.title,'zh-CN'))
}
function backlogCount(){
 if(archiveMismatch||historyMismatch||(activeArchive||archiveCredential())&&!Array.isArray(state.personalProfiles))return null
 const archive=recapArchive()
 const identity=gameIdentity(archive,currentGameGroups()),ids=new Set()
 for(const row of archive){
  const p=profileFor(personalIdentity(row))
  if(isWaiting(p))ids.add(identity.key(row))
 }
 return ids.size
}
function nextPanel(games,home=false){
 const all=nextGames(games),waiting=all.filter(x=>x.backlog)
 const start=nextOffset%Math.max(1,all.length)
 const picked=all.slice(start).concat(all.slice(0,start)).slice(0,3)
 const button=x=>'<button class="row" data-game="'+esc(x.id)+'"><div>'+esc(x.title)+'<small>'+x.reason+'</small></div>›</button>'
 const head='<h2>今晚玩什么</h2>'
 const body='<p>在个人档案标记「未玩」或加入「待玩」收藏夹。普通收藏只参与推荐。</p>'+
  picked.map(button).join('')+(all.length>3?recapButton('rotate','换一批'):'')+
  (!home&&waiting.length?'<details><summary>全部待玩 · '+waiting.length+' 款</summary>'+waiting.map(button).join('')+'</details>':'')
 return home?'<div class="prefBlock">'+head+body+'<button data-tab="1">游戏库 ›</button></div>':
  '<details id="nextGames"><summary>接下来玩 · 待玩 '+waiting.length+' 款</summary>'+head+body+'</details>'
}
function anniversaryRows(list,today=new Date()){
 const years=new Set()
 for(const x of list.filter(playable)){
  const last=Math.min(today.getFullYear()-1,new Date(x.end*1000).getFullYear())
  for(let y=new Date(x.start*1000).getFullYear();y<=last;y++)years.add(y)
 }
 return [...years].sort((a,b)=>b-a).flatMap(y=>{
  const date=new Date(y,today.getMonth(),today.getDate())
  if(date.getMonth()!==today.getMonth())return []
  const a=date/1000,b=new Date(y,date.getMonth(),date.getDate()+1)/1000
  const matches=list.filter(x=>playable(x)&&x.start<b&&x.end>a)
  return matches.length?[{date:local(a).slice(0,10),seconds:total(matches,a,b),matches}]:[]
 })
}
function memoryPanel(list){
 const hits=anniversaryRows(list)
 return '<div class="prefBlock"><h2>那年今天</h2>'+(hits.length?hits.map(h=>
  '<button class="row" data-date="'+h.date+'"><div>'+h.date+(showMemoryTitles?'<small>'+esc([...new Set(h.matches.map(x=>x.title))].join(' · '))+'</small>':'')+'</div>'+fmt(h.seconds)+' ›</button>').join('')+
  recapButton('titles',showMemoryTitles?'隐藏游戏名':'显示游戏名'):'<p>往年同一天暂无记录。</p>')+'</div>'
}
function monthPanel(list,date,computed){
 const y=date.getFullYear(),m=date.getMonth(),r=computed||report(list,y,m,recapArchive())
 const best=r.days.reduce((a,b)=>a.seconds>=b.seconds?a:b)
 return '<div class="prefBlock"><h2>'+y+' 年 '+(m+1)+' 月回顾</h2><strong>'+fmt(r.seconds)+'</strong> · '+r.active+' 天 · '+r.ranking.length+' 款'+
  (best.seconds?'<button class="row" data-date="'+local(best.day/1000).slice(0,10)+'">最活跃 · '+best.day.getDate()+' 日<span>'+fmt(best.seconds)+' ›</span></button>':'<p>这个月暂无记录。</p>')+'</div>'
}
function releaseLabel(text,today=new Date()){
 const match=/^(\d{4})[-年/](\d{1,2})[-月/](\d{1,2})日?$/.exec((text||'').trim())
 if(!match)return text||'日期待定'
 const [y,m,d]=match.slice(1).map(Number),t=Date.UTC(y,m-1,d),check=new Date(t)
 if(check.getUTCFullYear()!==y||check.getUTCMonth()!==m-1||check.getUTCDate()!==d)return text
 const delta=(t-Date.UTC(today.getFullYear(),today.getMonth(),today.getDate()))/86400000
 return text+(delta>0?' · 还有 '+delta+' 天':delta===0?' · 今天':' · 等待商店确认')
}
function watchCaption(w){
 const price=w.price
 return [shopRegions[w.region]||w.region,price?.currency,price?.label,
  w.comingSoon===true?releaseLabel(w.release):'',w.failed?'报价未更新':'',
  '更新 '+shopDate(price?.stamp||w.checked||w.releaseChecked)].filter(Boolean).join(' · ')
}
function marketPanel(){
 try{return cachedMarketPanel()}catch{return '<p>地区价格暂不可用，请前往「发现」刷新。</p>'}
}
function cachedMarketPanel(){
 ensureShopScope()
 const watched=shopState.watches||[],alerts=shopState.alerts?.entries||[]
 const items=alerts.slice(0,3).map(a=>'<p>'+esc(a.name)+'<small>'+esc([shopRegions[a.region],a.currency,shopMoney(a.old,a.currency)+' → '+a.label,shopDate(a.stamp)].join(' · '))+'</small></p>')
 return '<div class="prefBlock"><h2>价格与发售</h2>'+items.join('')+watched.slice(0,3).map(w=>'<p>'+esc(w.name)+'<small>'+esc(watchCaption(w))+'</small></p>').join('')+
  (!items.length&&!watched.length?'<p>打开「发现」中的收藏或提醒后，这里会展示最近读取的地区数据。</p>':'')+'<button data-tab="5">打开发现 ›</button></div>'
}
function continuePanel(list){
 const last=list.find(playable)
 return '<div class="prefBlock"><h2>继续上一次</h2>'+(last?'<p>'+esc(last.title)+' · '+esc(last.device)+'</p>'+recapButton('again','补录新场次',last.id):'<p>记录一场后可快速补录。</p>')+'</div>'
}
function repeatSession(id){
 const row=state.data[id]
 if(!playable(row))return
 const options=new Set(recapArchive().filter(x=>personalKey(personalIdentity(x))===personalKey(personalIdentity(row))).map(x=>x.account).filter(Boolean))
 const end=now()
 edit({id:crypto.randomUUID(),rev:0,title:row.title,platform:row.platform,device:row.device,appId:row.appId||'',
  account:options.size>1?'':row.account||'',start:end-1800,end})
 if(options.size>1){editor.elements.account.closest?.('details')?.setAttribute('open','');editor.elements.account.focus?.()}
}
function replayKey(row){return 'playlogRuns:'+(activeArchive||'local')+':'+personalKey(personalIdentity(row))}
function readRuns(row){
 const key=replayKey(row)
 try{
  const raw=localStorage[key],runs=raw===undefined?[]:JSON.parse(raw)
  const timestamp=t=>Number.isSafeInteger(t)&&t>=0&&t<253402300800
  if(!Array.isArray(runs)||!runs.every((x,i)=>timestamp(x.start)&&
    (x.end===undefined?i===runs.length-1:timestamp(x.end)&&x.end>=x.start)&&
    typeof x.goal==='string'&&typeof x.note==='string'))return null
  return {key,raw,runs}
 }catch{return null}
}
function replayPanel(members){
 const row=chosenPersonalVersion(members)?.[1]
 if(!row)return ''
 const db=readRuns(row)
 if(!db)return '<p>无法读取本机周目，原数据未覆盖。</p>'
 const runs=db.runs,last=runs.at(-1),ongoing=last&&!last.end
 const profile=profileFor(personalIdentity(row))
 return '<details id="runs"><summary>周目与目标 · '+runs.length+' 轮</summary><p>'+esc(versionLabel(row))+' · 仅此浏览器保存</p><p>个人挑战 '+profile.challenges.filter(c=>c.doneAt).length+' / '+profile.challenges.length+'，平台成就单独展示。</p>'+
  runs.map((x,i)=>'<p>第 '+(i+1)+' 轮 · '+esc(local(x.start).slice(0,10))+' — '+(x.end?esc(local(x.end).slice(0,10)):'进行中')+'<small>'+esc(x.goal)+' · '+esc(x.note)+'</small></p>').join('')+
  recapButton('run',ongoing?'修改目标与下次提示':'开始新周目',row.id)+(ongoing?recapButton('finish','确认完成本轮',row.id):'')+(last?recapButton('undoRun','移除最后一轮',row.id):'')+'</details>'
}
function updateRun(op,row){
 if(!row||row.deleted)return
 const db=readRuns(row)
 if(!db)return
 const last=db.runs.at(-1)
 if(op==='run'){
  const active=last&&!last.end?last:{start:now(),goal:'',note:''}
  const goal=prompt('本轮目标（最多 120 字）',active.goal)
  if(goal===null)return
  const note=prompt('下次提示（最多 120 字）',active.note)
  if(note===null)return
  if(goal.length>120||note.length>120)return alert('目标和提示各最多 120 字。')
  Object.assign(active,{goal,note})
  if(last!==active)db.runs.push(active)
 }else if(op==='finish'&&last&&!last.end){if(!confirm('确认本轮已完成？'))return;last.end=Math.max(last.start,now())}
 else if(op==='undoRun'&&last&&confirm('仅移除最后一轮的目标和提示，保留游玩记录？'))db.runs.pop()
 else return
 try{
  if(!canWriteArchive()||db.key!==replayKey(row)||localStorage[db.key]!==db.raw)throw Error()
  localStorage[db.key]=JSON.stringify(db.runs)
 }catch{return alert('周目未保存，请检查存储空间或重新读取。')}
 draw();const panel=$('#runs');if(panel)panel.open=true
}
function comparePending(id,code){
 const row=state.queue[id],other=conflictViews.get(id)
 if(!row)return ''
 if(code===400)return row.deleted?'':'<button data-id="'+esc(id)+'">修正输入</button>'
 if(!other||!other.remote||other.scope!==activeArchive||other.row!==row)return '<small>暂无经验证的服务器快照，请先同步再比较。</small>'
 const fields={title:'游戏',platform:'平台',appId:'商品',device:'设备',account:'账号',start:'开始',end:'结束',note:'笔记',achievement:'成就',status:'进度',cover:'封面地址',deleted:'删除'}
 const value=(x,k)=>k==='deleted'?(x.deleted?'是':'否'):['start','end'].includes(k)?local(x[k]).replace('T',' '):String(x[k]??'')
 const diff=Object.entries(fields).filter(([k])=>value(row,k)!==value(other.remote,k))
 return '<details><summary>比较本机与服务器 · '+diff.length+' 项差异</summary><small>服务器版本 '+esc(other.remote.rev)+' · 最近一次已验证读取</small>'+(diff.length?diff.map(([k,label])=>'<p>'+label+'<br>本机 '+esc(value(row,k))+'<br>服务器 '+esc(value(other.remote,k))+'</p>').join(''):'<p>字段内容相同，记录版本不同。</p>')+'</details>'
}

function yearImage(year,r,months,includeTitle=false){
 const bars=months.map((n,i)=>{
  const height=Math.round(300*n/Math.max(1,...months))
  return '<rect x="'+(78+76*i)+'" y="'+(902-height)+'" width="48" height="'+Math.max(3,height)+'" rx="3" fill="'+(n?'#8aefd1':'#526278')+'"/><text x="'+(102+76*i)+'" y="949" text-anchor="middle" font-size="24">'+(i+1)+'</text>'
 }).join('')
 const game=includeTitle&&r.ranking.length?'<text x="78" y="520" font-size="32">最常玩 · '+esc([...r.ranking[0].title].slice(0,22).join('').replace(/[\u0000-\u001f]/g,''))+'</text>':''
 return '<svg xmlns="http://www.w3.org/2000/svg" width="1080" height="1080" viewBox="0 0 1080 1080" role="img" aria-label="'+year+' 年游玩摘要"><rect width="1080" height="1080" rx="46" fill="#112137"/><circle cx="990" cy="42" r="230" fill="#203e58"/><g font-family="system-ui,sans-serif" fill="#ffffff"><text x="78" y="128" font-size="42" fill="#8aefd1">PLAYLOG　/　'+year+'</text><text x="78" y="301" font-size="92" font-weight="bold">'+Math.floor(r.seconds/3600)+' 小时 '+Math.floor(r.seconds%3600/60)+' 分</text><text x="78" y="411" font-size="46">'+r.active+' 天活跃　·　'+r.ranking.length+' 款游戏</text>'+game+bars+'<text x="78" y="1021" font-size="24" fill="#b1c5d9">游迹　 /　每月游玩时长</text></g></svg>'
}
function yearExport(y,r,months){
 return '<details id="yearExport"><summary>年度分享卡 · 预览与下载</summary><p>本机生成，不上传。默认只含汇总数字。</p><label><input type="checkbox" id="shareTitle"> 显示最常玩的游戏名</label><div id="yearPreview">'+yearImage(y,r,months)+'</div>'+recapButton('svg','下载 SVG')+recapButton('png','下载 PNG')+'</details>'
}
function currentImage(){
 const list=recapArchive().filter(playable),y=personalYear,r=report(list,y,null,recapArchive())
 const months=Array(12).fill(0)
 for(const d of r.days)months[d.day.getMonth()]+=d.seconds
 return yearImage(y,r,months,$('#shareTitle')?.checked)
}
function downloadYear(op){
 const svg=$('#yearPreview svg')
 if(!svg)return
 const xml=new XMLSerializer().serializeToString(svg),name='PlayLog-'+personalYear
 if(op==='svg')return download(xml,name+'.svg')
 const img=new Image()
 img.onload=()=>{
  try{
   const canvas=document.createElement('canvas')
   canvas.width=canvas.height=1080
   canvas.getContext('2d').drawImage(img,0,0)
   canvas.toBlob(blob=>blob?download(blob,name+'.png'):alert('请改用 SVG 下载。'),'image/png')
  }catch{alert('请改用 SVG 下载。')}
 }
 img.onerror=()=>alert('请改用 SVG 下载。')
 img.src='data:image/svg+xml;charset=utf-8,'+encodeURIComponent(xml)
}
function layoutPackage(items){
 return {schema:1,page:'today',items:items.filter(x=>homeCatalog.has(x.id)||recapCards.has(x.id))
  .map(({id,size,visible})=>({id,size,visible}))}
}
function layoutTransfer(){
 return '<div class="homeActions">'+recapButton('exportLayout','导出内置布局')+'<label class="importButton">导入布局预览<input type="file" id="layoutFile" accept=".json"></label></div><small>仅含内置组件。导入保留小程序，保存后生效。</small>'
}
async function loadLayout(file){
 const draft=homeDraft
 if(!file||!draft)return
 try{
  if(file.size>8192)throw Error()
  const data=JSON.parse(await file.text())
  if(draft!==homeDraft||draft.key!==homeKey()||!canWriteArchive())return
  const other=draft.items.filter(x=>!homeCatalog.has(x.id)&&!recapCards.has(x.id))
  if(data.schema!==1||data.page!=='today'||!Array.isArray(data.items)||data.items.length+other.length>128||
   !data.items.every(x=>(homeCatalog.has(x.id)||recapCards.has(x.id))&&typeof x.visible==='boolean'&&['wide','compact'].includes(x.size))||
   new Set(data.items.map(x=>x.id)).size!==data.items.length)throw Error()
  draft.items=layoutPackage(data.items).items.concat(other);draft.undo=null;draft.notice='已导入预览。点击保存应用，取消可放弃。';draw()
 }catch{if(homeDraft===draft)alert('布局文件无效或过大，原草稿未修改。')}
}
function handleRecap(action,id){
 if(action==='exportLayout'&&homeDraft)return download(JSON.stringify(layoutPackage(homeDraft.items),null,2),'PlayLog-layout.json')
 if(homeDraft)return
 if(action==='template'||action==='clearTemplates')return changeTemplate(action,id)
 if(action==='again')return repeatSession(id)
 if(action==='titles'){showMemoryTitles=!showMemoryTitles;draw();return}
 if(action==='rotate'){nextOffset+=3;draw();const panel=$('#nextGames');if(panel)panel.open=true;return}
 if(['run','finish','undoRun'].includes(action)){
  if(personalSaving||$('#personalForm')?.dataset.dirty==='1')return alert('请先保存个人档案，再修改周目。')
  return updateRun(action,state.data[id])
 }
 if(['png','svg'].includes(action)&&tab===7)return downloadYear(action)
}

function templateKey(){return 'playlogQuick:'+(activeArchive||'local')}
function templates(){
 try{
  const raw=localStorage[templateKey()],ids=raw===undefined?[]:JSON.parse(raw)
  if(!Array.isArray(ids)||!ids.every(id=>typeof id==='string'))return null
  return {ids,raw}
 }catch{return null}
}
function quickPanel(list){
 const db=templates()
 if(!db)return '<p>无法读取本机快捷补录设置。</p>'
 const saved=db.ids.map(id=>state.data[id]).filter(playable)
 const render=row=>'<div class="prefBlock"><strong>'+esc(row.title)+'</strong><small>'+esc(row.platform+' · '+row.device)+'</small><div class="homeActions">'+
  recapButton('again','补录',row.id)+recapButton('template',db.ids.includes(row.id)?'取消固定':'固定为模板',row.id)+'</div></div>'
 return '<details id="quickPanel"><summary>快捷补录 · 最近与固定模板</summary><p>仅在本机保存记录引用，不复用时长、进度或笔记。多账号请重新填写。</p>'+
  saved.map(render).join('')+list.filter(x=>playable(x)&&!db.ids.includes(x.id)).slice(0,6).map(render).join('')+
  (db.ids.length?recapButton('clearTemplates','清空固定模板'):'')+'</details>'
}
function changeTemplate(op,id){
 const db=templates(),key=templateKey()
 if(!db||op==='template'&&!playable(state.data[id]))return
 if(op==='clearTemplates'&&!confirm('清空本机当前档案的补录模板？游玩记录不变。'))return
 const ids=op==='clearTemplates'?[]:db.ids.includes(id)?db.ids.filter(x=>x!==id):[id,...db.ids]
 try{
  if(!canWriteArchive()||templateKey()!==key||localStorage[key]!==db.raw)throw Error()
  localStorage[key]=JSON.stringify(ids)
 }catch{return alert('模板未保存，请检查空间并重试。')}
 draw();const panel=$('#quickPanel');if(panel)panel.open=true
}

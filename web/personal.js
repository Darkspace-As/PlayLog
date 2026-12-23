/* Personal game profiles, milestones, shelves and portable bundles. */
// 0.2 personal profiles: one per explicit platform/product, not per account or merged group.
const personalStatuses=['未设置','未玩','在玩','通关','搁置','放弃']
let progressFilter='',collectionFilter='',personalChoice='',personalSaving=false,personalRevision=0,personalYear=new Date().getFullYear()
const personalMetadata=new Map()
function personalIdentity(row){
 const app=String(row.appId??'').trim()
 return {platform:normalizedGameValue(row.platform),kind:app?'id':'title',value:app||normalizedGameValue(row.title)}
}
const personalKey=id=>JSON.stringify([id.platform,id.kind,id.value])
let indexedProfiles=null,profileIndex=new Map()
function profileFor(id){
 const source=state.personalProfiles||null
 if(source!==indexedProfiles){indexedProfiles=source;profileIndex=new Map((source||[]).map(p=>[personalKey(p.identity),p]))}
 return profileIndex.get(personalKey(id))||{identity:id,revision:'',status:'未设置',favorite:false,rating:null,collections:[],note:'',completedAt:null,challenges:[]}
}
function profilesFor(rows){return [...new Map(rows.map(r=>{const id=personalIdentity(r);return [personalKey(id),profileFor(id)]})).values()]}
function personalMatches(rows){
 const ps=profilesFor(rows)
 return ps.some(p=>(!progressFilter||(progressFilter==='收藏'?p.favorite:p.status===progressFilter))&&(!collectionFilter||p.collections.includes(collectionFilter)))
}
function personalOptions(){
 const tags=[...new Set((state.personalProfiles||[]).flatMap(p=>p.collections))].sort()
 return '<div class="shelfTools shelfFilterGrid"><select id="progressFilter" aria-label="游戏进度"><option value="">全部进度</option>'+[...personalStatuses,'收藏'].map(v=>'<option '+(v===progressFilter?'selected':'')+'>'+esc(v)+'</option>').join('')+'</select><select id="collectionFilter" aria-label="收藏夹"><option value="">全部收藏夹</option>'+tags.map(v=>'<option '+(v===collectionFilter?'selected':'')+'>'+esc(v)+'</option>').join('')+'</select></div>'
}
function challengeMarkup(c){
 return '<div class="challengeLine" data-challenge="'+esc(c.id)+'" data-done="'+(c.doneAt||'')+'"><label><input type="checkbox" '+(c.doneAt?'checked':'')+'> '+esc(c.title)+'</label><button type="button" data-remove-challenge>移除</button><input type="hidden" value="'+esc(c.title)+'"></div>'
}
// A personal profile belongs to an explicit platform/product, not a merged
// group or an individual platform account. Prefer imported product IDs.
function personalVersions(members){
 const options=new Map()
 for(const row of [...members].sort((a,b)=>Number(b.kind==='library')-Number(a.kind==='library'))){
  const key=personalKey(personalIdentity(row))
  if(!options.has(key))options.set(key,row)
 }
 return [...options]
}
function chosenPersonalVersion(members){
 const options=personalVersions(members)
 return options.find(([key])=>key===personalChoice)||options[0]
}
function versionLabel(row){
 return row.platform+' · '+row.title+(row.appId?' · '+row.appId:' · 手动名称')
}
function completionDates(p){return [...new Set([...(p.pastCompletions||[]),p.completedAt].filter(t=>Number.isSafeInteger(t)&&t>0))].sort((a,b)=>a-b)}
function retainPastRounds(draft,prior){
 const history=new Set([...(draft.pastCompletions||[]),...(prior.pastCompletions||[])])
 if(prior.status==='通关'&&draft.status!=='通关'&&prior.completedAt!=null)history.add(prior.completedAt)
 if(history.size>100)throw Error('历史通关已达到 100 次上限，草稿已保留。')
 if(history.size)draft.pastCompletions=[...history].sort((a,b)=>a-b)
 return draft
}
function roundsMarkup(p){
 const dates=completionDates(p)
 return dates.length?'<details class="prefBlock"><summary>通关历史 · '+dates.length+' 次</summary>'+dates.slice().reverse().map(d=>'<p>'+esc(local(d).slice(0,10))+'</p>').join('')+'<small>再次游玩不会删除历史，也不会增加游玩时长。</small></details>':''
}
function personalSummary(p){return '个人档案 · '+p.status+(p.favorite?' · 已收藏':'')}
function profilePanel(members){
 const options=personalVersions(members),chosen=chosenPersonalVersion(members)
 if(!chosen)return ''
 const row=chosen[1],p=profileFor(personalIdentity(row))
 return '<details id="personalDetails"><summary id="personalSummary">'+esc(personalSummary(p))+'</summary><form id="personalForm" data-key="'+esc(chosen[0])+'" data-revision="'+esc(p.revision)+'" data-dirty="0"><fieldset id="personalFields">'+
 (options.length>1?'<label>游戏版本<select id="personalChoice">'+options.map(([key,r])=>'<option value="'+esc(key)+'" '+(key===chosen[0]?'selected':'')+'>'+esc(versionLabel(r))+'</option>').join('')+'</select></label>':'<p class="profileVersion">'+esc(versionLabel(row))+'</p>')+
 '<div class="personalFieldGrid"><label>进度<select name="status">'+personalStatuses.map(v=>'<option '+(v===p.status?'selected':'')+'>'+v+'</option>').join('')+'</select></label><label>个人评分<select name="rating"><option value="">未评分</option>'+Array.from({length:10},(_,i)=>'<option value="'+(i+1)+'" '+(p.rating===i+1?'selected':'')+'>'+(i+1)+' / 10</option>').join('')+'</select></label></div>'+
 '<label class="personalCheck"><input type="checkbox" name="favorite" '+(p.favorite?'checked':'')+'> 收藏游戏</label>'+
 '<label>通关日期（首次未填使用当天）<input name="completed" type="date" max="'+local(now()).slice(0,10)+'" value="'+(p.completedAt?local(p.completedAt).slice(0,10):'')+'"></label>'+
 '<div id="roundHistory">'+roundsMarkup(p)+'</div><label>收藏夹<input name="collections" maxlength="400" value="'+esc(p.collections.join('，'))+'" placeholder="待玩，周末游玩"></label><label>个人笔记<textarea name="note" maxlength="2000">'+esc(p.note)+'</textarea></label>'+
 '<h3>个人挑战 <small id="personalChallengeCount">'+p.challenges.filter(c=>c.doneAt).length+' / '+p.challenges.length+' 已完成</small></h3><div id="personalChallenges">'+p.challenges.map(challengeMarkup).join('')+'</div><div class="challengeLine"><input id="newChallenge" aria-label="新增挑战" maxlength="120" placeholder="新增挑战"><button type="button" id="addChallenge">添加</button></div>'+
 '<div class="actionRow"><button class="primary" type="submit">保存档案</button> <button type="button" id="reloadPersonal">重新读取</button></div></fieldset><p id="personalMessage" role="status" aria-live="polite"></p></form></details>'
}
let dirtyPersonalForm=null
function beforePersonalUnload(event){
 if(dirtyPersonalForm?.dataset.dirty==='1'){event.preventDefault();event.returnValue=''}
}
function setPersonalDirty(form,dirty){
 if(!form)return
 form.dataset.dirty=dirty?'1':'0'
 if(dirty){
  if(!dirtyPersonalForm)window.addEventListener('beforeunload',beforePersonalUnload)
  dirtyPersonalForm=form
 }else if(dirtyPersonalForm===form){
  dirtyPersonalForm=null;window.removeEventListener?.('beforeunload',beforePersonalUnload)
 }
}
function markPersonalDirty(form=$('#personalForm')){
 if(!form)return
 setPersonalDirty(form,true)
 const message=form.querySelector('#personalMessage');if(message)message.textContent='有未保存的修改。'
 const count=form.querySelector('#personalChallengeCount')
 if(count&&form.querySelectorAll){const challenges=[...form.querySelectorAll('[data-challenge]')];count.textContent=challenges.filter(row=>row.querySelector('input[type=checkbox]').checked).length+' / '+challenges.length+' 已完成'}
}
function allowPersonalLeave(){
 const form=$('#personalForm')
 if(!form)return true
 if(personalSaving){alert('正在保存个人档案，请稍后再操作。');return false}
 if(form.dataset.dirty==='1'&&!confirm('个人档案有未保存的修改，确定放弃草稿？'))return false
 setPersonalDirty(form,false);return true
}
function personalDraft(form){
 const [platform,kind,value]=JSON.parse(form.dataset.key),identity={platform,kind,value}
 const status=form.elements.status.value, rating=form.elements.rating.value
 const collections=[...new Set(form.elements.collections.value.split(/[,，]/).map(v=>v.trim()).filter(Boolean))]
 if(form.querySelector('#newChallenge')?.value.trim())throw Error('请先添加或清空尚未加入的挑战。')
 const challenges=[...form.querySelectorAll('[data-challenge]')].map(el=>({id:el.dataset.challenge,title:el.querySelector('input[type=hidden]').value,doneAt:el.querySelector('input[type=checkbox]').checked?(Number(el.dataset.done)||now()):null}))
 const completed=form.elements.completed.value,previous=profileFor(identity).completedAt
 // Do not turn an unchanged completion timestamp into local midnight.
 const completedAt=status==='通关'?(completed?(previous&&completed===local(previous).slice(0,10)?previous:Math.floor(new Date(completed+'T00:00:00')/1000)):(previous||now())):null
 const draft=retainPastRounds({identity,revision:form.dataset.revision,status,favorite:form.elements.favorite.checked,rating:rating?Number(rating):null,collections,note:form.elements.note.value,completedAt,challenges},profileFor(identity))
 return {...checkedBundle({format:'playlog-personal',version:1,profiles:[draft],shelves:[]}).profiles[0],revision:draft.revision}
}
function checkedPersonalReceipt(result,value,conflict=false){
 if(!result||!result.identity||personalKey(result.identity)!==personalKey(value.identity)||!/^[a-f0-9]{32}$/.test(result.revision||'')||result.revision===value.revision)throw Error('未确认保存，草稿保留。请同步后重试。')
 const clean=checkedBundle({format:'playlog-personal',version:1,profiles:[result],shelves:[]}).profiles[0]
 const requested=checkedBundle({format:'playlog-personal',version:1,profiles:[value],shelves:[]}).profiles[0]
 if(!conflict&&JSON.stringify(clean)!==JSON.stringify(requested))throw Error('保存回执与提交内容不一致，草稿保留。请同步后重试。')
 return {...clean,revision:result.revision}
}
async function savePersonalForm(form){
 if(personalSaving)return
 const message=()=>form.querySelector('#personalMessage')
 let value
 try{value=personalDraft(form)}catch(e){message().textContent=e.message;return}
 const scope=activeArchive,credential=archiveCredential()
 const current=()=>canWriteArchive()&&scope===activeArchive&&credential===archiveCredential()
 const update=p=>{commitState({...state,personalProfiles:[...(state.personalProfiles||[]).filter(x=>personalKey(x.identity)!==personalKey(p.identity)),p]});personalRevision++}
 if(profileFor(value.identity).revision!==value.revision){message().textContent='档案已更新，草稿保留。点击重新读取后编辑。';return}
 personalSaving=true
 const fields=form.querySelector('#personalFields');if(fields)fields.disabled=true
 message().textContent='正在保存…'
 try{
  let saved
  if(credential){
   const r=await archiveFetch('/personal/profiles',{method:'POST',headers:protectedHeaders(credential,{'Content-Type':'application/json'}),body:JSON.stringify(value)})
   if(!current())return
   if(await failedGuard(r))throw Error('档案同步暂停，草稿保留。')
   if(r.status!==200&&r.status!==409)throw Error('未确认保存，草稿保留。')
   const result=await r.json()
   if(!current())return
   if(r.status===409&&result&&Object.keys(result).length===0){message().textContent='服务器未返回当前版本，草稿保留。请先同步后重新读取。';return}
   saved=checkedPersonalReceipt(result,value,r.status===409)
   update(saved)
   if(r.status===409){message().textContent='其他设备已修改，草稿保留。重新读取后编辑。';return}
  }else{
   saved={...value,revision:crypto.randomUUID().replaceAll('-','')};update(saved)
  }
  form.dataset.revision=saved.revision
  const savedChallenges=new Map(saved.challenges.map(c=>[c.id,c.doneAt]))
  for(const row of form.querySelectorAll?.('[data-challenge]')||[])row.dataset.done=savedChallenges.get(row.dataset.challenge)||''
  if(form.elements?.completed)form.elements.completed.value=saved.completedAt?local(saved.completedAt).slice(0,10):''
  if(form.elements?.note)form.elements.note.value=saved.note
  const history=form.querySelector?.('#roundHistory');if(history)history.innerHTML=roundsMarkup(saved)
  setPersonalDirty(form,false)
  const summary=$('#personalSummary');if(summary)summary.textContent=personalSummary(saved)
  message().textContent='已保存。'
 }catch(e){if(current())message().textContent=e.message}finally{if(fields)fields.disabled=false;personalSaving=false}
}
function metadataMarkup(data){
 if(!data)return '<p>暂无已确认的对应资料，不按同名游戏自动匹配。</p>'
 const attrs=[['类型',data.genres?.join(' · ')],['发行日期',data.release],['开发商',data.developers?.join('、')],['发行商',data.publishers?.join('、')],['游戏模式',data.modes?.join(' · ')],['支持平台',data.systems?.join(' · ')],['语言',data.languages]]
 const images=[data.cover,...(data.shots||[])].filter(s=>typeof s==='string'&&s.startsWith('https://'))
 return '<h3>'+esc(data.name)+'</h3>'+(images.length?'<div class="shopGallery">'+images.map(src=>'<img class="galleryArt" loading="lazy" src="'+esc(src)+'" alt="">').join('')+'</div>':'')+(data.description?'<p>'+esc(data.description)+'</p>':'')+attrs.map(([k,v])=>'<div class="row"><div>'+k+'</div>'+esc(v||'未提供')+'</div>').join('')+'<small>'+esc(data.source)+' · '+(data.stale?'上次成功 ':'')+esc(data.checked?local(data.checked).replace('T',' '):'')+'</small>'
}
function metadataPanel(members){
 const selected=chosenPersonalVersion(members)?.[1]
 const row=selected&&selected.platform!=='Steam'&&selected.appId?selected:members.find(x=>x.platform!=='Steam'&&x.appId)
 if(!row||!archiveCredential())return ''
 const key=personalKey(personalIdentity(row))
 return '<details id="personalMetadata" data-key="'+esc(key)+'"><summary>游戏详细资料 · ' +esc(versionLabel(row))+'</summary><div id="metadataContent">'+(personalMetadata.has(key)?metadataMarkup(personalMetadata.get(key)):'<p>读取游戏资料…</p>')+'</div></details>'
}
async function loadMetadata(panel){
 const key=panel.dataset.key,host=panel.querySelector('#metadataContent')
 if(!host||!archiveCredential())return
 const [platform,kind,appId]=JSON.parse(key),scope=activeArchive,secret=archiveCredential()
 try{
  const r=await archiveFetch('/personal/metadata?'+new URLSearchParams({platform,appId}),{headers:protectedHeaders(secret)})
  if(scope!==activeArchive||secret!==archiveCredential())return
  if(await failedGuard(r))return
  if(r.status===404){host.innerHTML=metadataMarkup(null);return}
  if(!r.ok)throw Error()
  const data=await r.json()
  if(scope!==activeArchive||secret!==archiveCredential())return
  personalMetadata.set(key,data)
  if(personalMetadata.size>200)personalMetadata.delete(personalMetadata.keys().next().value)
  host.innerHTML=metadataMarkup(data)
 }catch{host.textContent='资料暂不可读取，请稍后重试。'}
}
function annualPanel(list,archive){
 const y=personalYear,r=report(list,y,null,archive),a=new Date(y,0,1)/1000,b=new Date(y+1,0,1)/1000
 const sessions=list.filter(x=>x.start<b&&x.end>a&&x.end>x.start)
 const months=Array.from({length:12},(_,i)=>total(list,new Date(y,i,1)/1000,new Date(y,i+1,1)/1000))
 const peak=Math.max(1,...months)
 let current=0,streak=0
 for(const d of r.days){current=d.seconds?current+1:0;streak=Math.max(streak,current)}
 const completed=profilesFor(archive).reduce((n,p)=>n+completionDates(p).filter(t=>t>=a&&t<b).length,0)
 return '<button data-tab="0">‹ 今天</button><h1>年度游戏报告</h1><section class="period"><button data-personal-year="-1">‹</button><b>'+y+' 年</b><button data-personal-year="1" '+(y>=new Date().getFullYear()?'disabled':'')+'>›</button></section><div class="hero">全年游玩<b>'+fmt(r.seconds)+'</b>'+r.active+' 天活跃 · '+r.ranking.length+' 款游戏 · '+sessions.length+' 场<div class="bars reportBars">'+months.map((n,i)=>'<span><i style="height:'+(4+85*n/peak)+'px"></i>'+(i+1)+'</span>').join('')+'</div></div><div class="prefBlock"><h2>个人年度足迹</h2><div class="row"><div>通关次数</div>'+completed+'</div><div class="row"><div>最长连续活跃</div>'+streak+' 天</div><div class="row"><div>最长单场</div>'+fmt(Math.max(0,...sessions.map(x=>Math.min(b,x.end)-Math.max(a,x.start))))+'</div></div>'+(typeof yearExport==='function'?yearExport(y,r,months):'')+'<h2>年度活动日历</h2><div class="heat year">'+r.days.map(d=>'<button class="level'+(d.seconds?Math.min(4,Math.ceil(d.seconds/3600)):0)+'" aria-label="'+esc(local(d.day/1000).slice(0,10)+' '+fmt(d.seconds))+'" data-annual-day="'+local(d.day/1000).slice(0,10)+'"></button>').join('')+'</div><p>只统计实际记录，时间重叠只计一次。</p><h2>年度游戏排行</h2>'+r.ranking.slice(0,15).map(x=>'<button class="row" data-game="'+esc(x.id)+'"><div>'+esc(x.title)+'</div>'+fmt(x.seconds)+'</button>').join('')
}
function milestonePanel(archive, games=[]){
 const labels=new Map(archive.map(x=>[personalKey(personalIdentity(x)),x.title]))
 const timeline=[]
 for(const p of state.personalProfiles||[]){const title=labels.get(personalKey(p.identity));if(!title)continue
  for(const t of completionDates(p))timeline.push({name:title,detail:'个人通关',time:t})
  for(const c of p.challenges)if(c.doneAt)timeline.push({name:c.title,detail:title+' · 个人挑战',time:c.doneAt})
 }
 for(const r of archive)if(r.kind!=='library'&&r.achievement)timeline.push({name:r.achievement,detail:r.title+' · 手动记录',time:r.end})
 for(const g of games)for(const a of g.recent||[])timeline.push({name:a.name,detail:g.title+' · Steam '+g.uid.slice(-6),time:a.time})
 timeline.sort((a,b)=>b.time-a.time)
 return '<h2>已读取的 Steam 成就</h2>'+(games.map(g=>'<div class="row"><div><strong>'+esc(g.title)+'</strong><small>Steam '+esc(g.uid.slice(-6))+' · '+esc(local(g.updated).slice(0,10))+'</small></div>'+g.unlocked+'/'+g.total+'</div>').join('')||'<p>打开游戏详情的成就页后，汇总已确认的快照。</p>')+'<h2>个人里程碑</h2>'+(timeline.slice(0,300).map(x=>'<div class="row"><div><strong>'+esc(x.name)+'</strong><small>'+esc(x.detail)+' · '+esc(local(x.time).slice(0,10))+'</small></div></div>').join('')||'<p>暂无里程碑。</p>')
}
let milestoneEpoch=0
async function loadMilestones(){
 const host=$('#milestoneContent'),scope=captureConnection(),epoch=++milestoneEpoch
 if(!host||!scope.key)return
 const current=()=>connectionCurrent(scope)&&host===$('#milestoneContent')&&epoch===milestoneEpoch
 try{
  const value=await scopedJSON('/personal/achievements',{scope})
  if(!current())return
  if(!Array.isArray(value))throw Error()
  host.innerHTML=milestonePanel(Object.values(state.data).filter(x=>!x.deleted),value)
 }catch{if(current())host.innerHTML+='<p>平台成就暂时无法读取。</p>'}
}

// Named, reusable library filters and portable personal records.
const shelfState=()=>state.personalShelves||{revision:0,items:[]}
const personalBundle=(archive=state)=>({format:'playlog-personal',version:1,profiles:archive.personalProfiles||[],shelves:archive.personalShelves?.items||[]})
const hasPersonal=b=>b.profiles.length+b.shelves.length>0
const localPersonal=()=>personalBundle(readArchive(''))
function hasLocalArchive(){
 try{const result=localArchiveRows().length||hasPersonal(localPersonal());localArchiveReadFailure=null;return result}
 catch(e){if(!(e instanceof ArchiveReadError))throw e;localArchiveReadFailure=e;return false}
}
let shelfMessage='',bundleMessage=''
const bounded=(v,n,required=false)=>typeof v==='string'&&v.length<=n&&!v.includes('\0')&&(!required||v.trim().length>0)
const validDate=v=>v===null||Number.isSafeInteger(v)&&v>0&&v<=now()+300
function checkedBundle(b){
 if(!b||b.format!=='playlog-personal'||b.version!==1||!Array.isArray(b.profiles)||b.profiles.length>10000||!Array.isArray(b.shelves)||b.shelves.length>50)throw Error('不是有效的 PlayLog 个人档案')
 const ids=new Set(),sids=new Set(),names=new Set()
 const profiles=b.profiles.map(p=>{
  const id=p?.identity
  if(!id||!bounded(id.platform,120,true)||!['id','title'].includes(id.kind)||!bounded(id.value,id.kind==='id'?256:300,true)||!personalStatuses.includes(p.status)||typeof p.favorite!=='boolean'||!(p.rating===null||Number.isInteger(p.rating)&&p.rating>=1&&p.rating<=10)||!bounded(p.note,2000)||!validDate(p.completedAt)||!Array.isArray(p.collections)||p.collections.length>12||!p.collections.every(x=>bounded(x,40,true))||!Array.isArray(p.challenges)||p.challenges.length>30)throw Error('个人档案格式无效')
  const identity={platform:normalizedGameValue(id.platform),kind:id.kind,value:id.kind==='title'?normalizedGameValue(id.value):id.value.trim()}
  const key=personalKey(identity)
  if(ids.has(key))throw Error('档案存在重复游戏')
  ids.add(key);const challengeIDs=new Set()
  const challenges=p.challenges.map(c=>{if(!c||typeof c.id!=='string'||!/^[a-zA-Z0-9-]{1,80}$/.test(c.id)||challengeIDs.has(c.id)||!bounded(c.title,120,true)||!validDate(c.doneAt??null))throw Error('个人挑战格式无效');challengeIDs.add(c.id);return {id:c.id,title:c.title.trim(),doneAt:c.doneAt??null}})
  const history=Object.hasOwn(p,'pastCompletions')?p.pastCompletions:[]
  if(!Array.isArray(history)||history.length>100||!history.every(t=>t!==null&&validDate(t)))throw Error('通关历史格式无效')
  const pastCompletions=[...new Set(history)].sort((a,b)=>a-b)
  return {identity,revision:'',status:p.status,favorite:p.favorite,rating:p.rating,collections:[...new Set(p.collections.map(v=>v.trim()))],note:p.note.trim(),completedAt:p.completedAt,challenges,...(pastCompletions.length?{pastCompletions}:{})}
 })
 const shelves=b.shelves.map(s=>{
  if(!s||typeof s.id!=='string'||!/^[a-zA-Z0-9-]{1,80}$/.test(s.id)||sids.has(s.id)||!bounded(s.name,40,true)||names.has(normalizedGameValue(s.name))||!bounded(s.platform,120)||!['','收藏',...personalStatuses].includes(s.progress)||!bounded(s.collection,40)||!bounded(s.search,120))throw Error('收藏夹格式无效')
  sids.add(s.id);names.add(normalizedGameValue(s.name));return {id:s.id,name:s.name.trim(),platform:s.platform.trim(),progress:s.progress,collection:s.collection.trim(),search:s.search.trim()}
 })
 return {format:'playlog-personal',version:1,profiles,shelves}
}
function mergePersonalLocal(bundle){
 const b=checkedBundle(bundle),old=shelfState(),stored=state.personalProfiles||[],ids=new Set(stored.map(p=>personalKey(p.identity))),names=new Set(old.items.map(s=>normalizedGameValue(s.name))),sids=new Set(old.items.map(s=>s.id))
 const profiles=b.profiles.filter(p=>!ids.has(personalKey(p.identity))).map(p=>({...p,revision:crypto.randomUUID().replaceAll('-','')}))
 const shelves=b.shelves.filter(s=>!sids.has(s.id)&&!names.has(normalizedGameValue(s.name)))
 if(stored.length+profiles.length>10000||old.items.length+shelves.length>50)throw Error('超过档案容量，未导入')
 // One localStorage write; no partial import or overwrite.
 commitState({...state,personalProfiles:[...stored,...profiles],personalShelves:{revision:old.revision+(shelves.length?1:0),items:[...old.items,...shelves]}})
 personalRevision++
 return {profilesAdded:profiles.length,profilesRetained:b.profiles.length-profiles.length,shelvesAdded:shelves.length,shelvesRetained:b.shelves.length-shelves.length}
}
function applyShelf(s){shelfPlatform=s.platform;progressFilter=s.progress;collectionFilter=s.collection;query=s.search;detail='';tab=1;draw();scrollTo(0,0)}
function savedShelvesPage(){
 const rows=shelfState().items
 return '<button data-tab="1">‹ 游戏库</button><h1>收藏夹</h1><div class="prefBlock"><h2>智能列表</h2><p>当前筛选可保存为自动更新的游戏列表。</p><div class="challengeLine"><input id="shelfName" maxlength="40" placeholder="列表名称"><button id="saveShelf" class="primary">保存当前筛选</button></div><p role="status">'+esc(shelfMessage)+'</p>'+rows.map(s=>'<div class="savedShelf"><button data-use-shelf="'+esc(s.id)+'"><div><strong>'+esc(s.name)+'</strong><small>'+esc([s.platform,s.progress,s.collection,s.search].filter(Boolean).join(' · ')||'全部游戏')+'</small></div></button><button data-delete-shelf="'+esc(s.id)+'" aria-label="移除 '+esc(s.name)+'">移除</button></div>').join('')+'</div><div class="prefBlock"><h2>游戏收藏</h2>'+[...new Set((state.personalProfiles||[]).flatMap(p=>p.collections))].sort().map(t=>'<button class="row" data-tag-shelf="'+esc(t)+'">'+esc(t)+'<small>查看 ›</small></button>').join('')+'</div>'
}
async function saveShelves(items){
 if(personalSaving)return false
 const old=shelfState(),scope=activeArchive,key=archiveCredential()
 const current=()=>scope===activeArchive&&key===archiveCredential()
 personalSaving=true
 try{
  if(key){
   const r=await archiveFetch('/personal/shelves',{method:'POST',headers:protectedHeaders(key,{'Content-Type':'application/json'}),body:JSON.stringify({revision:old.revision,items})})
   if(!current()||await failedGuard(r))throw Error('档案连接已变更')
   if(r.status!==200&&r.status!==409)throw Error('无法保存列表')
   const value=await r.json();if(!current())return false
   commitState({...state,personalShelves:value});personalRevision++
   if(r.status===409)throw Error('其他设备已修改列表，请重新选择')
  }else{commitState({...state,personalShelves:{revision:old.revision+1,items}});personalRevision++}
  shelfMessage='已保存';return true
 }catch(e){shelfMessage=e.message;return false}
 finally{personalSaving=false;if(current()&&detail==='@shelves')draw()}
}
function validateBundleReceipt(result,bundle){
 const counts=['profilesAdded','profilesRetained','shelvesAdded','shelvesRetained']
 if(!result||!counts.every(k=>Number.isSafeInteger(result[k])&&result[k]>=0)||result.profilesAdded+result.profilesRetained!==bundle.profiles.length||result.shelvesAdded+result.shelvesRetained!==bundle.shelves.length)throw Error('无法确认导入回执。原文件保留，可刷新后检查或安全重试。')
 return result
}
async function transferBundle(file){
 if(!file||personalSaving||archiveImporting)return
 const scope=captureConnection(),key=scope.key
 const current=()=>connectionCurrent(scope)
 personalSaving=true
 try{
  if(file.size>8000000)throw Error('备份超过 8 MB')
  const b=checkedBundle(JSON.parse(await file.text()))
  if(!current())return
  if(!confirm('合并 '+b.profiles.length+' 个个人档案和 '+b.shelves.length+' 个智能列表？已有条目保留。'))return
  let result
  if(key){
   result=await scopedJSON('/personal/import',{method:'POST',body:b,scope,errorMessage:'无法确认导入结果，原档案保留'})
   if(!current())return
   validateBundleReceipt(result,b)
   personalRevision++
  }else result=mergePersonalLocal(b)
  bundleMessage='新增 '+result.profilesAdded+' 个档案、'+result.shelvesAdded+' 个列表；保留已有 '+(result.profilesRetained+result.shelvesRetained)+' 项。'
 }catch(e){if(current())bundleMessage=e.message}
 finally{personalSaving=false;if(current()){if(tab===3&&profilePane==='backup')draw();if(key)await sync()}}
}
async function exportPersonal(){
 if(personalSaving||archiveImporting)return
 const scope=captureConnection(),key=scope.key
 const current=()=>connectionCurrent(scope)
 personalSaving=true
 try{
  let bundle=personalBundle()
  if(key){
   bundle=await scopedJSON('/personal/bundle',{scope,errorMessage:'无法读取服务端备份，请稍后重试'})
  }
  checkedBundle(bundle) // Refuse malformed exports, without silently altering valid fields.
  if(current())download(JSON.stringify(bundle,null,2),'PlayLog-个人档案.json')
 }catch(e){if(current()){bundleMessage=e.message;if(tab===3&&profilePane==='backup')draw()}}
 finally{personalSaving=false}
}


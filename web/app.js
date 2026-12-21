const $=s=>document.querySelector(s),main=$('main'),editor=$('#editor'),modal=$('dialog')
const tabs=['今天','游戏库','足迹','我的','游玩统计','发现']
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>'&#'+c.charCodeAt(0)+';')
const local=t=>{let d=new Date(t*1000);return new Date(d-d.getTimezoneOffset()*60000).toISOString().slice(0,19)}
const now=()=>Math.floor(Date.now()/1000)
const fmt=s=>Math.floor(s/3600)+'h '+Math.floor(s%3600/60)+'m'
const zeroProof=()=>({cursor:0,checkpoint:'0'.repeat(32)})
const validProof=p=>p&&Number.isSafeInteger(p.cursor)&&p.cursor>=0&&/^[a-f0-9]{32}$/.test(p.checkpoint||'')
const proofHeaders=p=>({'X-PlayLog-Cursor':String(p.cursor),'X-PlayLog-Checkpoint':p.checkpoint})
function responseProof(response,cursor){
 const raw=response.headers?.get('X-PlayLog-Cursor')
 if(typeof raw!=='string'||!/^\d{1,18}$/.test(raw))throw Error('未确认历史游标')
 const proof={cursor:Number(raw),checkpoint:response.headers?.get('X-PlayLog-Checkpoint')}
 if(!validProof(proof)||proof.cursor!==cursor)throw Error('未确认历史校验')
 return proof
}
// One deadline covers a whole sync pass (including response bodies). Other API
// actions get their own deadline. AbortController supports older Safari engines.
const archiveTimeoutMS=30000
function deadlineSignal(ms=archiveTimeoutMS){
 if(typeof AbortSignal!=='undefined'&&typeof AbortSignal.timeout==='function')return AbortSignal.timeout(ms)
 if(typeof AbortController!=='undefined'&&typeof setTimeout==='function'){
  const controller=new AbortController()
  setTimeout(()=>controller.abort(),ms)
  return controller.signal
 }
}
function archiveFetch(path,options={},signal=deadlineSignal()){
 assertArchiveWriter()
 if(signal?.aborted)return Promise.reject(Error('请求超时，请重试'))
 return fetch(path,signal?{...options,signal}:options)
}
const blankArchive=()=>({data:{},queue:{},cursor:0})
class ArchiveReadError extends Error{
 constructor(key){super('本机档案无法读取。原始数据已保留。');this.key=key}
}
let archiveReadFailure=null,localArchiveReadFailure=null
const objectMap=value=>value!==null&&typeof value==='object'&&!Array.isArray(value)
const validCachedRow=(id,row)=>objectMap(row)&&row.id===id&&typeof row.title==='string'&&typeof row.platform==='string'&&Number.isFinite(row.start)&&Math.abs(row.start)<=8640000000000&&Number.isFinite(row.end)&&Math.abs(row.end)<=8640000000000&&Number.isSafeInteger(row.rev)&&row.rev>=0
function parseArchive(raw,key){
 try{
  const value=JSON.parse(raw)
  if(!objectMap(value)||!objectMap(value.data))throw Error()
  // Older local-only archives may omit queue/cursor. A present but invalid
  // field is never silently dropped. Retain all unknown fields for upgrades.
  if(!Object.hasOwn(value,'queue'))value.queue={}
  if(!Object.hasOwn(value,'cursor'))value.cursor=0
  if(!objectMap(value.queue)||!Number.isSafeInteger(value.cursor)||value.cursor<0||
     !Object.entries(value.data).every(([id,row])=>validCachedRow(id,row))||
     !Object.entries(value.queue).every(([id,row])=>validCachedRow(id,row))||
     (Object.hasOwn(value,'conflicts')&&!objectMap(value.conflicts)))throw Error()
  for(const groups of [value.groups,value.localGroups]){
   if(groups!=null&&(!objectMap(groups)||!Array.isArray(groups.groups)||!groups.groups.every(g=>objectMap(g)&&Array.isArray(g.members)&&g.members.every(objectMap))))throw Error()
  }
  if(value.personalProfiles!=null&&(!Array.isArray(value.personalProfiles)||!value.personalProfiles.every(p=>objectMap(p)&&objectMap(p.identity)&&Array.isArray(p.collections)&&Array.isArray(p.challenges)&&p.challenges.every(objectMap))))throw Error()
  if(value.personalShelves!=null&&(!objectMap(value.personalShelves)||!Array.isArray(value.personalShelves.items)||!value.personalShelves.items.every(objectMap)))throw Error()
  return value
 }catch{throw new ArchiveReadError(key)}
}
const corruptBackupKey=key=>'playlogCorruptBackup:'+key
function archiveFailureScreen(){
 if(!canWriteArchive()){writerScreen();return}
 $('#sync').textContent='档案读取失败 · 同步暂停'
 const add=$('#add');if(add)add.disabled=true
 $('nav').hidden=true
 main.innerHTML='<h1>需要恢复本机档案</h1><div class="prefBlock"><p role="alert">浏览器无法读取此档案。PlayLog 已停止写入和同步，原始内容未被覆盖。</p><p>请先导出原始文件并妥善保管。仅在确认后，才保留副本并重建该档案；无法解析的未上传记录不会自动恢复。</p><button class="primary" id="exportCorruptArchive">导出原始文件</button> <button id="retryCorruptArchive">重新读取</button><p><button id="resetCorruptArchive">保留副本并重建</button></p></div>'
}
function reportArchiveReadFailure(error){
 archiveReadFailure=error;archiveFailureScreen()
}
function recoverCorruptArchive(){
 if(!archiveReadFailure)return
 const key=archiveReadFailure.key,backup=corruptBackupKey(key)
 if(!confirm('仅重建无法读取的档案，并在浏览器中保留原始内容。未上传数据不会自动恢复。确认继续？'))return
 try{
  assertArchiveWriter()
  const raw=localStorage[key]
  if(typeof raw!=='string')throw Error('原始文件无法读取，不执行重建。')
  if(localStorage[backup]!==undefined&&localStorage[backup]!==raw)throw Error('已有不同的恢复副本，不能覆盖。请先导出并妥善保留。')
  localStorage[backup]=raw
  if(key==='playlog')localStorage.playlogScoped='1'
  else localStorage[key]=JSON.stringify(blankArchive())
 }catch(e){alert('无法安全重建。原始内容仍保留。'+(e.message||''));return}
 location.reload()
}
function corruptBackupsMarkup(){
 const keys=Object.keys(localStorage).filter(key=>key.startsWith('playlogCorruptBackup:'))
 return keys.length?'<div class="prefBlock"><h2>档案恢复副本</h2><p>原始文件可能无法解析；请保存到安全位置，不要清除站点数据。</p>'+keys.map(key=>'<button data-export-corrupt="'+esc(key)+'">导出 '+(key.endsWith(':playlogLocal')?'本机':key.endsWith(':playlog')?'旧版':'云端缓存 '+esc(key.slice(-6)))+' 原始文件</button>').join(' ')+'</div>':''
}
function exportCorrupt(key){
 try{
  const raw=localStorage[key]
  if(typeof raw!=='string')throw Error()
  download(raw,'PlayLog-原始档案.txt')
 }catch{alert('暂时无法导出原始文件。请勿清除站点数据。')}
}
function protectedHeaders(key,extra={}){
 assertArchiveWriter()
 if(archiveReadFailure||!activeArchive||archiveMismatch||!validProof(state.proof))throw Error('请先完成档案同步')
 return {Authorization:'Bearer '+key,'X-PlayLog-Archive':activeArchive,...proofHeaders(state.proof),...extra}
}
class ArchiveStorageError extends Error{
 constructor(){super('本机存储写入失败。请检查浏览器剩余空间或存储权限后重试；不要清除 PlayLog 站点数据。')}
}
// Same-origin tabs share the archive and connection pointer. Web Locks provide
// one writable document; the raw snapshot check also detects older clients or
// browsers without Locks. The fallback check/write is not an atomic lock.
let writerMode='waiting',writerRelease=null,writerRawKey=null,writerRaw
const canWriteArchive=()=>writerMode==='owned'||writerMode==='fallback'
class ArchiveConcurrencyError extends ArchiveStorageError{
 constructor(){super();this.message='另一页面正在使用或已修改档案。请保留未保存内容，关闭其他页面后重新读取。'}
}
function writerScreen(){
 const waiting=writerMode==='waiting'
 $('#sync').textContent=waiting?'正在确认档案':'多页面保护 · 已暂停'
 const add=$('#add');if(add)add.disabled=true
 $('nav').hidden=true
 main.innerHTML='<h1>'+ (waiting?'正在确认档案':'此页面已暂停')+'</h1><div class="prefBlock"><p role="status">'+(waiting?'正在确认本页面能否安全使用档案。':'另一个页面可能正在使用或已修改档案。为避免覆盖记录，此页面已暂停档案写入和同步。请先关闭其他 PlayLog 页面；如有尚未保存的编辑，请先自行保留，再重新读取。')+'</p><button class="primary" id="reloadWriter">重新读取</button></div>'
}
function pauseWriter(render=true){
 writerMode='paused'
 if(writerRelease){const release=writerRelease;writerRelease=null;release()}
 if(render)writerScreen()
}
function rememberArchiveRaw(){
 writerRawKey=archiveKey(activeArchive);writerRaw=localStorage[writerRawKey]
}
function assertArchiveWriter(){
 if(!canWriteArchive())throw new ArchiveConcurrencyError()
 if(writerRawKey!==null&&writerRawKey===archiveKey(activeArchive)){
  let raw
  try{raw=localStorage[writerRawKey]}catch{throw new ArchiveStorageError()}
  if(raw!==writerRaw){pauseWriter();throw new ArchiveConcurrencyError()}
 }
}
function commitState(next){
 assertArchiveWriter()
 if(archiveReadFailure)throw archiveReadFailure
 const key=archiveKey(activeArchive)
 let raw
 try{raw=JSON.stringify(next);localStorage[key]=raw}
 catch{throw new ArchiveStorageError()}
 writerRawKey=key;writerRaw=raw;state=next
}
function pauseHistory(history,legacy=false){
 if(!canWriteArchive())return
 archiveMismatch=true;historyMismatch=history;legacyUnverified=legacy;recorderSnapshot=null;recorderKey='';paintRecorder()
 $('#sync').textContent=legacy?'旧版修改待确认 · 同步暂停':history?'服务器历史已回退或不同 · 同步暂停':'服务器档案已变化 · 请重新连接'
 if(tab===3&&profilePane==='advanced')draw();if(tab===5&&typeof paintShop==='function')paintShop()
}
async function failedGuard(response){
 if(response.status!==412)return false
 let body={};try{body=await response.json()}catch{}
 pauseHistory(body.error==='history_changed');return true
}
const archiveKey=id=>id?'playlogRemote:'+id:'playlogLocal'
const readArchive=id=>{
 const key=archiveKey(id)
 let raw
 try{raw=localStorage[key]}catch{throw new ArchiveReadError(key)}
 const value=raw===undefined||raw===null?blankArchive():parseArchive(raw,key)
 if(!id){value.queue={};value.conflicts={};value.cursor=0}
 return value
}
// Old versions used one shared file for independent and server data. Never guess
// which server owns a prior queue. Keep a recoverable copy of ambiguous archives.
function initializeArchive(){
 if(!localStorage.playlogScoped){
 try{
  if(localStorage.playlog!==undefined){
   const old=parseArchive(localStorage.playlog,'playlog')
   const independent=!localStorage.key&&!old.cursor&&!Object.values(old.data).some(x=>x.rev>0)
   if(independent&&localStorage.playlogLocal===undefined)localStorage.playlogLocal=localStorage.playlog
   else{
    if(localStorage.playlogRecovery!==undefined&&localStorage.playlogRecovery!==localStorage.playlog)throw new ArchiveReadError('playlog')
    localStorage.playlogRecovery=localStorage.playlog
   }
  }
  localStorage.playlogScoped='1'
 }catch(e){archiveReadFailure=e instanceof ArchiveReadError?e:new ArchiveReadError('playlog')}
}
 activeArchive=localStorage.key&&/^[a-f0-9]{32}$/.test(localStorage.playlogActiveArchive||'')?localStorage.playlogActiveArchive:''
 try{rememberArchiveRaw();if(!archiveReadFailure)state=readArchive(activeArchive)}catch(e){archiveReadFailure=e instanceof ArchiveReadError?e:new ArchiveReadError(archiveKey(activeArchive))}
 if(state.conflict){state.conflicts??={};state.conflicts[state.conflict]=409;delete state.conflict}
}
let activeArchive=''
let state=blankArchive(),tab=0,detail='',day='',query='',profilePane='',busy=false,editing,shelfPlatform='',shelfOrder='recent',shelfGrid=typeof layoutShelfGrid==='function'?layoutShelfGrid():localStorage.shelfGrid!=='list',archiveImporting=false,archiveNote='',archiveMismatch=false,historyMismatch=false,legacyUnverified=false,steamActivityError=false
const save=()=>commitState(state)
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
 '<label>收藏夹<input name="collections" maxlength="400" value="'+esc(p.collections.join('，'))+'" placeholder="独立游戏，周末游玩"></label><label>个人笔记<textarea name="note" maxlength="2000">'+esc(p.note)+'</textarea></label>'+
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
 const draft={identity,revision:form.dataset.revision,status,favorite:form.elements.favorite.checked,rating:rating?Number(rating):null,collections,note:form.elements.note.value,completedAt,challenges}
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
 const scope=activeArchive,credential=localStorage.key
 const current=()=>canWriteArchive()&&scope===activeArchive&&credential===localStorage.key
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
 if(!row||!localStorage.key)return ''
 const key=personalKey(personalIdentity(row))
 return '<details id="personalMetadata" data-key="'+esc(key)+'"><summary>游戏详细资料 · ' +esc(versionLabel(row))+'</summary><div id="metadataContent">'+(personalMetadata.has(key)?metadataMarkup(personalMetadata.get(key)):'<p>读取游戏资料…</p>')+'</div></details>'
}
async function loadMetadata(panel){
 const key=panel.dataset.key,host=panel.querySelector('#metadataContent')
 if(!host||!localStorage.key)return
 const [platform,kind,appId]=JSON.parse(key),scope=activeArchive,secret=localStorage.key
 try{
  const r=await archiveFetch('/personal/metadata?'+new URLSearchParams({platform,appId}),{headers:protectedHeaders(secret)})
  if(scope!==activeArchive||secret!==localStorage.key)return
  if(await failedGuard(r))return
  if(r.status===404){host.innerHTML=metadataMarkup(null);return}
  if(!r.ok)throw Error()
  const data=await r.json()
  if(scope!==activeArchive||secret!==localStorage.key)return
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
 const completed=profilesFor(archive).filter(p=>p.completedAt>=a&&p.completedAt<b).length
 return '<button data-tab="0">‹ 今天</button><h1>年度游戏报告</h1><section class="period"><button data-personal-year="-1">‹</button><b>'+y+' 年</b><button data-personal-year="1" '+(y>=new Date().getFullYear()?'disabled':'')+'>›</button></section><div class="hero">全年游玩<b>'+fmt(r.seconds)+'</b>'+r.active+' 天活跃 · '+r.ranking.length+' 款游戏 · '+sessions.length+' 场<div class="bars reportBars">'+months.map((n,i)=>'<span><i style="height:'+(4+85*n/peak)+'px"></i>'+(i+1)+'</span>').join('')+'</div></div><div class="prefBlock"><h2>个人年度足迹</h2><div class="row"><div>通关档案</div>'+completed+'</div><div class="row"><div>最长连续活跃</div>'+streak+' 天</div><div class="row"><div>最长单场</div>'+fmt(Math.max(0,...sessions.map(x=>Math.min(b,x.end)-Math.max(a,x.start))))+'</div></div><h2>年度活动日历</h2><div class="heat year">'+r.days.map(d=>'<button class="level'+(d.seconds?Math.min(4,Math.ceil(d.seconds/3600)):0)+'" aria-label="'+esc(local(d.day/1000).slice(0,10)+' '+fmt(d.seconds))+'" data-annual-day="'+local(d.day/1000).slice(0,10)+'"></button>').join('')+'</div><p>只统计实际记录，时间重叠只计一次。</p><h2>年度游戏排行</h2>'+r.ranking.slice(0,15).map(x=>'<button class="row" data-game="'+esc(x.id)+'"><div>'+esc(x.title)+'</div>'+fmt(x.seconds)+'</button>').join('')
}
function milestonePanel(archive, games=[]){
 const labels=new Map(archive.map(x=>[personalKey(personalIdentity(x)),x.title]))
 const timeline=[]
 for(const p of state.personalProfiles||[]){const title=labels.get(personalKey(p.identity));if(!title)continue
  if(p.completedAt)timeline.push({name:title,detail:'个人通关',time:p.completedAt})
  for(const c of p.challenges)if(c.doneAt)timeline.push({name:c.title,detail:title+' · 个人挑战',time:c.doneAt})
 }
 for(const r of archive)if(r.kind!=='library'&&r.achievement)timeline.push({name:r.achievement,detail:r.title+' · 手动记录',time:r.end})
 for(const g of games)for(const a of g.recent||[])timeline.push({name:a.name,detail:g.title+' · Steam '+g.uid.slice(-6),time:a.time})
 timeline.sort((a,b)=>b.time-a.time)
 return '<h2>已读取的 Steam 成就</h2>'+(games.map(g=>'<div class="row"><div><strong>'+esc(g.title)+'</strong><small>Steam '+esc(g.uid.slice(-6))+' · '+esc(local(g.updated).slice(0,10))+'</small></div>'+g.unlocked+'/'+g.total+'</div>').join('')||'<p>打开游戏详情的成就页后，汇总已确认的快照。</p>')+'<h2>个人里程碑</h2>'+(timeline.slice(0,300).map(x=>'<div class="row"><div><strong>'+esc(x.name)+'</strong><small>'+esc(x.detail)+' · '+esc(local(x.time).slice(0,10))+'</small></div></div>').join('')||'<p>暂无里程碑。</p>')
}
async function loadMilestones(){
 const host=$('#milestoneContent')
 if(!host||!localStorage.key)return
 const scope=activeArchive,secret=localStorage.key
 try{
  const r=await archiveFetch('/personal/achievements',{headers:protectedHeaders(secret)})
  if(scope!==activeArchive||secret!==localStorage.key)return
  if(await failedGuard(r))return
  if(!r.ok)throw Error()
  const value=await r.json()
  if(scope===activeArchive&&secret===localStorage.key&&profilePane==='milestones'&&Array.isArray(value))host.innerHTML=milestonePanel(Object.values(state.data).filter(x=>!x.deleted),value)
 }catch{host.innerHTML+='<p>平台成就暂时无法读取。</p>'}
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
  return {identity,revision:'',status:p.status,favorite:p.favorite,rating:p.rating,collections:[...new Set(p.collections.map(v=>v.trim()))],note:p.note.trim(),completedAt:p.completedAt,challenges}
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
 const old=shelfState(),scope=activeArchive,key=localStorage.key
 const current=()=>scope===activeArchive&&key===localStorage.key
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
function backupPage(){
 return '<button class="backLink" data-profile-pane="home">‹ 我的</button><h1>个人档案备份</h1><div class="prefBlock"><div class="row"><div>个人游戏档案</div>'+(state.personalProfiles||[]).length+'</div><div class="row"><div>智能列表</div>'+shelfState().items.length+'</div><p>备份进度、评分、收藏、笔记、挑战与智能列表。不含账号凭据、平台授权或游玩场次。</p><button id="exportPersonal" class="primary">导出备份</button><label class="importButton">导入备份<input id="importPersonal" type="file" accept=".json,application/json"></label><p>仅新增缺失条目，保留现有档案与原文件。</p><p role="status">'+esc(bundleMessage)+'</p></div>'
}
async function transferBundle(file){
 if(!file||personalSaving||archiveImporting)return
 const scope=activeArchive,key=localStorage.key
 const current=()=>scope===activeArchive&&key===localStorage.key
 personalSaving=true
 try{
  if(file.size>8000000)throw Error('备份超过 8 MB')
  const b=checkedBundle(JSON.parse(await file.text()))
  if(!current())return
  if(!confirm('合并 '+b.profiles.length+' 个个人档案和 '+b.shelves.length+' 个智能列表？已有条目保留。'))return
  let result
  if(key){
   const r=await archiveFetch('/personal/import',{method:'POST',headers:protectedHeaders(key,{'Content-Type':'application/json'}),body:JSON.stringify(b)})
   if(!current()||await failedGuard(r)||!r.ok)throw Error('无法确认导入结果，原档案保留')
   result=await r.json();if(!current())return
   personalRevision++
  }else result=mergePersonalLocal(b)
  bundleMessage='新增 '+result.profilesAdded+' 个档案、'+result.shelvesAdded+' 个列表；保留已有 '+(result.profilesRetained+result.shelvesRetained)+' 项。'
 }catch(e){if(current())bundleMessage=e.message}
 finally{personalSaving=false;if(current()){draw();if(key)await sync()}}
}
async function exportPersonal(){
 if(personalSaving||archiveImporting)return
 const scope=activeArchive,key=localStorage.key
 const current=()=>scope===activeArchive&&key===localStorage.key
 personalSaving=true
 try{
  let bundle=personalBundle()
  if(key){
   const r=await archiveFetch('/personal/bundle',{headers:protectedHeaders(key)})
   if(!current()||await failedGuard(r)||!r.ok)throw Error('无法读取服务端备份，请稍后重试')
   bundle=await r.json()
  }
  if(current())download(JSON.stringify(bundle,null,2),'PlayLog-个人档案.json')
 }catch(e){if(current()){bundleMessage=e.message;draw()}}
 finally{personalSaving=false}
}

function selectArchive(id){
 assertArchiveWriter()
 // Validate the destination before changing the current identity or saving.
 const same=id===activeArchive,key=archiveKey(id)
 let targetRaw
 try{targetRaw=localStorage[key]}catch{throw new ArchiveReadError(key)}
 const next=readArchive(id)
 save()
 if(!same&&localStorage[key]!==targetRaw){pauseWriter();throw new ArchiveConcurrencyError()}
 if(id)localStorage.playlogActiveArchive=id
 else delete localStorage.playlogActiveArchive
 activeArchive=id;if(!same){state=next;writerRawKey=key;writerRaw=targetRaw}
 groupSelected.clear();groupQuery='';detail='';day='';query='';shelfMessage='';bundleMessage='';progressFilter='';collectionFilter='';personalChoice='';archiveNote='';archiveMismatch=false;historyMismatch=false;legacyUnverified=false;steamActivityError=false
 if(typeof resetFootprint==='function')resetFootprint()
 if(typeof ensureShopScope==='function')ensureShopScope()
}
async function readArchiveIdentity(credential,signal=deadlineSignal()){
 const response=await archiveFetch('/archive/info',{headers:{Authorization:'Bearer '+credential}},signal)
 if(!response.ok)throw response
 const result=await response.json()
 if(!/^[a-f0-9]{32}$/.test(result.id||''))throw Error('无法确认服务器档案')
 return result.id
}
const localArchiveRows=()=>Object.values(readArchive('').data).filter(x=>!x.deleted)
async function copyLocalArchive(){
 if(busy||groupSaving||personalSaving||archiveImporting||archiveMismatch||!activeArchive||!localStorage.key||!validProof(state.proof))return
 const credential=localStorage.key,id=activeArchive
 let rows,personal
 try{rows=localArchiveRows();personal=localPersonal()}catch(e){if(e instanceof ArchiveReadError){reportArchiveReadFailure(e);return}throw e}
 if(!rows.length&&!hasPersonal(personal))return
 if(!confirm('将 '+rows.length+' 条本机记录、'+personal.profiles.length+' 个游戏档案与 '+personal.shelves.length+' 个智能列表合并到当前服务器？现有服务器版本和本机原件均保留。'))return
 archiveImporting=true
 try{
  if(await readArchiveIdentity(credential)!==id)throw Error('服务器档案已变化')
  if(credential!==localStorage.key||id!==activeArchive)return
  const fields=['id','title','platform','device','start','end','rev','account','note','status','cover','achievement','appId','kind','minutes']
  const clean=rows.map(row=>Object.fromEntries(fields.filter(k=>row[k]!=null).map(k=>[k,row[k]])))
  const result=await archiveFetch('/archive/import',{method:'POST',headers:protectedHeaders(credential,{'Content-Type':'application/json'}),body:JSON.stringify({archiveId:id,rows:clean,...(hasPersonal(personal)?{personal}:{})})})
  if(await failedGuard(result))throw Error('档案保护')
  if(!result.ok)throw Error('合并失败')
  const receipt=await result.json()
  if(credential!==localStorage.key||id!==activeArchive)return
  archiveNote='新增 '+receipt.added+' 条 · 已存在 '+receipt.existing+' 条 · 保留服务器版本 '+receipt.retained+' 条'+(receipt.personal?' · 新增个人档案 '+receipt.personal.profilesAdded+' 个 / 智能列表 '+receipt.personal.shelvesAdded+' 个':'')
 }catch{archiveNote='暂未确认合并结果，原档案保留，可重试。'}
 finally{archiveImporting=false}
 draw();await sync()
}
async function connectArchive(credential){
 if(!canWriteArchive()||archiveReadFailure||busy||groupSaving||archiveImporting||!credential)return
 busy=true
 try{
  const id=await readArchiveIdentity(credential)
  selectArchive(id);localStorage.key=credential
  recorderSnapshot=null;recorderKey=''
  $('#sync').textContent='已连接';draw()
 }catch(e){if(e instanceof ArchiveReadError)reportArchiveReadFailure(e);else alert('无法确认服务器连接，请检查密钥和服务端版本。');return}
 finally{busy=false}
 await sync()
 if(!archiveMismatch)draw()
 if(!archiveMismatch&&validProof(state.proof)&&hasLocalArchive())await copyLocalArchive()
}
let recorderSnapshot=null,recorderReceived=0,recorderFailed=false,recorderLoading=false,recorderKey=''
function recorderState(device,stamp=Date.now()){
 if(device.state==='stopped')return 'stopped'
 const elapsed=(stamp-recorderReceived)/1000
 if(recorderFailed||elapsed<0||Math.max(0,recorderSnapshot.serverTime-device.lastSeen)+elapsed>recorderSnapshot.expiresAfter)return 'unknown'
 return device.state
}
const recorderLabels={playing:'正在游玩',idle:'等待游戏',stopped:'上次已停止',unknown:'状态未知'}
function activeRecorderGames(device){
 return recorderState(device)==='playing'?device.sessions.filter(x=>!state.data[x.id]):[]
}
function recorderMarkup(full=false){
 if(recorderKey!==localStorage.key||!localStorage.key)return ''
 if(!recorderSnapshot?.devices.length){
  const message=recorderFailed?'电脑状态暂不可读取':recorderSnapshot?'尚无已连接的电脑记录器。':'正在确认电脑状态…'
  return full?'<p role="status">'+message+'</p>':'<div class="prefBlock"><div class="recorderHeading"><h2>电脑记录器</h2><button id="deviceStatus">设备状态 ›</button></div><small role="status">'+message+'</small></div>'
 }
 const devices=recorderSnapshot.devices
 const games=devices.flatMap(d=>activeRecorderGames(d).map(g=>({g,d})))
 if(full)return '<div class="prefBlock">'+devices.map(d=>'<div class="recorderDevice"><strong>'+esc(d.name)+'</strong><span class="recorderState '+recorderState(d)+'">'+esc(recorderLabels[recorderState(d)]||'状态未知')+'</span><small>最后连接 '+esc(local(d.lastSeen).replace('T',' '))+'</small>'+activeRecorderGames(d).map(g=>'<div class="liveGame">'+art(g)+'<div><strong>'+esc(g.title)+'</strong><small>'+esc(g.platform)+'</small></div><em>'+fmt(g.end-g.start)+'</em></div>').join('')+'</div>').join('')+'</div>'
 return '<div class="prefBlock"><div class="recorderHeading"><h2>'+(games.length?'正在游玩':'电脑记录器')+'</h2><button id="deviceStatus">设备状态 ›</button></div>'+
 (games.length?games.slice(0,3).map(({g,d})=>'<div class="liveGame">'+art(g)+'<div><strong>'+esc(g.title)+'</strong><small>'+esc(g.platform+' · '+d.name)+'</small></div><em>'+fmt(g.end-g.start)+'</em></div>').join('')+'<small>最近一次采集的时长，游戏结束后计入足迹。</small>':'<small>'+(recorderFailed||devices.some(d=>recorderState(d)==='unknown')?'部分设备状态未知':'暂无正在游玩的游戏')+'</small>')+'</div>'
}
function paintRecorder(){
 const target=$('#liveRecorder')
 if(target){const markup=recorderMarkup(tab===6);if(target._lastRecorderMarkup!==markup){target.innerHTML=markup;target._lastRecorderMarkup=markup}}
}
async function refreshRecorder(){
 const credential=localStorage.key,archive=activeArchive
 if(!canWriteArchive()||!credential||archiveReadFailure||archiveMismatch){recorderSnapshot=null;recorderFailed=false;recorderKey='';paintRecorder();return}
 if(recorderLoading)return
 if(recorderKey!==credential){recorderSnapshot=null;recorderFailed=false;recorderKey=credential}
 recorderLoading=true
 try{
  const response=await archiveFetch('/presence',{headers:protectedHeaders(credential)},deadlineSignal(8000))
  if(credential!==localStorage.key||archive!==activeArchive)return
  if(await failedGuard(response))return
  if(!response.ok)throw Error('unavailable')
  const data=await response.json()
  if(credential!==localStorage.key)return
  recorderSnapshot=data;recorderReceived=Date.now();recorderFailed=false
 }catch{if(credential===localStorage.key)recorderFailed=true}
 finally{recorderLoading=false;paintRecorder()}
}
async function awaitLegacyRecovery(){
 if(busy||!legacyUnverified||!activeArchive||!confirm('保留当前档案与未提交修改的备份，然后重新读取服务器？旧修改不会自动上传。'))return
 const backup='playlogHistoryRecovery:'+activeArchive
 if(localStorage[backup])return alert('已有旧修改备份，请先导出并妥善保留，避免覆盖。')
 try{assertArchiveWriter();localStorage[backup]=JSON.stringify(state);commitState(blankArchive());archiveMismatch=false;historyMismatch=false;legacyUnverified=false;draw()}
 catch{alert('无法保存备份，原档案未删除。');return}
 await sync()
}
function change(x){
 // Keep the editor and original archive intact until the storage write succeeds.
 const next={...state,data:{...state.data},queue:{...state.queue}}
 if(activeArchive){next.data[x.id]=next.queue[x.id]=x}
 else if(x.deleted){delete next.data[x.id];delete next.queue[x.id]}
 else {next.data[x.id]=x;delete next.queue[x.id]}
 if(state.conflicts){next.conflicts={...state.conflicts};delete next.conflicts[x.id]}
 try{commitState(next)}catch(e){alert(e.message);return false}
 modal.close();draw();sync();return true
}
async function sync(){
 if(!canWriteArchive()||archiveReadFailure||busy||groupSaving||archiveImporting||!localStorage.key)return
 busy=true
 const signal=deadlineSignal()
 const credential=localStorage.key,headers={Authorization:'Bearer '+credential,'Content-Type':'application/json'}
 const current=()=>canWriteArchive()&&!archiveReadFailure&&credential===localStorage.key
 try{
  const verified=await readArchiveIdentity(credential,signal)
  if(!current())return
  if(activeArchive&&activeArchive!==verified){pauseHistory(false);return}
  if(!activeArchive){selectArchive(verified);draw()}
  // Validate and read before uploading; the acknowledged guard may be newer than the GET cursor.
  const upgrading=!validProof(state.proof)
  const expected=new Map(Object.values(state.data).filter(x=>!state.queue[x.id]&&x.rev>0).map(x=>[x.rev,x]))
  if(upgrading&&Object.values(state.queue).some(x=>x.rev>0)){pauseHistory(true,true);return}
  const same=(a,b)=>JSON.stringify(Object.keys(a).sort().map(k=>[k,a[k]]))===JSON.stringify(Object.keys(b).sort().map(k=>[k,b[k]]))
  let cursor=upgrading?0:state.cursor,proof=upgrading?zeroProof():state.proof
  let data=upgrading||cursor===0?{}:{...state.data},dirty=upgrading||cursor===0
  while(true){
   const r=await archiveFetch('/events?after='+cursor,{headers:{...headers,'X-PlayLog-Archive':verified,...proofHeaders(proof)}},signal)
   if(!current())return
   if(await failedGuard(r))return
   if(!r.ok)throw r
   const list=await r.json()
   if(!current())return
   if(!Array.isArray(list))throw Error('invalid history')
   for(const x of list){
    if(!Number.isSafeInteger(x.rev)||x.rev<=cursor)throw Error('invalid cursor')
    if(upgrading&&expected.has(x.rev)){
     if(!same(expected.get(x.rev),x)){pauseHistory(true);return}
     expected.delete(x.rev)
    }
    if(!data[x.id]||data[x.id].rev<=x.rev)data[x.id]=x
    cursor=x.rev;dirty=true
   }
   const observed=responseProof(r,cursor)
   if(observed.cursor===proof.cursor&&observed.checkpoint!==proof.checkpoint){pauseHistory(true);return}
   if(observed.cursor>=proof.cursor)proof=observed
   if(list.length<500)break
  }
  if(upgrading&&(expected.size||cursor<state.cursor)){pauseHistory(true);return}
  commitState({...state,data:{...data,...state.queue},cursor,proof})
  archiveMismatch=false;historyMismatch=false;legacyUnverified=false
  Object.assign(headers,protectedHeaders(credential,{'Content-Type':'application/json'}))
  for(const x of Object.values(state.queue)){
   if(state.conflicts?.[x.id])continue
   const r=await archiveFetch('/events',{method:'POST',headers:{...headers,...proofHeaders(state.proof)},body:JSON.stringify(x)},signal)
   if(!current())return
   if(await failedGuard(r))return
   if(r.status===409||r.status===400){commitState({...state,conflicts:{...state.conflicts,[x.id]:r.status}});continue}
   if(!r.ok)throw r
   const y=await r.json()
   if(!current())return
   if(y.id!==x.id||!Number.isSafeInteger(y.rev)||y.rev<=0)throw Error('未确认提交')
   const ack=responseProof(r,y.rev)
   if(ack.cursor===state.proof.cursor&&ack.checkpoint!==state.proof.checkpoint){pauseHistory(true);return}
   const next={...state,queue:{...state.queue},data:{...state.data},proof:ack.cursor>=state.proof.cursor?ack:state.proof}
   if(next.queue[x.id]===x){delete next.queue[x.id];next.data[x.id]=y}
   else if(next.queue[x.id]){next.queue[x.id]={...next.queue[x.id],rev:y.rev};next.data[x.id]=next.queue[x.id]}
   commitState(next);dirty=true
  }
  Object.assign(headers,proofHeaders(state.proof))
  // A group snapshot has independent optimistic revision; preserve cached groups on failure.
  try{
   const response=await archiveFetch('/game-groups',{headers},signal)
   if(await failedGuard(response))return
   if(response.ok&&current()){
    const value=await response.json()
    if(current()&&(!state.groups||JSON.stringify(value)!==JSON.stringify(state.groups))){
     commitState({...state,groups:value});groupSelected.clear();dirty=true
    }
   }
  }catch(e){if(e instanceof ArchiveStorageError||signal?.aborted)throw e}
  try{
   const response=await archiveFetch('/steam/activity',{headers},signal)
   if(await failedGuard(response))return
   if(!response.ok)throw response
   const value=await response.json()
   if(!Array.isArray(value))throw Error()
   if(current()){
    if(steamActivityError||JSON.stringify(value)!==JSON.stringify(state.steamActivity)){
     commitState({...state,steamActivity:value});steamActivityError=false;dirty=true
    }
   }
  }catch(e){if(e instanceof ArchiveStorageError||signal?.aborted)throw e;if(current()&&!steamActivityError){steamActivityError=true;dirty=true}}
  let personalRefreshOK=true
  try{
   const revision=personalRevision
   const response=await archiveFetch('/personal/profiles',{headers},signal)
   if(await failedGuard(response))return
   if(response.ok&&current()){
    const value=await response.json()
    if(!Array.isArray(value))personalRefreshOK=false
    if(current()&&!personalSaving&&personalRevision===revision&&Array.isArray(value)&&JSON.stringify(value)!==JSON.stringify(state.personalProfiles)){commitState({...state,personalProfiles:value});dirty=true}
   }else personalRefreshOK=false
  }catch(e){if(e instanceof ArchiveStorageError||signal?.aborted)throw e;personalRefreshOK=false}
  try{
   const revision=personalRevision
   const response=await archiveFetch('/personal/shelves',{headers},signal)
   if(await failedGuard(response))return
   if(response.ok&&current()){
    const value=await response.json()
    if(!Number.isSafeInteger(value.revision)||!Array.isArray(value.items))personalRefreshOK=false
    if(current()&&!personalSaving&&personalRevision===revision&&Number.isSafeInteger(value.revision)&&Array.isArray(value.items)&&JSON.stringify(value)!==JSON.stringify(state.personalShelves)){commitState({...state,personalShelves:value});dirty=true}
   }else personalRefreshOK=false
  }catch(e){if(e instanceof ArchiveStorageError||signal?.aborted)throw e;personalRefreshOK=false}
  if(!current())return
  $('#sync').textContent=Object.keys(state.conflicts||{}).length?'有冲突 · 我的':Object.keys(state.queue).length?'待上传':personalRefreshOK?'已同步':'记录已同步 · 档案待刷新'
  if(dirty&&detail!=='@shelves'&&!$('#personalDetails')?.open&&!dirtyPersonalForm&&!personalSaving&&tab!==5&&!(tab===3&&profilePane)&&!$('main :focus')&&!$('#deviceToken'))draw()
  else if(dirty&&tab===5&&typeof shopState!=='undefined'&&shopState.pane==='我的数据'&&shopState.id&&!shopState.busy&&!$('main :focus'))paintShop()
 }catch(e){if(!canWriteArchive())return;if(e instanceof ArchiveReadError){reportArchiveReadFailure(e);return}$('#sync').textContent=e instanceof ArchiveStorageError?'本机存储失败 · 待重试':signal?.aborted?'同步超时 · 待重试':e.status===401?'密钥无效':e.status?'同步失败':'离线'}
 finally{busy=false}
}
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
function profilePage(games,list){
 const back='<button class="backLink" data-profile-pane="home">‹ 我的</button>'
 if(profilePane==='backup')return backupPage()
 if(profilePane==='milestones')return back+'<h1>成就与里程碑</h1><div id="milestoneContent">'+milestonePanel(Object.values(state.data).filter(x=>!x.deleted))+'</div>'
 if(profilePane==='appearance')return back+'<h1>外观与主题</h1>'+appearancePanel()
 if(profilePane==='accounts')return back+'<h1>游戏账号</h1>'+(localStorage.key?'<div id="steamLinks"></div><button class="primary" data-steam="start">登录 Steam</button>':'<p>连接个人服务器后可登录 Steam。</p><button data-profile-pane="advanced">连接个人服务器 ›</button>')+'<div class="prefBlock"><h2>其他平台</h2><div id="librarySources"></div><p>Epic、GOG 通过 iPhone 登录页面读取或通过桌面 Heroic 游戏库同步，Amazon Games 通过桌面游戏库同步；记录器可尝试自动识别 Heroic 已安装游戏，记录此后的游玩。网页版当前只开放 Steam 直接登录。</p></div>'
 if(profilePane==='advanced')return back+'<h1>高级设置</h1><div class="prefBlock"><h2>个人服务器</h2><input id="key" type="password" placeholder="输入同步密钥"><button id="connect">连接</button> <button id="stop">切回本机</button><p>待上传 '+Object.keys(state.queue).length+' 条。切回本机时保留云端缓存和待上传记录。</p></div>'+
 (historyMismatch?'<div class="prefBlock"><h2>同步保护</h2><p>'+(legacyUnverified?'旧版未同步修改缺少历史校验信息。可保留原始修改并重新读取服务器档案。':'服务器历史已回退或不同。旧档案及待上传记录仍保留，恢复原档案或安全恢复服务器后重新连接。')+'</p><button id="exportProtected">导出保留档案</button>'+(legacyUnverified?'<button id="rebuildLegacy">保留旧修改并重新读取</button>':'')+'</div>':'')+
 (activeArchive&&localStorage['playlogHistoryRecovery:'+activeArchive]?'<div class="prefBlock"><h2>旧修改备份</h2><p>保留了升级前的本机档案与未提交修改。</p><button id="exportLegacyHistory">导出旧修改备份</button></div>':'')+
 (activeArchive&&hasLocalArchive()?'<div class="prefBlock"><h2>本机档案</h2><p>'+localArchiveRows().length+' 条本机条目</p><button id="copyLocal">合并本机档案</button>'+(archiveNote?'<p>'+esc(archiveNote)+'</p>':'')+'</div>':'')+
 (activeArchive&&localArchiveReadFailure?'<div class="prefBlock"><h2>本机档案需要恢复</h2><p>当前云端缓存仍可使用；无法读取的本机原始文件未修改。</p><button id="recoverLocalArchive">查看恢复选项</button></div>':'')+corruptBackupsMarkup()+
 (localStorage.playlogRecovery?'<div class="prefBlock"><h2>旧版档案备份</h2><p>旧版同步归属无法确认，已保留原始缓存与待同步数据。</p><button id="recoverArchive">导出旧版档案</button></div>':'')+
 (localStorage.key?'<div class="prefBlock"><h2>设备授权</h2><div id="deviceAccess"></div><button id="loadDevices">管理设备授权</button></div>':'')+
 (Object.keys(state.conflicts||{}).length?'<div class="prefBlock"><h2>待处理同步记录</h2>'+Object.entries(state.conflicts).map(([id,code])=>'<div class="row"><div>'+esc(state.queue[id]?.title||'记录')+'<small>'+ (code===409?'其他设备已修改':'记录格式需要修正')+'</small></div>'+(code===409&&!state.queue[id]?.deleted?'<button data-copy-pending="'+esc(id)+'">另存副本</button>':'')+'<button data-discard-pending="'+esc(id)+'">放弃修改</button></div>').join('')+'</div>':'')+'<div class="prefBlock"><h2>数据导出</h2><button id="json">JSON 档案</button> <button id="csv">CSV 表格</button></div>'
 return '<h1>我的</h1><div class="hero profileHero"><small>个人游戏档案</small><b>'+fmt(total(list))+'</b><div class="profileCounts"><span><strong>'+games.size+'</strong><small>游戏</small></span><span><strong>'+list.length+'</strong><small>游玩记录</small></span><span><strong>'+new Set(list.map(x=>x.platform)).size+'</strong><small>记录平台</small></span></div></div><div class="prefBlock menuGroup"><button data-profile-pane="accounts">游戏账号 <small>'+ (localStorage.key?'管理与同步':'未连接服务器')+' ›</small></button><button data-profile-pane="milestones">成就与里程碑 <small>›</small></button><button data-profile-watch>收藏与降价提醒 <small>›</small></button><button data-profile-pane="appearance">外观与主题 <small>›</small></button><button data-profile-pane="backup">个人档案备份 <small>›</small></button><button data-profile-pane="advanced">高级设置 <small>›</small></button></div><h2>平台时长</h2>'+[...new Set(list.map(x=>x.platform))].map(p=>'<div class="row"><div>'+esc(p)+'</div>'+fmt(total(list.filter(x=>x.platform===p)))+'</div>').join('')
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
function draw(){
 if(!canWriteArchive()){writerScreen();return}
 if(archiveReadFailure){archiveFailureScreen();return}
 const add=$('#add');if(add)add.disabled=false
 const archive=Object.values(state.data).filter(x=>!x.deleted).sort((a,b)=>b.start-a.start)
 const list=archive.filter(x=>x.kind!=="library")
 const identity=gameIdentity(archive,currentGameGroups()),games=identity.groups(archive)
 const activity=steamActivityIndex(state.steamActivity)
 $('nav').innerHTML=[0,5,1,2,3].map(i=>'<button data-tab="'+i+'" aria-current="'+(tab===i?'page':'false')+'" class="'+(tab===i?'on':'')+'">'+playlogIcon(['today','library','footprint','profile','today','discover'][i])+'<span>'+tabs[i]+'</span></button>').join('')
 let html='<h1>'+tabs[tab]+'</h1>'
 if(tab===7){html=annualPanel(list,archive)}else if(tab===6){html='<button data-tab="0">‹ 今天</button><h1>设备状态</h1><div id="liveRecorder">'+recorderMarkup(true)+'</div>'}else if(tab===5){html='<div id="discoverPage"></div>'}else if(tab===4){html=reportPanel(list,archive)}else if(tab===0){
  html=todayPage(list,games)
 }else if(tab===1){
  if(detail==='@shelves'){html=savedShelvesPage()}else if(detail==='@groups'){
   html=versionGroupPage(archive)
  }else if(detail){
   let members=games.get(detail)||[]
   if(!members.length){detail='';draw();return}
   html=gameDetailPage(members,identity,activity)
  }else{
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
   html='<div class="pageHeading"><h1>游戏库</h1><button id="toggleShelf" aria-label="切换到'+(shelfGrid?'列表':'封面墙')+'">'+(shelfGrid?'列表':'封面墙')+'</button></div>'+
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
 }else if(tab===2){
  html=footprintPanel(list,archive,day)
 }else{
  html=profilePage(games,list)

 }
 const previousFocus=document.activeElement
 const restoreSearch=previousFocus&&(previousFocus.id==='footprintQuery'&&tab===2&&!day||previousFocus.form?.id==='shopSearch'&&tab===5&&!shopState.id)
 const selection=restoreSearch?[previousFocus.selectionStart,previousFocus.selectionEnd]:null
 main.innerHTML=html
 $('nav').hidden=tab===7||tab===6||tab===4||(tab===1&&Boolean(detail))||(tab===2&&Boolean(day))||(tab===3&&Boolean(profilePane))
 if(tab===5)mountDiscover()
 if(selection){const next=$(tab===5?'#shopSearch input':'#footprintQuery');next?.focus();if(next&&selection[0]!=null)next.setSelectionRange?.(...selection)}
 if(tab===3){showAccounts();if(profilePane==='milestones')loadMilestones()}
 const metadata=$('#personalMetadata');if(metadata)metadata.addEventListener('toggle',()=>{if(metadata.open)loadMetadata(metadata)})
 const footprintForm=$('#footprintSearchForm');if(footprintForm)footprintForm.addEventListener('submit',event=>{event.preventDefault();footprintQuery=footprintDraft=($('#footprintQuery')?.value||'').trim().slice(0,120);draw();$('#footprintQuery')?.focus()})
 const form=$('#personalForm');if(form){
  form.addEventListener('submit',event=>{event.preventDefault();savePersonalForm(form)})
  const edited=event=>{if(event.target.id!=='personalChoice')markPersonalDirty(form)}
  form.addEventListener('input',edited);form.addEventListener('change',edited)
 }
 if($('#q'))filter()
 if($('#groupQuery'))filterGroups()
 const achievementPanel=$('#gameAchievements')
 if(achievementPanel)achievementPanel.addEventListener('toggle',()=>{if(achievementPanel.open&&!achievementPanel.dataset.loaded)showAchievements()})
}
let groupSelected=new Set(),groupQuery='',groupSaving=false,groupRevision=0
function versionGroupPage(archive){
 const identity=gameIdentity(archive,currentGameGroups()),items=identity.groups(archive)
 const candidates=[...items].filter(([id,rows])=>rows.some(r=>identity.member(r))).sort((a,b)=>identity.title(a[1]).localeCompare(identity.title(b[1]),'zh-CN'))
 const active=currentGameGroups()
 return '<button data-tab="1">‹ 游戏库</button><h1>版本管理</h1><p>将同一款游戏的多个平台版本合并为一个档案，原始记录、账号及成就不会改变。</p>'+
 (active.length?'<div class="prefBlock"><h2>已合并</h2>'+active.map(g=>'<div class="row"><div>'+esc(g.title)+'<small>'+g.members.length+' 个版本 · '+esc([...new Set(g.members.map(m=>m.platform))].join(' / '))+'</small></div><button data-unmerge="'+esc(g.id)+'">解除合并</button></div>').join('')+'</div>':'')+
 '<h2>合并游戏版本</h2><input type="search" id="groupQuery" aria-label="搜索游戏" placeholder="搜索游戏" value="'+esc(groupQuery)+'"><div class="prefBlock">'+candidates.map(([id,rows])=>'<button class="row groupChoice" data-group-choice="'+esc(id)+'" data-group-search="'+esc([identity.title(rows),...rows.map(r=>r.title+' '+r.platform)].join(' '))+'" aria-pressed="'+groupSelected.has(id)+'">'+art(rows.find(r=>r.cover)||rows[0])+'<div>'+esc(identity.title(rows))+'<small>'+esc([...new Set(rows.map(r=>r.platform))].join(' · '))+'</small></div><strong>'+(groupSelected.has(id)?'✓':'○')+'</strong></button>').join('')+'</div><button class="primary" id="mergeVersions" '+(groupSelected.size<2||groupSaving?'disabled':'')+'>合并所选版本 ('+groupSelected.size+')</button><p>仅支持带平台商品 ID 的版本；不同账号的累计时长仍独立显示。</p>'
}
async function saveGameGroups(groups){
 if(groupSaving||busy||archiveImporting)return
 const credential=localStorage.key,old=credential?state.groups:state.localGroups
 const next={revision:old?.revision||0,groups}
 groupSaving=true
 try{
  if(credential){
   if(!old||!activeArchive||await readArchiveIdentity(credential)!==activeArchive)throw Error('请先确认当前服务器档案')
   const response=await archiveFetch('/game-groups',{method:'POST',headers:protectedHeaders(credential,{'Content-Type':'application/json'}),body:JSON.stringify(next)})
   if(credential!==localStorage.key)return
   if(await failedGuard(response))return
   if(response.status===409){commitState({...state,groups:await response.json()});throw Error('其他设备已修改版本，请重新选择')}
   if(!response.ok)throw Error('暂时无法保存，请检查网络')
   commitState({...state,groups:await response.json()})
  }else commitState({...state,localGroups:{...next,revision:next.revision+1}})
  groupSelected.clear()
 }catch(e){groupSelected.clear();alert(e.message||'暂时无法保存')}
 finally{groupSaving=false;draw()}
}
function mergeSelected(){
 const archive=Object.values(state.data).filter(x=>!x.deleted),identity=gameIdentity(archive,currentGameGroups()),groups=identity.groups(archive)
 const selected=[...groupSelected].filter(id=>groups.has(id))
 if(selected.length<2)return
 const current=(localStorage.key?state.groups:state.localGroups)?.revision||0
 if(current!==groupRevision){groupSelected.clear();draw();return alert('版本已更新，请重新选择')}
 const members=new Map(),removed=new Set()
 for(const id of selected){
  const existing=currentGameGroups().find(g=>'group:'+g.id===id)
  if(existing){removed.add(existing.id);for(const m of existing.members)members.set(memberKey(m),m)}
  for(const row of groups.get(id)){const m=identity.member(row);if(m)members.set(memberKey(m),m)}
 }
 if(members.size<2)return
 if(!confirm('合并所选版本？原有数据不会删除。'))return
 saveGameGroups([...currentGameGroups().filter(g=>!removed.has(g.id)),{id:crypto.randomUUID(),title:identity.title(groups.get(selected[0])),members:[...members.values()]}])
}
function filterGroups(){document.querySelectorAll('[data-group-search]').forEach(b=>b.hidden=!b.dataset.groupSearch.toLowerCase().includes(groupQuery.toLowerCase()))}
function shelfSearchMatches(text){return text.toLowerCase().includes(query.trim().toLowerCase())}
function filter(){
 let matched=0
 document.querySelectorAll('#shelfResults [data-search]').forEach(b=>{b.hidden=!shelfSearchMatches(b.dataset.search);if(!b.hidden)matched++})
 const count=$('#shelfResultCount'),results=$('#shelfResults'),empty=$('#shelfNoResults'),clear=$('#clearShelfSearch')
 if(count&&results)count.textContent=matched+' / '+results.dataset.total+' 款'
 if(empty)empty.hidden=matched>0
 if(clear)clear.hidden=!query
}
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
 if(!canWriteArchive()){if(b.id==='reloadWriter')location.reload();if(b.id==='cancel')modal.close();return}
 if(archiveReadFailure){
  if(b.id==='exportCorruptArchive')exportCorrupt(archiveReadFailure.key)
  if(b.id==='retryCorruptArchive')location.reload()
  if(b.id==='resetCorruptArchive')recoverCorruptArchive()
  return
 }
 const recordAction=Boolean(b.dataset.id||['add','detailAdd','emptyAdd'].includes(b.id))
 const discardingForRecord=recordAction&&$('#personalForm')?.dataset.dirty==='1'
 if((recordAction||b.dataset.tab!==undefined||b.dataset.game||b.dataset.openStore||b.hasAttribute('data-group-page')||b.id==='reloadPersonal')&&!allowPersonalLeave())return
 // The underlying form must not display an untracked discarded draft if the
 // record dialog is then cancelled.
 if(discardingForRecord)draw()
 if(b.dataset.exportCorrupt?.startsWith('playlogCorruptBackup:')){exportCorrupt(b.dataset.exportCorrupt);return}
 if(b.id==='recoverLocalArchive'&&localArchiveReadFailure){reportArchiveReadFailure(localArchiveReadFailure);return}
 if(b.hasAttribute('data-shelf-page')){detail='@shelves';shelfMessage='';draw();scrollTo(0,0);return}
 if(b.dataset.useShelf){const s=shelfState().items.find(v=>v.id===b.dataset.useShelf);if(s)applyShelf(s);return}
 if(b.dataset.tagShelf){applyShelf({platform:'',progress:'',collection:b.dataset.tagShelf,search:''});return}
 if(b.id==='saveShelf'){
  const name=$('#shelfName')?.value.trim(),items=shelfState().items
  if(!bounded(name,40,true)||items.length>=50||items.some(s=>normalizedGameValue(s.name)===normalizedGameValue(name))){shelfMessage='请输入不重复的列表名称（最多 50 个）';draw();return}
  saveShelves([...items,{id:crypto.randomUUID(),name,platform:shelfPlatform,progress:progressFilter,collection:collectionFilter,search:query.slice(0,120)}]);return
 }
 if(b.dataset.deleteShelf){if(confirm('移除此智能列表？游戏及收藏标签不受影响。'))saveShelves(shelfState().items.filter(s=>s.id!==b.dataset.deleteShelf));return}
 if(b.id==='exportPersonal'){exportPersonal();return}
 if(b.id==='addChallenge'){
  const field=$('#newChallenge'),host=$('#personalChallenges'),title=field?.value.trim()
  if(title&&host&&host.children.length<30){host.insertAdjacentHTML('beforeend',challengeMarkup({id:crypto.randomUUID(),title,doneAt:null}));field.value='';markPersonalDirty()}
  return
 }
 if(b.hasAttribute('data-remove-challenge')){b.closest('[data-challenge]')?.remove();markPersonalDirty();return}
 if(b.id==='reloadPersonal'){draw();const section=$('#personalDetails');if(section)section.open=true;return}
 if(b.dataset.personalYear){personalYear=Math.max(1970,Math.min(new Date().getFullYear(),personalYear+Number(b.dataset.personalYear)));draw();return}
 if(b.dataset.annualDay){footprintPlatform=footprintQuery=footprintDraft='';day=b.dataset.annualDay;anchor=new Date(day+'T00:00:00');tab=2;draw();return}
 if(b.id==='deviceStatus'){tab=6;draw();scrollTo(0,0);return}
 if(b.id==='openReport'){tab=4;reportGame='';selectedBar=-1;sourceFilter='';draw();scrollTo(0,0)}
 if(b.id==='closeReport'){tab=0;draw()}
 if(b.dataset.span){windowDays=+b.dataset.span;selectedBar=-1;draw()}
 if(b.dataset.bar!==undefined){selectedBar=selectedBar===+b.dataset.bar?-1:+b.dataset.bar;draw()}
 if(b.dataset.reportgame||b.id==='backReport'){reportGame=b.dataset.reportgame||'';draw();scrollTo(0,0)}
 if(b.hasAttribute('data-group-page')){detail='@groups';tab=1;groupSelected.clear();groupQuery='';draw();scrollTo(0,0);return}
 if(b.dataset.groupChoice){if(groupSaving)return;if(!groupSelected.size)groupRevision=(localStorage.key?state.groups:state.localGroups)?.revision||0;const k=b.dataset.groupChoice;if(groupSelected.has(k))groupSelected.delete(k);else groupSelected.add(k);draw();return}
 if(b.id==='mergeVersions'){mergeSelected();return}
 if(b.id==='toggleShelf'){shelfGrid=!shelfGrid;localStorage.shelfGrid=shelfGrid?'grid':'list';draw();return}
 if(b.id==='clearShelfSearch'){query='';const input=$('#q');if(input){input.value='';input.focus()}filter();return}
 if(b.id==='clearShelfFilters'){query='';shelfPlatform='';progressFilter='';collectionFilter='';draw();$('#q')?.focus();return}
 if(b.dataset.unmerge){if(confirm('解除合并后，各平台版本将独立显示。历史记录不变。'))saveGameGroups(currentGameGroups().filter(g=>g.id!==b.dataset.unmerge));return}
 let {id,tab:i,game}=b.dataset
 if(i!==undefined){if(tab===5){shopEpoch++;shopState.busy=false;shopState.loaded=false;}day='';tab=+i;detail='';profilePane='';if(tab===5){shopState.id=null;shopState.loaded=false;shopState.busy=false;if(shopState.returnRegion){shopState.region=shopState.returnRegion;shopState.returnRegion=null}shopState.fromLibrary=null}draw();scrollTo(0,0)}
 if(b.dataset.profilePane){profilePane=b.dataset.profilePane==='home'?'':b.dataset.profilePane;draw();scrollTo(0,0)}
 if(b.hasAttribute('data-profile-watch')){ensureShopScope();tab=5;profilePane='';shopState.id=null;if(shopState.returnRegion){shopState.region=shopState.returnRegion;shopState.returnRegion=null}shopState.fromLibrary=null;shopState.mode='收藏';shopState.loaded=false;shopState.busy=false;draw();scrollTo(0,0)}
 if(b.dataset.openStore){ensureShopScope();shopState.fromLibrary=detail;shopState.id=Number(b.dataset.openStore);tab=5;draw();openShop(b.dataset.openStore);return}
 if(game){tab=1;detail=game;personalChoice='';draw();scrollTo(0,0)}
 if(b.id==='clearFootprint'){footprintPlatform=footprintQuery=footprintDraft='';draw();return}
 if(b.dataset.footprintScope){footprintAll=b.dataset.footprintScope==='all';draw();return}
 if(b.id==='footprintToday'){anchor=new Date();draw();return}
 if(b.dataset.period){period=period==='year'?'month':'year';draw()}
 if(b.dataset.move){anchor=new Date(anchor.getFullYear(),anchor.getMonth()+Number(b.dataset.move)*(period==='year'?12:1),1);draw()}
 if(b.dataset.date){day=b.dataset.date;draw();scrollTo(0,0)}
 if(b.id==='backStats'){day='';draw()}
 if(id)edit(state.data[id])
 const pending=b.dataset.copyPending||b.dataset.discardPending
 if(pending&&!busy&&state.queue[pending]&&confirm(b.dataset.copyPending?'保存为独立记录，保留服务器版本？':'放弃未提交的修改？')){
  const next={...state,data:{...state.data},queue:{...state.queue},conflicts:{...state.conflicts},cursor:0}
  if(b.dataset.copyPending){const copy={...next.queue[pending],id:crypto.randomUUID(),rev:0,deleted:false};next.queue[copy.id]=next.data[copy.id]=copy}
  delete next.queue[pending];delete next.data[pending];delete next.conflicts[pending]
  try{commitState(next)}catch(e){alert(e.message);return}
  draw();sync();return
 }
 let data=Object.values(state.data).filter(x=>!x.deleted)
 switch(b.id){
 case 'emptyAdd':
 case 'detailAdd':
 case 'add': {const items=gameIdentity(data,currentGameGroups()).groups(data).get(detail)||[],g=detailRecordSeed(items);edit({id:crypto.randomUUID(),rev:0,title:g?.title||'',device:'本机',platform:g?.platform||'本地',account:g?.account||'',appId:g?.appId||'',cover:g?.cover||'',start:now()-1800,end:now()});break}
 case 'cancel': modal.close();break
 case 'remove': if(confirm('确认删除该记录？'))change({...editing,deleted:true});break
 case 'connect':if(busy||archiveImporting||groupSaving||personalSaving)return alert('正在同步，请稍后连接');if($('#key').value){const k=$('#key').value;$('#key').value='';connectArchive(k)}break
 case 'stop':if(busy||archiveImporting||groupSaving||personalSaving)return alert('正在同步，请稍后切换');try{selectArchive('');delete localStorage.key;recorderSnapshot=null;recorderKey='';$('#sync').textContent='本机';draw()}catch(e){if(e instanceof ArchiveReadError)reportArchiveReadFailure(e);else alert(e.message)}break
 case 'copyLocal':copyLocalArchive();break
 case 'exportProtected':download(JSON.stringify(state,null,2),'PlayLog-保留档案.json');break
 case 'exportLegacyHistory':download(localStorage['playlogHistoryRecovery:'+activeArchive],'PlayLog-旧修改备份.json');break
 case 'rebuildLegacy':awaitLegacyRecovery();break
 case 'recoverArchive':download(localStorage.playlogRecovery,'PlayLog-旧版档案.json');break
 
 case 'json':download(JSON.stringify(data,null,2),'PlayLog.json');break
 case 'csv':{
 let keys=['title','platform','device','start','end','account','status','achievement','note']
 download('\uFEFF'+[keys.join(','),...data.map(x=>keys.map(k=>'"'+String(x[k]??'').replace(/^[=+@-]/,"'$&").replaceAll('"','""')+'"').join(','))].join('\r\n'),'PlayLog.csv')
 }}
}
document.oninput=e=>{if(e.target.id==='footprintQuery')footprintDraft=e.target.value;if(e.target.id==='groupQuery'){groupQuery=e.target.value;filterGroups()}if(e.target.id==='q'){query=e.target.value;filter()}}
document.onchange=e=>{if(e.target.id==='footprintPlatform'){footprintPlatform=e.target.value;draw();return}if(e.target.id==='importPersonal'){transferBundle(e.target.files?.[0]);e.target.value='';return}if(e.target.id==='progressFilter'){progressFilter=e.target.value;draw()}if(e.target.id==='collectionFilter'){collectionFilter=e.target.value;draw()}if(e.target.id==='personalChoice'){const form=$('#personalForm');if(!allowPersonalLeave()){if(form)e.target.value=form.dataset.key;return}personalChoice=e.target.value;draw();const section=$('#personalDetails');if(section)section.open=true}if(e.target.id==='shelfPlatform'){shelfPlatform=e.target.value;draw()}if(e.target.id==='shelfOrder'){shelfOrder=e.target.value;draw()}if(e.target.id==='achievementAccount')showAchievements();if(e.target.id==='sourceFilter'){sourceFilter=e.target.value;draw()}if(e.target.id==='day'&&e.target.value){day=e.target.value;anchor=new Date(day+'T00:00:00');draw()}}
editor.onsubmit=e=>{
 e.preventDefault()
 let x={...editing,...Object.fromEntries(new FormData(editor))}
 for(let k of ['start','end'])x[k]=Date.parse(x[k])/1000
 if(x.title!==editing.title||x.platform!==editing.platform)delete x.appId
 if(!x.title.trim()||!x.platform.trim()||!x.device.trim()||x.end<x.start||x.end>now()+300)return alert('检查名称、平台、设备及起止时间')
 change(x)
}
function initializeApplication(){
 initializeArchive()
 if(sessionStorage.steamAttempt&&localStorage.key){tab=3;profilePane='accounts'}
 draw();sync();refreshRecorder()
 setInterval(sync,20000);setInterval(refreshRecorder,15000);setInterval(paintRecorder,5000)
 window.ononline=()=>{sync();refreshRecorder()}
}
function startPlayLog(){
 if(typeof navigator.locks?.request!=='function'){
  writerMode='fallback';initializeApplication();return
 }
 writerScreen()
 try{
  navigator.locks.request('playlog-archive-writer-v1',{mode:'exclusive',ifAvailable:true},lock=>{
   if(writerMode!=='waiting')return
   if(!lock){pauseWriter();return}
   writerMode='owned'
   return new Promise(resolve=>{
    writerRelease=resolve
    try{initializeApplication()}catch{pauseWriter()}
   })
  }).catch(()=>pauseWriter())
 }catch{pauseWriter()}
}
window.addEventListener('storage',e=>{
 if(!canWriteArchive()||(e.storageArea&&e.storageArea!==localStorage))return
 const key=e.key
 // Preferences use independent keys and must not interrupt archive editing.
 if(key===null||key==='key'||key==='playlogActiveArchive'||key==='playlogScoped'||
    (key===writerRawKey&&e.newValue!==writerRaw))pauseWriter()
})
// Never let a document resumed from the back/forward cache act on stale state.
window.addEventListener('pagehide',()=>pauseWriter(false))

document.addEventListener('error',e=>{
 if(e.target instanceof HTMLImageElement){
  const fallback=e.target.dataset.coverFallback
  if(fallback&&/^https:\/\//.test(fallback)){delete e.target.dataset.coverFallback;e.target.src=fallback;return}
  let label=document.createElement('span')
  label.className=e.target.classList.contains('galleryArt')?'galleryFallback':e.target.classList.contains('storeArt')?'storeArt storeArtFallback':'art';label.style.background='#137779';label.innerHTML=playlogIcon('library')
  e.target.replaceWith(label)
 }
},true)

async function steamAPI(path,method='GET'){
 const key=localStorage.key,scope=activeArchive
 if(!key)throw Error('请先连接个人服务器')
 const response=await archiveFetch('/steam/'+path,{method,headers:protectedHeaders(key)})
 if(localStorage.key!==key||activeArchive!==scope||archiveMismatch)throw Error('连接已变更')
 if(!response.ok){const error=Error(response.status===503?'服务器尚未配置 Steam 登录':'操作失败，请检查连接或游戏隐私设置');error.status=response.status;throw error}
 return response.json()
}
async function showLibrarySources(){
 const host=$('#librarySources'),key=localStorage.key
 if(!host||!key)return
 try{
  const response=await archiveFetch('/library/sources',{headers:protectedHeaders(key)})
  if(!response.ok)throw Error()
  const sources=await response.json()
  if(key!==localStorage.key||host!==$('#librarySources'))return
  host.innerHTML=sources.map(a=>'<div class="steamAccount"><strong>'+esc(a.platform)+' · '+esc(a.account)+'</strong><p>'+Number(a.games)+' 个条目 · '+(a.source==='heroic'?'电脑游戏库':'网页登录读取')+'<br>上次导入 '+esc(local(a.synced).replace('T',' '))+'<br>非持续授权 · '+(a.source==='heroic'?'在电脑端更新':'在 iPhone 重新登录更新')+'</p></div>').join('')
 }catch{if(key===localStorage.key&&host===$('#librarySources'))host.textContent='暂未确认最新导入状态，可刷新重试。'}
}
function steamAccountCard(a){
 const ready=Number(a.synced)>0
 let avatar=''
 try{const u=new URL(a.avatar);if(u.protocol==='https:'&&['avatars.akamai.steamstatic.com','avatars.cloudflare.steamstatic.com','avatars.steamstatic.com','cdn.akamai.steamstatic.com','cdn.cloudflare.steamstatic.com'].includes(u.host)&&!u.username&&!u.password)avatar='<img class="steamAvatar" src="'+esc(u.href)+'" alt="" referrerpolicy="no-referrer">'}catch{}
 return '<div class="steamAccount"><div class="steamIdentity">'+avatar+'<div><strong>'+esc(a.name||'Steam 账号')+'</strong><small>Steam · '+esc(a.uid.slice(-6))+'</small></div></div><p>'+(ready?Number(a.games)+' 款游戏':'游戏库暂不可读取')+' · '+(a.automatic?'每 6 小时同步':'自动同步已暂停')+(ready?'<br>上次成功 '+esc(local(a.synced).replace('T',' ')):'')+(a.failed?(ready?'<br>最近同步失败，已保留原档案':'<br>账号已连接，无需重新登录。请检查 Steam 游戏隐私。'):'')+'</p>'+
   [['refresh',a.failed?'重试同步':'立即同步'],a.automatic?['pause','暂停']:['resume','恢复'],['unlink','解绑']].map(([verb,label])=>'<button data-steam="'+esc(a.uid)+'/'+verb+'">'+label+'</button>').join(' ')+'</div>'
}
async function showAccounts(){
 showLibrarySources()
 const host=$('#steamLinks'),key=localStorage.key,scope=activeArchive
 if(!host||!key)return
 try{
  let loginNote=''
  if(sessionStorage.steamAttempt){
   try{
    if(Number(sessionStorage.steamDeadline||0)>0&&Date.now()>=Number(sessionStorage.steamDeadline)){
     delete sessionStorage.steamAttempt;delete sessionStorage.steamDeadline
     loginNote='等待登录超时，请刷新账号列表或重新登录。'
    }else{
    const outcome=await steamAPI('status?attempt='+encodeURIComponent(sessionStorage.steamAttempt))
    if(outcome.state==='success'){delete sessionStorage.steamDeadline;loginNote=outcome.games==null?'Steam 已连接 · 游戏库暂不可读取，可直接同步':'Steam 已连接 · '+Number(outcome.games)+' 款游戏';delete sessionStorage.steamAttempt;sync()}
    else if(['failed','expired'].includes(outcome.state)){delete sessionStorage.steamDeadline;loginNote='登录未完成，请重新登录。';delete sessionStorage.steamAttempt}
    else loginNote='等待登录完成'
    }
   }catch(e){
    if([401,403,404,412].includes(e.status)){delete sessionStorage.steamAttempt;delete sessionStorage.steamDeadline;loginNote='登录链接或连接已失效，请重新登录。'}
    else loginNote='登录状态暂不可读取，可重新登录。'
   }
  }
  const links=await steamAPI('accounts')
  if(key!==localStorage.key||scope!==activeArchive||host!==$('#steamLinks'))return
  host.innerHTML=(loginNote?'<p>'+esc(loginNote)+'</p>':'')+links.map(steamAccountCard).join('')
 }catch(e){if(key===localStorage.key&&scope===activeArchive&&host===$('#steamLinks'))host.textContent=e.message}
}
document.addEventListener('click',async event=>{
 const button=event.target.closest('[data-steam]')
 if(!button||!canWriteArchive())return
 const path=button.dataset.steam
 if(path.endsWith('/unlink')&&!confirm('停止同步此账号？已导入的游戏和记录将保留。'))return
 button.disabled=true
 try{
  const result=await steamAPI(path,'POST')
  if(path==='start'){
   const target=new URL(result.url)
   if(target.origin!=='https://steamcommunity.com')throw Error('登录地址无效')
   if(result.attempt){sessionStorage.steamAttempt=result.attempt;sessionStorage.steamDeadline=String(Date.now()+600000)}
   location.assign(target.href)
   return
  }
  await showAccounts()
  await sync()
 }catch(e){alert(e.message);await showAccounts()}
 finally{button.disabled=false}
})
window.addEventListener('pageshow',e=>{if(e.persisted&&!canWriteArchive()){location.reload();return}if(canWriteArchive()&&tab===3){showAccounts();sync()}})

let achievementRequestEpoch=0
async function showAchievements(){
 const panel=$('#gameAchievements'),select=$('#achievementAccount'),host=$('#achievementEntries')
 if(!panel||!select||!host)return
 const value=select.value, parts=value.split('/')
 if(parts.length!==2||!/^\d{17}$/.test(parts[0])||!/^\d+$/.test(parts[1]))return
 const secret=localStorage.key,scope=activeArchive,epoch=++achievementRequestEpoch
 panel.dataset.loaded='true'
 host.textContent='正在读取成就…'
 const relevant=()=>canWriteArchive()&&host.isConnected&&epoch===achievementRequestEpoch&&select.value===value&&secret===localStorage.key&&scope===activeArchive
 try{
  const response=await archiveFetch('/steam/'+parts[0]+'/achievements/'+parts[1],{headers:protectedHeaders(secret)})
  if(!relevant())return
  if(await failedGuard(response)){if(relevant()){host.textContent='档案同步已暂停，请重新连接后再读取成就。';delete panel.dataset.loaded}return}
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
 const response=await archiveFetch('/devices'+path,{headers:protectedHeaders(secret,body===undefined?{}:{'Content-Type':'application/json'}),...(body===undefined?{}:{method:'POST',body:JSON.stringify(body)})})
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
 if(!b||!canWriteArchive())return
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

startPlayLog()

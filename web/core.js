/* Shared Web utilities, archive validation and scoped API boundary. Loaded before app.js. */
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
const objectMap=value=>value!==null&&typeof value==='object'&&!Array.isArray(value)
const validCachedRow=(id,row)=>objectMap(row)&&row.id===id&&typeof row.title==='string'&&typeof row.platform==='string'&&Number.isFinite(row.start)&&Math.abs(row.start)<=8640000000000&&Number.isFinite(row.end)&&Math.abs(row.end)<=8640000000000&&Number.isSafeInteger(row.rev)&&row.rev>=0
function validPastCompletions(p){
 const h=p.pastCompletions
 return !Object.hasOwn(p,'pastCompletions')||Array.isArray(h)&&h.length<=100&&h.every(t=>Number.isSafeInteger(t)&&t>0&&t<=Math.floor(Date.now()/1000)+300)
}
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
  if(value.personalProfiles!=null&&(!Array.isArray(value.personalProfiles)||!value.personalProfiles.every(p=>objectMap(p)&&objectMap(p.identity)&&Array.isArray(p.collections)&&Array.isArray(p.challenges)&&p.challenges.every(objectMap)&&validPastCompletions(p))))throw Error()
  if(value.personalShelves!=null&&(!objectMap(value.personalShelves)||!Array.isArray(value.personalShelves.items)||!value.personalShelves.items.every(objectMap)))throw Error()
  return value
 }catch{throw new ArchiveReadError(key)}
}
function protectedHeaders(key,extra={}){
 assertArchiveWriter()
 if(archiveReadFailure||!activeArchive||archiveMismatch||!validProof(state.proof))throw Error('请先完成档案同步')
 return {Authorization:'Bearer '+key,'X-PlayLog-Archive':activeArchive,...proofHeaders(state.proof),...extra}
}

// Never persist credentials in view state or diagnostics. The epoch rejects
// an old request even if a user reconnects to the same archive and key.
let connectionEpoch=0
function captureConnection(){return {key:archiveCredential(),archive:activeArchive,epoch:connectionEpoch}}
function connectionCurrent(scope){
 return canWriteArchive()&&!archiveReadFailure&&!archiveMismatch&&scope.key===archiveCredential()&&scope.archive===activeArchive&&scope.epoch===connectionEpoch
}
function assertConnection(scope){if(!connectionCurrent(scope))throw Error('连接已变更')}
async function scopedHistoryGuard(response,scope){
 if(response.status!==412)return false
 let data={};try{data=await response.json()}catch{}
 assertConnection(scope);pauseHistory(data.error==='history_changed');return true
}
async function scopedJSON(path,{method='GET',body,scope=captureConnection(),errorMessage='操作失败，请稍后重试',errors={},timeoutMS=archiveTimeoutMS}={}){
 assertConnection(scope)
 if(!scope.key)throw Error('请先连接个人服务器')
 const response=await archiveFetch(path,{method,headers:protectedHeaders(scope.key,body===undefined?{}:{'Content-Type':'application/json'}),...(body===undefined?{}:{body:JSON.stringify(body)})},deadlineSignal(timeoutMS))
 assertConnection(scope)
 if(await scopedHistoryGuard(response,scope)){
  const error=Error('档案连接已变更，请先确认同步');error.status=412;throw error
 }
 if(!response.ok){const error=Error(errors[response.status]||errorMessage);error.status=response.status;throw error}
 const data=await response.json()
 assertConnection(scope);return data
}

/* Archive persistence and writer lifecycle; references app state only at call time. */
let archiveReadFailure=null,localArchiveReadFailure=null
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
 if(typeof resetRecaps==='function')resetRecaps()
 archiveMismatch=true;historyMismatch=history;legacyUnverified=legacy;recorderSnapshot=null;recorderKey='';paintRecorder()
 $('#sync').textContent=legacy?'旧版修改待确认 · 同步暂停':history?'服务器历史已回退或不同 · 同步暂停':'服务器档案已变化 · 请重新连接'
 if(typeof miniPage==='function'&&(tab===0||(tab===3&&['tools','myWeek'].includes(profilePane)))){draw();return}
 if(tab===3&&profilePane==='advanced')draw();else {paintProfileSync();pauseProfileViews()}if(tab===5&&typeof paintShop==='function')paintShop()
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
   const independent=!archiveCredential()&&!old.cursor&&!Object.values(old.data).some(x=>x.rev>0)
   if(independent&&localStorage.playlogLocal===undefined)localStorage.playlogLocal=localStorage.playlog
   else{
    if(localStorage.playlogRecovery!==undefined&&localStorage.playlogRecovery!==localStorage.playlog)throw new ArchiveReadError('playlog')
    localStorage.playlogRecovery=localStorage.playlog
   }
  }
  localStorage.playlogScoped='1'
 }catch(e){archiveReadFailure=e instanceof ArchiveReadError?e:new ArchiveReadError('playlog')}
}
 activeArchive=archiveCredential()&&/^[a-f0-9]{32}$/.test(localStorage.playlogActiveArchive||'')?localStorage.playlogActiveArchive:''
 try{rememberArchiveRaw();if(!archiveReadFailure)state=readArchive(activeArchive)}catch(e){archiveReadFailure=e instanceof ArchiveReadError?e:new ArchiveReadError(archiveKey(activeArchive))}
 if(state.conflict){state.conflicts??={};state.conflicts[state.conflict]=409;delete state.conflict}
}

// Storage.key is a browser method. Keep the existing storage key and never
// treat a native function as a configured connection. Tests also use plain maps.
function archiveCredential(){
 const value=typeof localStorage.getItem==='function'?localStorage.getItem('key'):localStorage.key
 return typeof value==='string'?value:undefined
}
function storeArchiveCredential(value){
 if(typeof localStorage.setItem==='function')localStorage.setItem('key',value)
 else localStorage.key=value
}
function forgetArchiveCredential(){
 if(typeof localStorage.removeItem==='function')localStorage.removeItem('key')
 else delete localStorage.key
}

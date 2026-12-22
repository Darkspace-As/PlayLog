/* Sync orchestration. Archive writes go through core.commitState. */
function checkedServerEvent(row){
 return objectMap(row)&&typeof row.id==='string'&&/^[a-zA-Z0-9-]{1,80}$/.test(row.id)&&validCachedRow(row.id,row)&&row.rev>0&&Number.isSafeInteger(row.start)&&Number.isSafeInteger(row.end)&&row.start>=0&&row.end>=row.start&&(!Object.hasOwn(row,'deleted')||typeof row.deleted==='boolean')
}
function sameEventReceipt(sent,received){
 if(!checkedServerEvent(received)||received.id!==sent.id||received.rev<=sent.rev||received.kind==='library')return false
 // Only the server's event allowlist is acknowledged; ignore harmless unknown
 // local fields but never clear a queue for a different accepted edit.
 const fields=['title','platform','device','start','end','account','note','status','cover','achievement','appId','deleted']
 return fields.every(k=>(sent[k]??(k==='deleted'?false:''))===(received[k]??(k==='deleted'?false:'')))
}
async function sync(){
 if(!canWriteArchive()||archiveReadFailure||busy||groupSaving||archiveImporting||!archiveCredential())return
 busy=true;paintProfileSync()
 const signal=deadlineSignal()
 const credential=archiveCredential(),headers={Authorization:'Bearer '+credential,'Content-Type':'application/json'}
 const current=()=>canWriteArchive()&&!archiveReadFailure&&credential===archiveCredential()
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
  const queue=state.queue,views=typeof conflictViews!=='undefined'?conflictViews:null
  // The rendered archive overlays pending edits on confirmed records. Re-read
  // verified history after reload when the server-side comparison is missing.
  const needsComparison=views&&Object.entries(state.conflicts||{}).some(([id,code])=>{
   const v=views.get(id);return code===409&&queue[id]&&(!v||v.scope!==verified||v.row!==queue[id])
  })
  let cursor=upgrading||needsComparison?0:state.cursor,proof=upgrading?zeroProof():state.proof
  let data=upgrading||cursor===0?{}:{...state.data},dirty=upgrading||cursor===0
  const observedRows=new Map()
  while(true){
   const r=await archiveFetch('/events?after='+cursor,{headers:{...headers,'X-PlayLog-Archive':verified,...proofHeaders(proof)}},signal)
   if(!current())return
   if(await failedGuard(r))return
   if(!r.ok)throw r
   const list=await r.json()
   if(!current())return
   if(!Array.isArray(list))throw Error('invalid history')
   for(const x of list){
    if(!checkedServerEvent(x)||x.rev<=cursor)throw Error('invalid history row or cursor')
    if(upgrading&&expected.has(x.rev)){
     if(!same(expected.get(x.rev),x)){pauseHistory(true);return}
     expected.delete(x.rev)
    }
    if(queue[x.id])observedRows.set(x.id,x)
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
  if(views){
   for(const [id,view] of views)if(!state.queue[id]||view.scope!==verified||view.row!==state.queue[id])views.delete(id)
   for(const [id,remote] of observedRows)if(state.conflicts?.[id]===409&&state.queue[id]&&remote.rev>state.queue[id].rev)views.set(id,{scope:verified,row:state.queue[id],remote})
   if(needsComparison)for(const [id,code] of Object.entries(state.conflicts||{})){
    if(code===409&&state.queue[id]&&!views.has(id))views.set(id,{scope:verified,row:state.queue[id],remote:null})
   }
  }
  archiveMismatch=false;historyMismatch=false;legacyUnverified=false
  Object.assign(headers,protectedHeaders(credential,{'Content-Type':'application/json'}))
  for(const x of Object.values(state.queue)){
   if(state.conflicts?.[x.id])continue
   const r=await archiveFetch('/events',{method:'POST',headers:{...headers,...proofHeaders(state.proof)},body:JSON.stringify(x)},signal)
   if(!current())return
   if(await failedGuard(r))return
   if(r.status===409||r.status===400){
    // A 409 body is not a verified history event. Use only a row from the
    // protected GET above; if absent, next sync replays verified history.
    if(r.status===409&&views&&observedRows.get(x.id)?.rev>x.rev)views.set(x.id,{scope:verified,row:x,remote:observedRows.get(x.id)})
    if(state.queue[x.id]!==x)continue
    dirty=true
    commitState({...state,conflicts:{...state.conflicts,[x.id]:r.status}});continue}
   if(!r.ok)throw r
   const y=await r.json()
   if(!current())return
   if(!sameEventReceipt(x,y))throw Error('未确认提交')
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
    if(!objectMap(value)||!Number.isSafeInteger(value.revision)||value.revision<0||!Array.isArray(value.groups)||!value.groups.every(g=>objectMap(g)&&Array.isArray(g.members)&&g.members.every(objectMap)))throw Error('invalid groups')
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
    const valid=Array.isArray(value)&&value.every(p=>objectMap(p)&&objectMap(p.identity)&&Array.isArray(p.collections)&&Array.isArray(p.challenges)&&p.challenges.every(objectMap)&&validPastCompletions(p))
    if(!valid)personalRefreshOK=false
    if(current()&&!personalSaving&&personalRevision===revision&&valid&&JSON.stringify(value)!==JSON.stringify(state.personalProfiles)){commitState({...state,personalProfiles:value});dirty=true}
   }else personalRefreshOK=false
  }catch(e){if(e instanceof ArchiveStorageError||signal?.aborted)throw e;personalRefreshOK=false}
  try{
   const revision=personalRevision
   const response=await archiveFetch('/personal/shelves',{headers},signal)
   if(await failedGuard(response))return
   if(response.ok&&current()){
    const value=await response.json()
    const valid=objectMap(value)&&Number.isSafeInteger(value.revision)&&value.revision>=0&&Array.isArray(value.items)&&value.items.every(objectMap)
    if(!valid)personalRefreshOK=false
    if(current()&&!personalSaving&&personalRevision===revision&&valid&&JSON.stringify(value)!==JSON.stringify(state.personalShelves)){commitState({...state,personalShelves:value});dirty=true}
   }else personalRefreshOK=false
  }catch(e){if(e instanceof ArchiveStorageError||signal?.aborted)throw e;personalRefreshOK=false}
  if(!current())return
  $('#sync').textContent=Object.keys(state.conflicts||{}).length?'有冲突 · 我的':Object.keys(state.queue).length?'待上传':personalRefreshOK?'已同步':'记录已同步 · 档案待刷新'
  if(dirty&&detail!=='@shelves'&&!$('#personalDetails')?.open&&!dirtyPersonalForm&&!personalSaving&&tab!==5&&!(tab===3&&profilePane)&&!$('main :focus')&&!$('#deviceToken'))draw()
  else if(dirty&&tab===5&&typeof shopState!=='undefined'&&shopState.pane==='我的数据'&&shopState.id&&!shopState.busy&&!$('main :focus'))paintShop()
 }catch(e){if(!canWriteArchive())return;if(e instanceof ArchiveReadError){reportArchiveReadFailure(e);return}$('#sync').textContent=e instanceof ArchiveStorageError?'本机存储失败 · 待重试':signal?.aborted?'同步超时 · 待重试':e.status===401?'密钥无效':e.status?'同步失败':'离线'}
 finally{busy=false;paintProfileSync()}
}

const $=s=>document.querySelector(s),main=$('main'),editor=$('#editor'),modal=$('dialog')
if((document.currentScript&&(typeof handleRecap!=='function'||typeof PlayLogLab!=='object'||typeof localToolsPage!=='function'||typeof miniPage!=='function'||typeof homeWidgets!=='function'||document.documentElement.dataset.shell!=='v34'||!document.currentScript.src.endsWith('/app.js?shell=v34')))||typeof scopedJSON!=='function'||typeof sync!=='function'||typeof profilePage!=='function'||typeof checkedBundle!=='function'||typeof libraryPage!=='function'||typeof parseArchive!=='function'){main.innerHTML='<h1>需要更新 PlayLog</h1><p>应用文件未完整加载。请联网后重新读取页面；不要清除站点数据。</p>';if($('#add'))$('#add').disabled=true;throw Error('Incomplete PlayLog application shell')}
const tabs=['今天','游戏库','足迹','我的','游玩统计','发现']
let homeDraft=null,homeDrag=null
let activeArchive='',editingScope=''
let state=blankArchive(),tab=0,detail='',day='',query='',profilePane='',busy=false,editing,shelfPlatform='',shelfOrder='recent',shelfGrid=typeof layoutShelfGrid==='function'?layoutShelfGrid():localStorage.shelfGrid!=='list',archiveImporting=false,archiveNote='',archiveMismatch=false,historyMismatch=false,legacyUnverified=false,steamActivityError=false
const save=()=>commitState(state)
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
 if(!same){homeDraft=null;if(typeof resetRecaps==='function')resetRecaps();if(typeof clearToolView==='function')clearToolView()}
 connectionEpoch++;clearSteamAttempt();activeArchive=id;if(!same){state=next;writerRawKey=key;writerRaw=targetRaw}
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
 if(busy||groupSaving||personalSaving||archiveImporting||archiveMismatch||!activeArchive||!archiveCredential()||!validProof(state.proof))return
 const credential=archiveCredential(),id=activeArchive
 let rows,personal
 try{rows=localArchiveRows();personal=localPersonal()}catch(e){if(e instanceof ArchiveReadError){reportArchiveReadFailure(e);return}throw e}
 if(!rows.length&&!hasPersonal(personal))return
 if(!confirm('将 '+rows.length+' 条本机记录、'+personal.profiles.length+' 个游戏档案与 '+personal.shelves.length+' 个智能列表合并到当前服务器？现有服务器版本和本机原件均保留。'))return
 archiveImporting=true
 try{
  if(await readArchiveIdentity(credential)!==id)throw Error('服务器档案已变化')
  if(credential!==archiveCredential()||id!==activeArchive)return
  const fields=['id','title','platform','device','start','end','rev','account','note','status','cover','achievement','appId','kind','minutes']
  const clean=rows.map(row=>Object.fromEntries(fields.filter(k=>row[k]!=null).map(k=>[k,row[k]])))
  const result=await archiveFetch('/archive/import',{method:'POST',headers:protectedHeaders(credential,{'Content-Type':'application/json'}),body:JSON.stringify({archiveId:id,rows:clean,...(hasPersonal(personal)?{personal}:{})})})
  if(await failedGuard(result))throw Error('档案保护')
  if(!result.ok)throw Error('合并失败')
  const receipt=await result.json()
  if(credential!==archiveCredential()||id!==activeArchive)return
  archiveNote='新增 '+receipt.added+' 条 · 已存在 '+receipt.existing+' 条 · 保留服务器版本 '+receipt.retained+' 条'+(receipt.personal?' · 新增个人档案 '+receipt.personal.profilesAdded+' 个 / 智能列表 '+receipt.personal.shelvesAdded+' 个':'')
 }catch{archiveNote='暂未确认合并结果，原档案保留，可重试。'}
 finally{archiveImporting=false}
 draw();await sync()
}
async function connectArchive(credential){
 if(!canWriteArchive()||archiveReadFailure||busy||groupSaving||archiveImporting||personalSaving||!credential)return
 busy=true
 try{
  const id=await readArchiveIdentity(credential)
  selectArchive(id);storeArchiveCredential(credential)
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
 if(recorderKey!==archiveCredential()||!archiveCredential())return ''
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
 if(target){const markup=recorderMarkup(tab===6||(tab===3&&profilePane==='devices'));if(target._lastRecorderMarkup!==markup){target.innerHTML=markup;target._lastRecorderMarkup=markup}}
}
async function refreshRecorder(){
 const scope=captureConnection(),credential=scope.key
 if(!canWriteArchive()||!credential||archiveReadFailure||archiveMismatch){recorderSnapshot=null;recorderFailed=false;recorderKey='';paintRecorder();return}
 if(recorderLoading||(tab===0&&!$('#liveRecorder')))return
 if(recorderKey!==credential){recorderSnapshot=null;recorderFailed=false;recorderKey=credential}
 recorderLoading=true
 try{
  const response=await archiveFetch('/presence',{headers:protectedHeaders(credential)},deadlineSignal(8000))
  if(!connectionCurrent(scope))return
  if(await scopedHistoryGuard(response,scope))return
  if(!response.ok)throw Error('unavailable')
  const data=await response.json()
  if(!connectionCurrent(scope))return
  recorderSnapshot=data;recorderReceived=Date.now();recorderFailed=false
 }catch{if(connectionCurrent(scope))recorderFailed=true}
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
   html=libraryPage(archive,games,identity,activity)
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
 if(tab===3){showAccounts();if(profilePane==='milestones')loadMilestones();if(profilePane==='devices')showDevices()}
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
async function saveGameGroups(groups){
 if(groupSaving||busy||archiveImporting)return
 const credential=archiveCredential(),old=credential?state.groups:state.localGroups
 const next={revision:old?.revision||0,groups}
 groupSaving=true
 try{
  if(credential){
   if(!old||!activeArchive||await readArchiveIdentity(credential)!==activeArchive)throw Error('请先确认当前服务器档案')
   const response=await archiveFetch('/game-groups',{method:'POST',headers:protectedHeaders(credential,{'Content-Type':'application/json'}),body:JSON.stringify(next)})
   if(credential!==archiveCredential())return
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
 const current=(archiveCredential()?state.groups:state.localGroups)?.revision||0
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
function edit(x){
 editing=x;editingScope=activeArchive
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
 if(b.dataset.recap){handleRecap(b.dataset.recap,b.dataset.ref);return}
 if(b.dataset.tool){handleTool(b.dataset.tool,b.dataset.toolId);return}
 if(b.dataset.mini){handleMini(b.dataset.mini);return}
 if(b.dataset.widget){editHome(b.dataset.widget,b.dataset.card);return}
 if(homeDraft&&b.dataset.tab!==undefined){
  if(!confirm('放弃未保存的首页布局？'))return
  homeDraft=null
 }
 if((b.dataset.tab!==undefined||b.dataset.profilePane||b.dataset.game||b.hasAttribute('data-profile-watch'))&&!allowSettingsLeave())return
 if(typeof clearToolView==='function'&&(b.dataset.profilePane||b.dataset.tab!==undefined))clearToolView()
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
 if(b.dataset.groupChoice){if(groupSaving)return;if(!groupSelected.size)groupRevision=(archiveCredential()?state.groups:state.localGroups)?.revision||0;const k=b.dataset.groupChoice;if(groupSelected.has(k))groupSelected.delete(k);else groupSelected.add(k);draw();return}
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
 if(b.dataset.date){if(tab===0){tab=2;resetFootprint();anchor=new Date(b.dataset.date+'T00:00:00')}day=b.dataset.date;draw();scrollTo(0,0)}
 if(b.id==='backStats'){day='';draw()}
 if(id)edit(state.data[id])
 const pending=b.dataset.copyPending||b.dataset.discardPending
 if(pending&&!busy&&state.queue[pending]&&canWriteArchive()&&confirm(b.dataset.copyPending?'另存为独立场次？服务器原记录保留，两条独立记录可能影响场次统计。':'仅放弃此设备未提交的修改？服务器记录不会删除。')){
  const next={...state,data:{...state.data},queue:{...state.queue},conflicts:{...state.conflicts},cursor:0}
  if(b.dataset.copyPending){if(state.conflicts?.[pending]!==409||state.queue[pending].deleted)return;const copy={...next.queue[pending],id:crypto.randomUUID(),rev:0,deleted:false};next.queue[copy.id]=next.data[copy.id]=copy}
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
 case 'syncNow':sync();break
 case 'connect':if(busy||archiveImporting||groupSaving||personalSaving)return alert('正在同步，请稍后连接');if($('#key').value){const k=$('#key').value;$('#key').value='';connectArchive(k)}break
 case 'stop':if(busy||archiveImporting||groupSaving||personalSaving)return alert('正在同步，请稍后切换');if(!archiveCredential()||!confirm('切回本机档案？当前服务器缓存及 '+Object.keys(state.queue).length+' 条待上传记录仍保留在浏览器。'))break;try{selectArchive('');forgetArchiveCredential();recorderSnapshot=null;recorderKey='';$('#sync').textContent='本机';draw()}catch(e){if(e instanceof ArchiveReadError)reportArchiveReadFailure(e);else alert(e.message)}break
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
document.onchange=e=>{
 if(e.target.id==='shareTitle'){$('#yearPreview').innerHTML=currentImage();return}
 if(e.target.id==='layoutFile'){loadLayout(e.target.files?.[0]);e.target.value='';return}
 if(e.target.id==='toolFile'){previewTool(e.target.files?.[0]);e.target.value='';return}if(e.target.id==='footprintPlatform'){footprintPlatform=e.target.value;draw();return}if(e.target.id==='importPersonal'){transferBundle(e.target.files?.[0]);e.target.value='';return}if(e.target.id==='progressFilter'){progressFilter=e.target.value;draw()}if(e.target.id==='collectionFilter'){collectionFilter=e.target.value;draw()}if(e.target.id==='personalChoice'){const form=$('#personalForm');if(!allowPersonalLeave()){if(form)e.target.value=form.dataset.key;return}personalChoice=e.target.value;draw();const section=$('#personalDetails');if(section)section.open=true}if(e.target.id==='shelfPlatform'){shelfPlatform=e.target.value;draw()}if(e.target.id==='shelfOrder'){shelfOrder=e.target.value;draw()}if(e.target.id==='achievementAccount')showAchievements();if(e.target.id==='sourceFilter'){sourceFilter=e.target.value;draw()}if(e.target.id==='day'&&e.target.value){day=e.target.value;anchor=new Date(day+'T00:00:00');draw()}}
editor.onsubmit=e=>{
 e.preventDefault()
 if(editingScope!==activeArchive)return alert('当前档案已变更，请重新打开记录。')
 let x={...editing,...Object.fromEntries(new FormData(editor))}
 for(let k of ['start','end'])x[k]=Date.parse(x[k])/1000
 if(x.title!==editing.title||x.platform!==editing.platform)delete x.appId
 if(!validSessionDraft(x))return alert('检查名称、平台、设备及起止时间')
 if(Object.values(state.data).some(r=>r.id!==x.id&&playable(r)&&r.start<x.end&&r.end>x.start)&&!confirm('与已有场次重叠。汇总时重叠只计一次，仍要保存吗？'))return
 change(x)
}
function validSessionDraft(x){return ['title','platform','device'].every(k=>bounded(x[k],2000,true))&&['account','note','status','cover','achievement'].every(k=>bounded(x[k]??'',2000))&&Number.isSafeInteger(x.start)&&Number.isSafeInteger(x.end)&&x.start>=0&&x.end>=x.start&&x.end<=now()+300}
function initializeApplication(){
 initializeArchive()
 if(sessionStorage.steamAttempt&&archiveCredential()){tab=3;profilePane='accounts'}
 draw();sync();refreshRecorder()
 let shownDay=new Date().toDateString()
 function checkCalendar(){
  const date=new Date().toDateString()
  if(date===shownDay||document.hidden)return
  shownDay=date
  if(canWriteArchive()&&!archiveReadFailure&&(tab===0||(tab===3&&['tools','myWeek'].includes(profilePane))))draw()
 }
 document.addEventListener('visibilitychange',checkCalendar)
 setInterval(checkCalendar,60000)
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
window.addEventListener('beforeunload',e=>{
 if(homeDraft){e.preventDefault();e.returnValue=''}
})
document.addEventListener('dragstart',e=>{
 const handle=e.target.closest?.('[data-grip]')
 if(!homeDraft||!handle)return
 homeDrag=handle.dataset.grip
 e.dataTransfer.setData('text/plain',homeDrag)
})
document.addEventListener('dragend',()=>{homeDrag=null})
document.addEventListener('dragover',e=>{
 if(homeDraft&&homeDrag&&e.target.closest?.('[data-slot]'))e.preventDefault()
})
document.addEventListener('drop',e=>{
 const slot=e.target.closest?.('[data-slot]')
 if(!slot||!homeDraft||!homeDrag)return
 e.preventDefault()
 editHome('move',homeDrag,slot.dataset.slot)
 homeDrag=null
})
window.addEventListener('storage',e=>{
 if(!canWriteArchive()||(e.storageArea&&e.storageArea!==localStorage))return
 const key=e.key
 if(typeof toolKey==='function'&&key===toolKey()&&!archiveReadFailure&&(tab===0||tab===3&&profilePane==='tools'))draw()
 if(typeof miniKey==='function'&&!archiveReadFailure&&
    ((key===miniKey()&&tab===0)||((key===miniKey()||key===homeKey())&&tab===3&&['tools','myWeek'].includes(profilePane))))draw()
 if(typeof homeKey==='function'&&key===homeKey()&&tab===0&&!archiveReadFailure){
  if(homeDraft)homeDraft.notice='布局已在其他页面变更，请取消后重新编辑。'
  draw()
 }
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

window.addEventListener('pageshow',e=>{if(e.persisted&&!canWriteArchive()){location.reload();return}if(canWriteArchive()&&tab===3){showAccounts();sync()}})

let achievementRequestEpoch=0
async function showAchievements(){
 const panel=$('#gameAchievements'),select=$('#achievementAccount'),host=$('#achievementEntries')
 if(!panel||!select||!host)return
 const value=select.value, parts=value.split('/')
 if(parts.length!==2||!/^\d{17}$/.test(parts[0])||!/^\d+$/.test(parts[1]))return
 const secret=archiveCredential(),scope=activeArchive,epoch=++achievementRequestEpoch
 panel.dataset.loaded='true'
 host.textContent='正在读取成就…'
 const relevant=()=>canWriteArchive()&&host.isConnected&&epoch===achievementRequestEpoch&&select.value===value&&secret===archiveCredential()&&scope===activeArchive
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

if('serviceWorker' in navigator&&window.isSecureContext)navigator.serviceWorker.register('/sw.js').catch(()=>{})

startPlayLog()

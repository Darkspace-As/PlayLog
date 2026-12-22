/* Android-only offline adapter. The web archive writer remains the sole commit path. */
'use strict'
const MobileTransfer = (() => {
 const uuid=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i
 const accountKey=a=>JSON.stringify([a.site,a.alias])
 const select=(item,keys)=>Object.fromEntries(keys.split(' ').filter(k=>item[k]!=null).map(k=>[k,item[k]]))
 function requireValid(ok){if(!ok)throw Error('无法识别的跨设备文件，原数据已保留')}
 function unique(list){return new Set(list).size===list.length}
 function row(raw){
  requireValid(raw.deleted==null||raw.deleted===false)
  const r=select(raw,'id title platform device start end rev note account achievement cover status kind appId minutes')
  requireValid(typeof r.id==='string' && /^[0-9a-z-]{1,80}$/i.test(r.id) && bounded(r.title,2000,true)&&bounded(r.platform,2000,true)&&bounded(r.device,2000,true))
  requireValid([r.start,r.end,r.rev].every(Number.isSafeInteger) && r.start>=0 && r.end<253402300800 && r.rev>=0)
  requireValid((r.kind==null && r.end>r.start)||(r.kind==='library'&&r.end>=r.start))
  for(const field of ['note','account','achievement','cover','status','appId'])requireValid(r[field]==null||bounded(r[field],2000))
  requireValid(!r.cover||r.cover.startsWith('https://'))
  requireValid(r.minutes==null||Number.isSafeInteger(r.minutes)&&r.minutes>=0&&r.minutes<=100000000)
  r.rev=Math.max(1,r.rev)
  return r
 }
 function account(raw){
  const a=select(raw,'uid site alias nickname remoteName externalID publicPlayerID portrait lastRead lastImport')
  requireValid(typeof a.uid==='string' && /^[a-f0-9]{64}$/.test(a.uid)&&['Steam','Epic','GOG','PSN','Xbox','Switch'].includes(a.site)&&bounded(a.alias,128,true))
  for(const k of ['nickname','remoteName','externalID'])requireValid(a[k]==null||bounded(a[k],200))
  requireValid(a.publicPlayerID==null||a.site==='GOG'&&typeof a.publicPlayerID==='string'&&/^[1-9][0-9]{0,19}$/.test(a.publicPlayerID))
  for(const k of ['lastRead','lastImport'])requireValid(a[k]==null||Number.isFinite(a[k])&&Math.abs(a[k])<253402300800)
  requireValid(a.portrait==null||bounded(a.portrait,666668)&&a.portrait.length%4===0&&/^[a-zA-Z0-9+/]*={0,2}$/.test(a.portrait)&&
   a.portrait.length/4*3-(a.portrait.endsWith('==')?2:a.portrait.endsWith('=')?1:0)<=500000)
  requireValid(Array.isArray(raw.games)&&raw.games.length<=10000&&Array.isArray(raw.selected))
  a.games=raw.games.map(game=>{
   const g=select(game,'title appId cover minutes earned total steamMetadataID productKind epicStoreURL')
   requireValid(bounded(g.title,300,true)&&bounded(g.appId,200,true)&&/^[A-Za-z0-9_.:-]+$/.test(g.appId))
   requireValid(bounded(g.cover,2000)&&(!g.cover||g.cover.startsWith('https://')))
   for(const k of ['minutes','earned','total'])requireValid(g[k]==null||Number.isSafeInteger(g[k])&&g[k]>=0&&g[k]<=(k==='minutes'?100000000:100000))
   requireValid(g.total==null||(g.earned||0)<=g.total)
   requireValid(g.steamMetadataID==null||Number.isSafeInteger(g.steamMetadataID)&&g.steamMetadataID>=1&&g.steamMetadataID<=4294967295)
   requireValid(g.productKind==null||['game','dlc','other'].includes(g.productKind))
   requireValid(g.epicStoreURL==null||bounded(g.epicStoreURL,1000)&&/^https:\/\/store\.epicgames\.com\/(?:[a-z]{2}(?:-[A-Za-z]{2})?\/)?p\/[A-Za-z0-9_-]+\/?$/.test(g.epicStoreURL))
   return g
  })
  const ids=new Set(a.games.map(g=>g.appId))
  requireValid(ids.size===a.games.length&&raw.selected.every(k=>ids.has(k)))
  a.selected=[...new Set(raw.selected)]
  return a
 }
 function validate(packet){
  requireValid(packet?.format==='playlog-mobile'&&packet.version===1&&typeof packet.device==='string'&&uuid.test(packet.device))
  requireValid(Array.isArray(packet.rows)&&packet.rows.length<=100000&&Array.isArray(packet.accounts)&&packet.accounts.length<=200)
  const rows=packet.rows.map(row),accounts=packet.accounts.map(account)
  requireValid(unique(rows.map(r=>r.id))&&unique(accounts.map(a=>a.uid))&&unique(accounts.map(accountKey)))
  const personal=checkedBundle(packet.personal)
  return {format:'playlog-mobile',version:1,device:packet.device.toUpperCase(),rows,accounts,personal}
 }
 const libraryKey=r=>r.kind==='library'&&r.appId?JSON.stringify([r.platform,r.account||'',r.appId]):null
 function plan(source,current){
  const p=validate(source),data={...current.data},accounts=[...(current.mobileAccounts||[])],blocked=new Set()
  let conflicts=0,added=0,updatedAccounts=0,newGames=0
  for(const a of p.accounts){
   const same=accounts.find(b=>b.uid===a.uid||accountKey(b)===accountKey(a))
   if(!same)accounts.push(a)
   else if(same.uid!==a.uid||accountKey(same)!==accountKey(a)||same.externalID!==a.externalID||(same.publicPlayerID!=null&&a.publicPlayerID!=null&&same.publicPlayerID!==a.publicPlayerID)){blocked.add(accountKey(a));conflicts++}
   else {
    // An unpaired Android reception is additive: merge only previously unseen
    // goods into the verified account UID. Never replace existing fields or
    // reselect/deselect an existing game on the basis of another snapshot.
    const existing=new Map(same.games.map(g=>[g.appId,g]))
    const added=a.games.filter(g=>!existing.has(g.appId))
    if(a.games.some(g=>existing.has(g.appId)&&JSON.stringify(existing.get(g.appId))!==JSON.stringify(g)))conflicts++
    if(added.length||same.publicPlayerID==null&&a.publicPlayerID!=null){
     const selected=new Set(a.selected)
     const merged=account({...same,publicPlayerID:same.publicPlayerID??a.publicPlayerID,games:[...same.games,...added],selected:[...same.selected,...added.filter(g=>selected.has(g.appId)).map(g=>g.appId)]})
     accounts[accounts.indexOf(same)]=merged;updatedAccounts++;newGames+=added.length
    }
   }
  }
  const known=new Set(Object.values(data).map(libraryKey).filter(Boolean))
  for(const r of p.rows){
   if(blocked.has(JSON.stringify([r.platform,r.account])))continue
   if(Object.hasOwn(data,r.id)){
    const local=data[r.id]
    if(local.deleted||JSON.stringify({...row(local),rev:r.rev})!==JSON.stringify(r))conflicts++
    continue
   }
   const key=libraryKey(r)
   if(key&&known.has(key)){conflicts++;continue}
   if(key)known.add(key)
   data[r.id]=r;added++
  }
  const profiles=[...(current.personalProfiles||[])],old=current.personalShelves||{items:[],revision:0},shelves=[...old.items]
  const byKey=new Map(profiles.map(x=>[personalKey(x.identity),x]))
  for(const v of p.personal.profiles){
   const existing=byKey.get(personalKey(v.identity))
   if(!existing)profiles.push({...v,revision:crypto.randomUUID().replaceAll('-','')})
   else {
    // Never silently erase a previous round when a peer (including an older
    // client) sends a different personal profile.
    const canonical=checkedBundle({format:'playlog-personal',version:1,profiles:[existing],shelves:[]}).profiles[0]
    if(JSON.stringify(canonical)!==JSON.stringify(v))conflicts++
   }
  }
  for(const v of p.personal.shelves)if(!shelves.some(s=>s.id===v.id||normalizedGameValue(s.name)===normalizedGameValue(v.name)))shelves.push(v)
  requireValid(accounts.length<=200&&Object.keys(data).length<=100000&&profiles.length<=10000&&shelves.length<=50)
  const next={...current,data,mobileAccounts:accounts,personalProfiles:profiles,personalShelves:{items:shelves,revision:old.revision+Number(shelves.length!==old.items.length)}}
  return {next,summary:'新增账号 '+(accounts.length-(current.mobileAccounts||[]).length)+' · 补充账号 '+updatedAccounts+'（'+newGames+' 款新预览） · 游戏与场次 '+added+' · 个人档案 '+(profiles.length-(current.personalProfiles||[]).length)+' · 列表 '+(shelves.length-old.items.length)+' · 账号或记录冲突 '+conflicts}
 }
 function snapshot(){
  const device=localStorage.mobileDevice||crypto.randomUUID().toUpperCase()
  localStorage.mobileDevice=device
  return validate({format:'playlog-mobile',version:1,device,accounts:state.mobileAccounts||[],rows:Object.values(state.data).filter(r=>!r.deleted),personal:personalBundle()})
 }
 const platforms=['Steam','Epic','GOG','PSN','Xbox','Switch']
 function newLocalAccount(current,args){
  requireValid(platforms.includes(args.site)&&typeof args.alias==='string'&&typeof args.nickname==='string')
  const alias=args.alias.trim(),nickname=args.nickname.trim(),accounts=current.mobileAccounts||[]
  requireValid(bounded(alias,128,true)&&bounded(nickname,200)&&accounts.length<200)
  // The randomly generated portable identity identifies a local profile, NOT a verified platform player.
  requireValid(!accounts.some(a=>a.site===args.site&&normalizedGameValue(a.alias)===normalizedGameValue(alias)))
  const uid=(crypto.randomUUID()+crypto.randomUUID()).replaceAll('-','')
  const created=account({uid,site:args.site,alias,...(nickname?{nickname}:{}),games:[],selected:[]})
  return {...current,mobileAccounts:[...accounts,created]}
 }
 const previewSize=20
 function previewRows(a,offset=0){
  if(!a||!Number.isSafeInteger(offset)||offset<0||offset>=Math.max(1,a.games.length))return ''
  const shown=a.games.slice(offset,offset+previewSize)
  const badge=g=>[g.minutes!=null?g.minutes+' 分钟':'',g.earned!=null?g.earned+'/'+(g.total??'—')+' 已解锁':''].filter(Boolean).join(' · ')||'暂无可读取的进度'
  const button=(text,to)=>'<button type="button" data-mobile-account="'+esc(a.uid)+'" data-mobile-offset="'+to+'">'+text+'</button>'
  return (shown.map(g=>'<div class="row">'+art({title:g.title,platform:a.site,account:a.alias,appId:g.appId,cover:g.cover})+'<div><strong>'+esc(g.title)+'</strong><small>'+esc(badge(g))+'</small></div></div>').join('')||'<p>尚无账号预览，可通过跨设备文件接收游戏。</p>')+
   (a.games.length>previewSize?'<footer><small>'+String(offset+1)+'–'+Math.min(offset+previewSize,a.games.length)+' / '+a.games.length+'</small>'+
    (offset>0?button('上一页',Math.max(0,offset-previewSize)):'')+(offset+previewSize<a.games.length?button('下一页',offset+previewSize):'')+'</footer>':'')
 }
 function panel(){
  const accounts=state.mobileAccounts||[]
  return '<button class="backLink" data-profile-pane="home">‹ 我的</button><h1>跨设备同步</h1>'+
   '<div class="prefBlock"><h2>本机与云盘文件</h2><p>选择其他设备导出的 JSON，预览后仅补充缺失的账号、游戏和记录；本机已有值优先。</p>'+
   '<label>从文件接收<input id="mobileRead" type="file" accept=".json,application/json"></label><button class="primary" id="mobileSave">导出跨设备文件</button>'+
   '<p>含私人资料，请保存到自己的文件夹。网页登录不会随文件转移。</p></div><h2>本机账号 · '+accounts.length+'</h2>'+
   '<details class="prefBlock"><summary>添加本机账号</summary><form id="mobileAccountForm">'+
   '<label>平台<select name="site">'+platforms.map(site=>'<option>'+site+'</option>').join('')+'</select></label>'+
   '<label>账号别名<input name="alias" maxlength="128" required placeholder="例如 Steam2"></label>'+
   '<label>展示昵称（可选）<input name="nickname" maxlength="200"></label>'+
   '<p>只用于本机归档和记录，不登录或读取平台数据。</p><button class="primary" type="submit">保存账号</button></form></details>'+
   accounts.map(a=>'<details class="prefBlock"><summary>'+esc(a.nickname||a.remoteName||a.alias)+' · '+esc(a.site)+' · '+a.games.length+' 款</summary>'+
    '<small>账号别名：'+esc(a.alias)+' · '+(a.lastRead!=null?'来源文件中的预览':'本机档案 · 未验证登录')+'</small>'+
    '<div data-mobile-preview="'+esc(a.uid)+'">'+previewRows(a)+'</div></details>').join('')
 }
 // Cache the index for one archive revision. A native dialog requests only
 // one bounded page; the bridge never returns the entire catalogue.
 let gameSource=null, gameIndex=[]
 function games(current,query='',offset=0){
  requireValid(typeof query==='string'&&query.length<=300&&Number.isSafeInteger(offset)&&offset>=0)
  if(gameSource!==current.data){
   const map=new Map()
   for(const r of Object.values(current.data)){
    if(r.deleted||!r.title||!r.platform||!r.id)continue
    const key=JSON.stringify([r.platform,r.account||'',r.appId||'',r.appId?'':normalizedGameValue(r.title)])
    const previous=map.get(key)
    const isLibrary=r.kind==='library',end=isLibrary?0:r.end
    if(!previous)map.set(key,{row:r,last:end})
    else {
     previous.last=Math.max(previous.last,end)
     if((isLibrary&&previous.row.kind!=='library')||
        (isLibrary===(previous.row.kind==='library')&&r.end>previous.row.end))previous.row=r
    }
   }
   gameIndex=[...map.values()].sort((a,b)=>b.last-a.last||a.row.title.localeCompare(b.row.title)||a.row.id.localeCompare(b.row.id))
     .map(g=>select(g.row,'id title platform account appId cover'))
   gameSource=current.data
  }
  const term=normalizedGameValue(query)
  const matched=term?gameIndex.filter(r=>[r.title,r.platform,r.account||'',r.appId||''].some(v=>normalizedGameValue(v).includes(term))):gameIndex
  return {total:matched.length,offset,items:matched.slice(offset,offset+40)}
 }
 function recordingSource(current,args){
  if(args.gameId==null)return {}
  const r=current.data[args.gameId]
  requireValid(r&&!r.deleted&&r.id===args.gameId&&r.title===args.title.trim()&&r.platform===args.platform.trim()&&
   (r.account||'')===args.account.trim()&&(r.appId||'')===(args.appId||'')&&(r.cover||'')===(args.cover||''))
  return select(r,'appId cover')
 }
 // A confirmation consumes the exact merge that was previewed. Replaying
 // counts cannot authorize a different file or an edit over a newer archive.
 let pending=null
 function nativeAction(op,args={}){
  try{
   const prior=pending
   if(op==='preview'||op==='receive'||op==='cancel')pending=null
   if(op==='cancel')return {ok:true}
   if(activeArchive||archiveReadFailure||archiveImporting||busy)throw Error()
   assertArchiveWriter()
   if(op==='snapshot')return snapshot()
   if(homeDraft||personalSaving||groupSaving||document.querySelector('dialog[open],#personalForm[data-dirty="1"],#deviceToken'))throw Error()
   if(op==='open'){
    if(typeof clearToolView==='function')clearToolView()
    tab=3;detail='';profilePane='mobile';draw();scrollTo(0,0)
    return {ok:true}
   }
   if(op==='games')return games(state,args.query??'',args.offset??0)
   if(op==='createAccount'){commitState(newLocalAccount(state,args));try{draw()}catch{};return {ok:true}}
   if(op==='add'){
    const minutes=Number(args.minutes),end=now()
    const entry=row({id:crypto.randomUUID(),title:args.title.trim(),platform:args.platform.trim(),
     account:args.account.trim(),device:'Android',start:end-minutes*60,end,rev:1,status:'在玩',...recordingSource(state,args)})
    requireValid(Number.isSafeInteger(minutes)&&minutes>=1&&minutes<=1440&&Object.keys(state.data).length<100000)
    if(!args.confirmed&&Object.values(state.data).some(r=>!r.deleted&&r.kind!=='library'&&r.start<end&&r.end>entry.start))return {overlap:true}
    commitState({...state,data:{...state.data,[entry.id]:entry}})
    try{draw()}catch{}
    return {ok:true}
   }
   if(op==='summary'){
    const rows=Object.values(state.data).filter(r=>!r.deleted&&r.kind!=='library')
    rows.sort((a,b)=>b.end-a.end)
    return {count:rows.length,accounts:(state.mobileAccounts||[]).map(a=>({site:a.site,alias:a.alias})),
     recent:rows.slice(0,5).map(r=>select(r,'title platform account appId cover start end'))}
   }
   if(op==='preview'){
    const packet=JSON.parse(args.text)
    const {next,summary}=plan(packet,state)
    requireValid(packet.device.toUpperCase()!==localStorage.mobileDevice?.toUpperCase())
    const ticket=crypto.randomUUID()
    pending={ticket,next,raw:writerRaw,base:state}
    return {summary,device:packet.device,ticket}
   }
   if(op==='receive'){
    requireValid(prior&&args.ticket===prior.ticket&&args.text===undefined&&prior.raw===writerRaw&&prior.base===state)
    commitState(prior.next);personalRevision++
    try{draw()}catch{}
    return {ok:true}
   }
  }catch{return null}
  return null
 }
 return {plan,panel,snapshot,nativeAction,previewRows}
})()
if(typeof document!=='undefined'){
 document.addEventListener('submit',e=>{
  if(e.target.id!=='mobileAccountForm')return
  e.preventDefault()
  if(profilePane!=='mobile'||activeArchive)return
  const f=new FormData(e.target)
  const result=MobileTransfer.nativeAction('createAccount',{site:f.get('site'),alias:f.get('alias'),nickname:f.get('nickname')||''})
  if(!result?.ok)alert('未保存。请检查平台、别名是否重复、未完成编辑和本机空间。')
 })
 document.addEventListener('click',e=>{
  const b=e.target.closest('button[data-mobile-account]')
  if(!b||profilePane!=='mobile'||activeArchive)return
  const a=(state.mobileAccounts||[]).find(item=>item.uid===b.dataset.mobileAccount)
  const target=b.closest('[data-mobile-preview]')
  if(a&&target&&target.dataset.mobilePreview===a.uid){
   const html=MobileTransfer.previewRows(a,Number(b.dataset.mobileOffset))
   if(html)target.innerHTML=html
  }
 })

 document.addEventListener('change',async e=>{
  if(e.target.id!=='mobileRead')return
  const file=e.target.files?.[0];e.target.value=''
  if(!file)return
  try{
   if(file.size>24000000)throw Error('文件超过 24 MB')
   const packet=JSON.parse(await file.text())
   if(activeArchive||profilePane!=='mobile'||!canWriteArchive())return
   const {next,summary}=MobileTransfer.plan(packet,state)
   if(confirm(summary+'。已有项目不会被覆盖，确认合并？')){
    commitState(next);personalRevision++;draw()
   }
  }catch(err){alert('无法接收文件，请核对格式和本机剩余空间。')}
 })
 document.addEventListener('click',e=>{
  if(e.target.id!=='mobileSave'||activeArchive||archiveReadFailure)return
  try{
   const packet=MobileTransfer.snapshot(),body=JSON.stringify(packet)
   if(new Blob([body]).size>24000000)throw Error('文件超过 24 MB')
   download(body,'PlayLog-'+packet.device+'.json')
  }catch(err){alert(err.message)}
 })
}

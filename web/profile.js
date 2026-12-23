/* Profile settings, account and device views; no archive writes on render. */
function profilePage(games,list){
 const back='<button class="backLink" data-profile-pane="home">‹ 我的</button>'
 if(profilePane==='tools'||profilePane==='myWeek')return miniPage(list)
 if(profilePane==='backup')return backupPage()
 if(profilePane==='milestones')return back+'<h1>成就与里程碑</h1><div id="milestoneContent">'+milestonePanel(Object.values(state.data).filter(x=>!x.deleted))+'</div>'
 if(profilePane==='appearance')return back+'<h1>外观与主题</h1>'+appearancePanel()
 if(profilePane==='gogPublic')return '<button class="backLink" data-profile-pane="accounts">‹ 游戏账号</button><h1>添加 GOG</h1><div class="prefBlock"><h2>公开游戏库与时长</h2><p>请输入 GOG 用户名或公开主页链接。请在 GOG 隐私设置中公开游戏，不需要密码或 Cookie。</p><label for="gogProfile">GOG 玩家</label><input id="gogProfile" maxlength="1024" autocomplete="off" spellcheck="false" placeholder="用户名或 gog.com/u/…"><button class="primary" id="gogImport">导入游戏与时长</button><p id="gogStatus" role="status" aria-live="polite"></p></div>'
 if(profilePane==='accounts')return back+'<h1>游戏账号</h1>'+(archiveCredential()?'<div id="steamLinks" aria-live="polite"><p>正在读取已连接账号…</p></div><div class="actionRow"><button class="primary" data-steam="start">登录 Steam</button><button id="refreshAccounts">刷新账号</button></div><button class="row" data-profile-pane="gogPublic">GOG · 添加公开游戏库 ›</button>':'<p>连接个人服务器后可登录 Steam 或读取 GOG 公开游戏。</p><button data-profile-pane="sync">连接个人服务器 ›</button>')+'<div class="prefBlock"><h2>其他平台</h2><div id="librarySources" aria-live="polite">'+(archiveCredential()?'正在读取已导入来源…':'未连接服务器。')+'</div><p id="gogStatus" role="status" aria-live="polite"></p><button class="row" data-profile-pane="sourceCapabilities">平台数据支持范围 ›</button><p>Epic、GOG 购买库可通过 iPhone 网页读取或桌面 Heroic 同步；Amazon Games 可通过桌面游戏库同步。</p></div>'
 if(profilePane==='sourceCapabilities')return '<button class="backLink" data-profile-pane="accounts">‹ 游戏账号</button><h1>平台数据支持范围</h1>'+[
  ['Steam','网页登录或公开资料','服务器授权与公开游戏、时长；成就视隐私'],
  ['Epic','iPhone 登录或 Heroic','购买与领取记录；不等于完整授权库，时长、成就未提供'],
  ['GOG','公开主页或 iPhone 网页登录','公开游戏、图片、可见分钟；登录购买库补充未公开商品'],
  ['Xbox','iPhone 玩家代号','网页可见的游戏与成就；累计时长未保证'],
  ['PSN','iPhone 公开在线 ID','PSNProfiles 可见的奖杯与游戏，不代表官方完整资产'],
  ['Switch','iPhone Nintendo 登录','可见购买/游玩记录；完整历史和时长不保证']
 ].map(([name,method,fields])=>'<div class="prefBlock"><h2>'+name+'</h2><strong>'+method+'</strong><p>'+fields+'</p></div>').join('')
 if(profilePane==='sync')return back+'<h1>连接与同步</h1>'+profileSyncCard()+'<div class="prefBlock"><h2>个人服务器</h2><p>使用当前网站对应的服务器及其同步密钥。连接后仍保留本机独立档案。</p><label for="key">同步密钥</label><input id="key" type="password" autocomplete="off" spellcheck="false" placeholder="输入同步密钥"><div class="actionRow"><button class="primary" id="connect">验证并连接</button>'+ (archiveCredential()?'<button id="stop">切回本机</button>':'')+'</div></div><button class="row" data-profile-pane="advanced"><div>冲突、恢复与本机档案<small>查看原始备份和待处理修改</small></div>›</button>'
 if(profilePane==='devices')return back+'<h1>设备与授权</h1><div class="prefBlock"><h2>电脑记录器</h2><div id="liveRecorder">'+(archiveCredential()?recorderMarkup(true)||'<p>正在确认电脑状态…</p>':'<p>尚未连接服务器。</p>')+'</div></div><div class="prefBlock"><h2>同步设备授权</h2>'+(archiveCredential()?'<button id="loadDevices">刷新授权列表</button><div id="deviceAccess" aria-live="polite"><p>正在确认设备权限…</p></div><div id="issuedDevice" aria-live="polite"></div>':'<p>连接个人服务器后可管理单独的设备连接码。</p><button data-profile-pane="sync">连接服务器 ›</button>')+'</div>'
 if(profilePane==='advanced')return back+'<h1>高级设置</h1>'+profileSyncCard()+
  '<div class="prefBlock"><h2>档案维护</h2><p>这里的恢复和合并操作不会自动删除原始文件。先导出副本并妥善保存。</p><button data-profile-pane="sync">连接与同步 ›</button></div>'+
 (historyMismatch?'<div class="prefBlock"><h2>同步保护</h2><p>'+(legacyUnverified?'旧版未同步修改缺少历史校验信息。可保留原始修改并重新读取服务器档案。':'服务器历史已回退或不同。旧档案及待上传记录仍保留，恢复原档案或安全恢复服务器后重新连接。')+'</p><button id="exportProtected">导出保留档案</button>'+(legacyUnverified?'<button id="rebuildLegacy">保留旧修改并重新读取</button>':'')+'</div>':'')+
 (activeArchive&&localStorage['playlogHistoryRecovery:'+activeArchive]?'<div class="prefBlock"><h2>旧修改备份</h2><p>保留了升级前的本机档案与未提交修改。</p><button id="exportLegacyHistory">导出旧修改备份</button></div>':'')+
 (activeArchive&&hasLocalArchive()?'<div class="prefBlock"><h2>本机档案</h2><p>'+localArchiveRows().length+' 条本机条目</p><button id="copyLocal">合并本机档案</button>'+(archiveNote?'<p>'+esc(archiveNote)+'</p>':'')+'</div>':'')+
 (activeArchive&&localArchiveReadFailure?'<div class="prefBlock"><h2>本机档案需要恢复</h2><p>当前云端缓存仍可使用；无法读取的本机原始文件未修改。</p><button id="recoverLocalArchive">查看恢复选项</button></div>':'')+corruptBackupsMarkup()+
 (localStorage.playlogRecovery?'<div class="prefBlock"><h2>旧版档案备份</h2><p>旧版同步归属无法确认，已保留原始缓存与待同步数据。</p><button id="recoverArchive">导出旧版档案</button></div>':'')+
 '<div id="pendingComparisons">'+pendingComparisonsMarkup()+'</div>'+'<button class="row" data-profile-pane="backup">备份与导出 ›</button>'
 const platforms=[...new Set(list.map(x=>x.platform))].sort()
 const entry=(pane,label,caption)=>'<button data-profile-pane="'+pane+'"><div><strong>'+label+'</strong><small>'+caption+'</small></div><span aria-hidden="true">›</span></button>'
 return '<h1>我的</h1><div class="hero profileHero"><small>PlayLog 实际记录</small><b>'+fmt(total(list))+'</b><div class="profileCounts"><span><strong>'+games.size+'</strong><small>游戏</small></span><span><strong>'+list.length+'</strong><small>游玩记录</small></span><span><strong>'+platforms.length+'</strong><small>记录平台</small></span></div></div>'+profileSyncCard()+
 '<h2>档案与设备</h2><div class="prefBlock menuGroup profileMenu">'+entry('sync','连接与同步','本机档案与服务器连接')+entry('accounts','游戏账号','Steam 授权与其他平台导入')+entry('devices','设备与授权','记录器状态、设备连接码')+'</div>'+
 '<h2>游戏与偏好</h2><div class="prefBlock menuGroup profileMenu">'+entry('milestones','成就与里程碑','平台成就、通关与挑战')+'<button data-profile-watch><div><strong>收藏与降价提醒</strong><small>Steam 地区价格与发行变化</small></div><span aria-hidden="true">›</span></button>'+entry('tools','小程序','我的七天、权限与首页固定')+entry('appearance','外观与主题','布局、配色与显示模式')+'</div>'+
 '<h2>数据与维护</h2><div class="prefBlock menuGroup profileMenu">'+entry('backup','备份与导出','场次、个人档案及智能列表')+entry('advanced','高级设置','冲突、恢复与本机档案合并')+'</div>'+
 (platforms.length?'<h2>实际记录 · 各平台</h2><small>不同平台可能重叠，不应将各项直接相加。</small>'+platforms.map(p=>'<div class="row"><div>'+esc(p)+'</div>'+fmt(total(list.filter(x=>x.platform===p)))+'</div>').join(''):'')

}
function profileSyncStatus(){
 if(!archiveCredential())return {label:'本机档案',description:'仅在当前浏览器保存；可先记录，再选择连接。'}
 if(archiveMismatch)return {label:'同步暂停',description:historyMismatch?'服务器历史不一致，请保留档案并检查高级设置。':'服务器档案已变化，请重新确认连接。'}
 if(!activeArchive||!validProof(state.proof))return {label:'等待确认档案',description:'尚未确认服务器历史，不发送未确认的修改。'}
 return {label:'服务器档案',description:busy?'正在同步或验证连接…':$('#sync')?.textContent||'等待同步状态'}
}
function profileSyncContent(){
 const s=profileSyncStatus(),pending=Object.keys(state.queue||{}).length,conflicts=Object.keys(state.conflicts||{}).length
 return '<div class="sectionHeading"><h2>'+esc(s.label)+'</h2><small>'+esc(s.description)+'</small></div><div class="profileSyncCounts"><span><strong>'+pending+'</strong><small>待上传</small></span><span><strong>'+conflicts+'</strong><small>待处理冲突</small></span></div>'
}
function profileSyncCard(){
 return '<div class="prefBlock profileSyncCard"><div id="profileSyncSummary" role="status" aria-live="polite">'+profileSyncContent()+'</div><div class="actionRow">'+(archiveCredential()?'<button class="primary" id="syncNow">立即同步</button>':'')+(profilePane==='sync'?'<button data-profile-pane="advanced">维护与恢复 ›</button>':'<button data-profile-pane="sync">'+(archiveCredential()?'连接设置':'连接服务器')+' ›</button>')+'</div></div>'
}
function pendingComparisonsMarkup(){return Object.keys(state.conflicts||{}).length?'<div class="prefBlock"><h2>待处理同步记录</h2>'+Object.entries(state.conflicts).filter(([id])=>state.queue[id]).map(([id,code])=>'<div class="row"><div>'+esc(state.queue[id]?.title||'记录')+'<small>'+ (code===409?'其他设备已修改':'记录格式需要修正')+'</small>'+(typeof comparePending==='function'?comparePending(id,code):'')+'</div>'+(code===409&&!state.queue[id]?.deleted?'<button data-copy-pending="'+esc(id)+'">另存副本</button>':'')+'<button data-discard-pending="'+esc(id)+'">放弃修改</button></div>').join('')+'</div>':''}
function paintProfileSync(){const host=$('#profileSyncSummary');if(host){const value=profileSyncContent();if(host.innerHTML!==value)host.innerHTML=value}const button=$('#syncNow');if(button)button.disabled=busy||archiveImporting||groupSaving
 const pending=$('#pendingComparisons')
 if(pending){
  const value=pendingComparisonsMarkup()
  // Keep any open comparison panel when a sync updates this section.
  if(pending.dataset.markup!==value){
   const opened=[...(pending.querySelectorAll?.('details')||[])].map(d=>d.open)
   pending.innerHTML=value;pending.dataset.markup=value
   ;[...(pending.querySelectorAll?.('details')||[])].forEach((d,i)=>{d.open=opened[i]===true})
  }
  for(const action of pending.querySelectorAll?.('button')||[])action.disabled=busy||!canWriteArchive()
 }
}
function pauseProfileViews(){
 if(tab!==3)return
 for(const id of ['#steamLinks','#librarySources','#deviceAccess','#milestoneContent']){
  const host=$(id);if(host)host.textContent='同步保护已暂停请求，请在「连接与同步」或高级设置确认档案。'
 }
 const issued=$('#issuedDevice');if(issued)issued.innerHTML=''
}
function allowSettingsLeave(){
 if(tab!==3||profilePane!=='devices')return true
 if(deviceOperation){alert('正在确认设备授权，请等待请求结束后再离开。');return false}
 return !$('#deviceToken')||confirm('尚有仅显示一次的设备连接码。确认已经妥善保存并离开？')
}
function backupPage(){
 return '<button class="backLink" data-profile-pane="home">‹ 我的</button><h1>备份与导出</h1><div class="prefBlock"><h2>个人档案备份</h2><div class="row"><div>个人游戏档案</div>'+(state.personalProfiles||[]).length+'</div><div class="row"><div>智能列表</div>'+shelfState().items.length+'</div><p>备份进度、评分、收藏、笔记、挑战与智能列表。不含账号凭据、平台授权或游玩场次。</p><button id="exportPersonal" class="primary">导出个人备份</button><label class="importButton">导入个人备份<input id="importPersonal" type="file" accept=".json,application/json"></label><p>仅新增缺失条目，保留现有档案与原文件。</p><p role="status">'+esc(bundleMessage)+'</p></div><div class="prefBlock"><h2>游玩记录与游戏库</h2><p>导出当前缓存中未删除的条目，含待上传修改；不是完整服务器备份，也不含历史事件、授权及价格采样。</p><div class="actionRow"><button id="json">JSON 档案</button><button id="csv">CSV 表格</button></div></div><div class="prefBlock"><h2>完整服务器备份</h2><p>服务器管理员使用部署端备份工具创建和检查 SQLite 副本。请勿将含私人数据的备份分享或上传到 Git。</p><button data-profile-pane="advanced">档案保护与恢复 ›</button></div>'
}
function clearSteamAttempt(){delete sessionStorage.steamAttempt;delete sessionStorage.steamDeadline;delete sessionStorage.steamAttemptArchive}
async function steamAPI(path,method='GET',scope=captureConnection()){
 return scopedJSON('/steam/'+path,{method,scope,errorMessage:'操作失败，请检查连接或游戏隐私设置',errors:{503:'服务器尚未配置 Steam 登录',401:'连接已失效，请重新连接',403:'当前连接无权限操作'}})
}
let sourceViewEpoch=0,accountViewEpoch=0,steamOperation=null,gogOperation=null
async function showLibrarySources(){
 const host=$('#librarySources'),scope=captureConnection(),epoch=++sourceViewEpoch
 if(!host||!scope.key)return
 const current=()=>connectionCurrent(scope)&&host===$('#librarySources')&&epoch===sourceViewEpoch
 try{
  const sources=await scopedJSON('/library/sources',{scope})
  if(!current())return
  if(!Array.isArray(sources))throw Error()
  host.innerHTML=sources.map(a=>{
   const pub=a.platform==='GOG'&&a.source==='gog-public'
   const method=pub?'公开游戏与时长':a.source==='heroic'?'电脑游戏库':'网页登录读取'
   const action=pub&&typeof a.profile==='string'?'<button data-gog-profile="'+esc(a.profile)+'">更新公开游戏</button>':''
   return '<div class="steamAccount"><strong>'+esc(a.platform)+' · '+esc(a.account)+'</strong><p>'+(Number.isSafeInteger(a.games)&&a.games>=0?a.games+' 个条目':'条目数未确认')+' · '+method+'<br>上次导入 '+(Number.isSafeInteger(a.synced)&&a.synced>0?esc(local(a.synced).replace('T',' ')):'未提供')+'<br>'+(pub?'公开资料 · 不需要登录':'非持续授权 · '+(a.source==='heroic'?'在电脑端更新':'在 iPhone 重新登录更新'))+'</p>'+action+'</div>'
  }).join('')||'<p>暂无其他平台导入记录。</p>'
 }catch{if(current())host.textContent='暂未确认最新导入状态，可刷新重试。'}
}
function steamAccountCard(a){
 if(!a||typeof a.uid!=='string'||!/^\d{17}$/.test(a.uid))throw Error('账号列表格式无效')
 const ready=Number.isSafeInteger(a.synced)&&a.synced>0
 let avatar=''
 try{const u=new URL(a.avatar);if(u.protocol==='https:'&&['avatars.akamai.steamstatic.com','avatars.cloudflare.steamstatic.com','avatars.steamstatic.com','cdn.akamai.steamstatic.com','cdn.cloudflare.steamstatic.com'].includes(u.host)&&!u.username&&!u.password)avatar='<img class="steamAvatar" src="'+esc(u.href)+'" alt="" referrerpolicy="no-referrer">'}catch{}
 return '<div class="steamAccount"><div class="steamIdentity">'+avatar+'<div><strong>'+esc(a.name||'Steam 账号')+'</strong><small>Steam · '+esc(a.uid.slice(-6))+'</small></div></div><p>'+(ready?(Number.isSafeInteger(a.games)&&a.games>=0?a.games+' 款游戏':'游戏数量未确认'):'游戏库暂不可读取')+' · '+(a.automatic?'每 6 小时同步':'自动同步已暂停')+(ready?'<br>上次成功 '+esc(local(a.synced).replace('T',' ')):'')+(a.failed?(ready?'<br>最近同步失败，已保留原档案':'<br>账号已连接，无需重新登录。请检查 Steam 游戏隐私。'):'')+'</p>'+
   [['refresh',a.failed?'重试同步':'立即同步'],a.automatic?['pause','暂停']:['resume','恢复'],['unlink','解绑']].map(([verb,label])=>'<button data-steam="'+esc(a.uid)+'/'+verb+'">'+label+'</button>').join(' ')+'</div>'
}
async function showAccounts(){
 showLibrarySources()
 const host=$('#steamLinks'),scope=captureConnection(),epoch=++accountViewEpoch
 if(!host||!scope.key)return
 const current=()=>connectionCurrent(scope)&&host===$('#steamLinks')&&epoch===accountViewEpoch
 try{
  let loginNote=''
  if(sessionStorage.steamAttempt){
   const attempt=sessionStorage.steamAttempt
   if(sessionStorage.steamAttemptArchive&&sessionStorage.steamAttemptArchive!==scope.archive){clearSteamAttempt();loginNote='旧登录请求属于其他档案，请重新登录。'}
   else if(Number(sessionStorage.steamDeadline||0)>0&&Date.now()>=Number(sessionStorage.steamDeadline)){clearSteamAttempt();loginNote='等待登录超时，请刷新账号列表或重新登录。'}
   else {
    try{
     const outcome=await steamAPI('status?attempt='+encodeURIComponent(attempt),'GET',scope)
     if(!current()||sessionStorage.steamAttempt!==attempt)return
     if(outcome.state==='success'){clearSteamAttempt();loginNote=outcome.games==null?'Steam 已连接 · 游戏库暂不可读取，可直接同步':'Steam 已连接 · '+Number(outcome.games)+' 款游戏';sync()}
     else if(['failed','expired'].includes(outcome.state)){clearSteamAttempt();loginNote='登录未完成，请重新登录。'}
     else loginNote='等待登录完成'
    }catch(e){
     if(!current()||sessionStorage.steamAttempt!==attempt)return
     if([401,403,404].includes(e.status)){clearSteamAttempt();loginNote='登录链接或连接已失效，请重新登录。'}
     else loginNote='登录状态暂不可读取，可重新登录。'
    }
   }
  }
  const links=await steamAPI('accounts','GET',scope)
  if(!current())return
  if(!Array.isArray(links))throw Error('账号列表格式无效')
  host.innerHTML=(loginNote?'<p role="status">'+esc(loginNote)+'</p>':'')+(links.map(steamAccountCard).join('')||'<p>暂无已连接 Steam 账号。</p>')
 }catch(e){if(current())host.textContent=e.message}
}
document.addEventListener('click',async event=>{
 const button=event.target.closest('[data-steam]')
 if(!button||!canWriteArchive()||steamOperation)return
 const path=button.dataset.steam,scope=captureConnection(),host=$('#steamLinks')
 if(path!=='start'&&!/^\d{17}\/(refresh|pause|resume|unlink)$/.test(path))return
 if(path.endsWith('/unlink')&&!confirm('停止同步此账号？已导入的游戏和记录将保留。'))return
 const operation={};steamOperation=operation;button.disabled=true
 const visible=()=>connectionCurrent(scope)&&host===$('#steamLinks')&&host!==null
 try{
  const result=await steamAPI(path,'POST',scope)
  if(!visible())return
  if(path==='start'){
   const target=new URL(result.url)
   if(target.origin!=='https://steamcommunity.com'||target.username||target.password||typeof result.attempt!=='string'||!/^[a-zA-Z0-9_-]{20,80}$/.test(result.attempt))throw Error('登录地址无效')
   sessionStorage.steamAttempt=result.attempt;sessionStorage.steamDeadline=String(Date.now()+600000);sessionStorage.steamAttemptArchive=scope.archive
   location.assign(target.href);return
  }
  await showAccounts()
  if(connectionCurrent(scope))await sync()
 }catch(e){if(visible()){alert(e.message);await showAccounts()}}
 finally{if(steamOperation===operation)steamOperation=null;button.disabled=false}
})
// Separate source operation: a GOG failure must not disable Steam or modify
// its account state. The server verifies archive history again before commit.
document.addEventListener('click',async event=>{
 const b=event.target.closest('button')
 if(!b||!(b.id==='gogImport'||b.dataset.gogProfile!==undefined)||!canWriteArchive()||gogOperation)return
 const profile=(b.id==='gogImport'?$('#gogProfile')?.value:b.dataset.gogProfile)?.trim()
 const status=$('#gogStatus'),scope=captureConnection(),pane=profilePane
 if(!status||!scope.key)return
 if(!profile){status.textContent='请输入 GOG 用户名或公开主页链接。';return}
 const operation={};gogOperation=operation;b.disabled=true
 const visible=()=>connectionCurrent(scope)&&tab===3&&profilePane===pane
 status.textContent='正在读取完整公开游戏库…'
 try{
  const receipt=await scopedJSON('/gog/public/import',{method:'POST',body:{profile},scope,timeoutMS:110000,
   errorMessage:'公开游戏库暂不可读取，原记录保留。请检查 GOG 隐私和网络。',
   errors:{400:'用户名或主页链接无效',409:'玩家或账号归属不符，已保留原记录',429:'正在读取另一个 GOG 账号，稍后重试',502:'公开游戏库未完整返回，原记录保留',404:'请更新个人服务器至支持公开 GOG 的版本'}})
  if(!Number.isSafeInteger(receipt.games)||receipt.games<1||!Number.isSafeInteger(receipt.withMinutes)||receipt.withMinutes<0||receipt.withMinutes>receipt.games)throw Error('未确认读取结果，可重新检查')
  if(connectionCurrent(scope))await sync()
  if(visible()){
   await showLibrarySources()
   const label=$('#gogStatus')
   if(label)label.textContent='已同步 '+receipt.games+' 款，'+receipt.withMinutes+' 款提供时长。'
  }
 }catch(e){if(visible()){const label=$('#gogStatus');if(label)label.textContent=e.message}}
 finally{if(gogOperation===operation)gogOperation=null;b.disabled=false}
})
async function deviceAPI(path,body,scope=captureConnection()){
 return scopedJSON('/devices'+path,{method:body===undefined?'GET':'POST',body,scope,errorMessage:'暂时无法管理设备授权',errors:{403:'仅档案所有者可以管理设备授权',401:'连接已失效，请重新连接'}})
}
let deviceViewEpoch=0,deviceOperation=null
async function showDevices(){
 const host=$('#deviceAccess'),scope=captureConnection(),epoch=++deviceViewEpoch
 if(!host||!scope.key)return
 const current=()=>connectionCurrent(scope)&&host===$('#deviceAccess')&&epoch===deviceViewEpoch
 try{
  const role=await deviceAPI('/me',undefined,scope)
  if(!current())return
  if(typeof role?.owner!=='boolean')throw Error('无法确认当前设备权限')
  if(!role.owner){host.textContent='当前为独立授权设备。请在档案所有者设备管理授权。';return}
  const devices=await deviceAPI('',undefined,scope)
  if(!current())return
  if(!Array.isArray(devices))throw Error('设备列表格式无效')
  host.innerHTML='<label>新设备名称<input id="deviceName" maxlength="80" autocomplete="off"></label><button id="issueDevice">生成新设备连接码</button><p>新设备使用相同服务器地址及连接码，不必共享所有者密钥。</p><h3>已授权设备</h3>'+devices.map(d=>'<div class="row"><div>'+esc(d.name)+'<small>'+(d.revoked?'已撤销':d.seen?'最近连接 '+esc(local(d.seen).replace('T',' ')):'从未连接')+'</small></div>'+(d.revoked?'':'<button data-device-revoke="'+esc(d.id)+'">撤销</button>')+'</div>').join('')+(devices.length?'':'<p>暂无独立设备授权。</p>')
 }catch(e){if(current())host.textContent=e.message}
}
document.addEventListener('click',async e=>{
 const b=e.target.closest('button')
 if(!b||!canWriteArchive())return
 if(b.id==='refreshAccounts'){showAccounts();return}
 if(b.id==='loadDevices'){if(!deviceOperation)showDevices();return}
 if(b.id==='copyDevice'){
  const input=$('#deviceToken'),scope=captureConnection()
  if(!input)return
  try{await navigator.clipboard.writeText(input.value);if(connectionCurrent(scope)&&input===$('#deviceToken'))b.textContent='已复制'}catch{if(input===$('#deviceToken'))input.select()}
  return
 }
 if(b.id==='hideDeviceToken'){const host=$('#issuedDevice');if(host)host.innerHTML='';return}
 const issuing=b.id==='issueDevice',revoking=b.dataset.deviceRevoke
 if(!(issuing||revoking)||deviceOperation)return
 const scope=captureConnection(),host=$('#deviceAccess'),issued=$('#issuedDevice')
 if(!host)return
 const current=()=>connectionCurrent(scope)&&host===$('#deviceAccess')&&issued===$('#issuedDevice')
 let name
 if(issuing){
  name=$('#deviceName')?.value.trim()
  if(!name||name.length>80){alert('请输入 1–80 字的设备名称。');return}
  if($('#deviceToken')&&!confirm('现有连接码仅显示一次。确认已妥善保存，并生成新的连接码？'))return
 }else{
  if(!/^[a-f0-9]{32}$/.test(revoking)||!confirm('撤销这台设备的后续同步权限？'))return
 }
 const operation={};deviceOperation=operation;b.disabled=true
 try{
  const result=await deviceAPI(issuing?'/issue':'/revoke',issuing?{name}:{id:revoking},scope)
  if(!current())return
  if(issuing){
   if(typeof result?.token!=='string'||!/^pld_[A-Za-z0-9_-]{43}$/.test(result.token)||!issued)throw Error('无法确认新连接码，请先刷新并检查授权列表，避免重复生成。')
   issued.innerHTML='<div class="prefBlock"><p>连接码仅显示一次，请复制后妥善保存。离开此页后不会再次显示。</p><input readonly aria-label="新设备连接码" id="deviceToken" value="'+esc(result.token)+'"><div class="actionRow"><button id="copyDevice">复制</button><button id="hideDeviceToken">已保存，隐藏</button></div></div>'
  }
  await showDevices()
 }catch(e){if(current())alert(issuing?'无法确认设备连接码。请先刷新授权列表，必要时撤销未保存连接码的设备再重试。':e.message)}
 finally{if(deviceOperation===operation)deviceOperation=null;b.disabled=false}
})

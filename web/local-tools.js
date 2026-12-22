// API 1 files are data. No author code, remote resources or archive writes.
const toolLabels=new Map([['week.minutes','七天总分钟数'],['week.activeDays','七天活跃天数'],['library.backlog','待玩游戏数量']])
let toolPreview=null,toolSelection='',toolView=null,toolRead=0
const suspendedTools=new Set()
function clearToolView(){
 cancelToolRequest()
 toolRead++
 toolPreview=null
 toolSelection=''
 toolView=null
}
function toolKey(){return 'playlogInstalled:'+(activeArchive||'local')}
function toolSlot(id){return 'local.'+id}
function toolScopes(app){return app.cards.map(c=>c.metric).sort()}
function toolPermissions(app){return toolScopes(app).map(k=>toolLabels.get(k)).join('、')}
function validateTool(raw){
 const app=PlayLogLab.parse(raw)
 if(app.id.startsWith('builtin.'))throw Error('builtin 为内置工具保留，请更换 ID。')
 if(app.cards.some(c=>!toolLabels.has(c.metric)))throw Error('当前版本不支持此指标。')
 return app
}
function readTools(){
 const key=toolKey()
 try{
  if(archiveMismatch||historyMismatch||(archiveCredential()&&!activeArchive))throw Error()
  const raw=localStorage[key]
  if(raw===undefined)return {key,entries:[]}
  const {schema,entries}=JSON.parse(raw)
  if(schema!==1||!Array.isArray(entries))throw Error()
  const ids=new Set()
  for(const row of entries){
   const app=validateTool(JSON.stringify(row.app))
   if(ids.has(app.id)||typeof row.enabled!=='boolean'||
      (row.grant!==null&&row.grant!==toolScopes(app).join('+')))throw Error()
   ids.add(app.id)
  }
  return {key,raw,entries}
 }catch{return {key,error:true,entries:[]}}
}
function toolsCurrent(db){
 return canWriteArchive()&&!archiveReadFailure&&!archiveMismatch&&!historyMismatch&&!db.error&&
  db.key===toolKey()&&localStorage[db.key]===db.raw
}
function writeTools(db){
 if(!toolsCurrent(db))throw Error()
 localStorage[db.key]=JSON.stringify({schema:1,entries:db.entries})
}
function toolReady(row){
 return row.enabled&&row.grant!==null&&!suspendedTools.has(toolKey()+':'+row.app.id)
}
function toolButton(op,label,id=''){
 return '<button type="button" data-tool="'+op+'" data-tool-id="'+id+'">'+esc(label)+'</button>'
}
function toolValues(app,values){
 return '<div class="miniStats">'+PlayLogLab.view(app,values).map(c=>
  '<div><small>'+esc(c.label)+'</small><strong>'+esc(c.text)+'</strong></div>').join('')+'</div>'
}
function toolPanel(row,summary,home,backlog){
 if(!toolReady(row))return ''
 try{
  const metrics=toolScopes(row.app)
  const all=metrics.some(k=>k.startsWith('week.'))?miniMetrics(summary):{}
  if(metrics.includes('library.backlog'))all['library.backlog']=(backlog||backlogCount)()
  const values=Object.fromEntries(toolScopes(row.app).map(k=>[k,all[k]]))
  return '<div class="prefBlock miniWeek">'+(home?toolButton('open',row.app.name+' ›',row.app.id):'')+
   toolValues(row.app,values)+'<small>本地 · '+row.app.id+' · '+toolPermissions(row.app)+'</small></div>'
 }catch{return '<p role="status">本地小程序暂不可用。</p>'}
}
function starterTool(){
 return {api:1,id:'mygames.weekend',name:'七天足迹',version:1,cards:[
  {label:'近七天活跃',metric:'week.activeDays'},
  {label:'近七天时长',metric:'week.minutes'}
 ]}
}
function toolImportPanel(){
 return '<div class="prefBlock toolImport"><h2>导入小程序</h2><p>选择 API 1 JSON 文件，最多 8192 字节。预览使用示例数据，文件不会上传。</p>'+
  '<label>公开 GitHub 文件链接<input id="toolURL" type="url" placeholder="https://github.com/…/blob/main/tool.json" autocomplete="off" spellcheck="false"></label>'+
  toolButton('github','从链接预览')+'<p>仅在点击后直接访问 GitHub。私有仓库请下载 JSON 后选择文件，勿粘贴令牌。</p>'+
  '<label>选择清单<input id="toolFile" type="file" accept=".json,application/json"></label>'+toolButton('sample','下载示例 JSON')+'</div>'
}
function toolPreviewPanel(preview){
 const {app,old,file,github}=preview
 const before=old?'<p>当前版本 '+esc(old.name)+' v'+old.version+' · '+toolPermissions(old)+'</p>':''
 const extra=old?toolScopes(app).filter(k=>!toolScopes(old).includes(k)):[]
 return '<div class="prefBlock toolImport"><h2>'+esc(app.name)+' · v'+app.version+'</h2>'+
  '<small>'+(github?'GitHub · ':'本机文件 ')+esc(file)+' · '+app.id+'</small><p>相同 ID 不能证明是同一作者，请核对来源。</p>'+
  before+'<p>申请读取 '+toolPermissions(app)+'</p>'+
  (extra.length?'<p role="alert">新增 '+extra.map(k=>toolLabels.get(k)).join('、')+'，更新后需重新授权。</p>':
   old?'<p>只保留已有授权范围内的权限。</p>':'<p>安装后默认关闭，启用后需另行授权。</p>')+
  '<h3>示例预览</h3>'+toolValues(app,{'week.minutes':285,'week.activeDays':4,'library.backlog':12})+
  '<div class="homeActions">'+toolButton('install',old?'确认更新':'确认安装')+toolButton('cancel','取消')+'</div></div>'
}
function localToolsPage(list,layout){
 const db=readTools()
 toolView={...db,layout}
 if(db.error)return '<p role="alert">档案或小程序设置不可用，已暂停本地工具。原数据未修改。</p>'
 if(toolPreview){
  if(toolPreview.db.key===db.key&&toolPreview.db.raw===db.raw)return toolPreviewPanel(toolPreview)
  toolPreview=null
  return '<p role="alert">设置已变化，请重新选择文件。</p>'+toolImportPanel()
 }
 const row=db.entries.find(x=>x.app.id===toolSelection)
 if(!row)return toolImportPanel()+'<h2>已安装 · '+db.entries.length+'</h2>'+
  (db.entries.map(r=>'<div class="prefBlock">'+toolButton('open',r.app.name+' ›',r.app.id)+
   '<small>'+r.app.id+' · v'+r.app.version+' · '+(!r.enabled?'已停用':toolReady(r)?'可用':'已暂停')+'</small></div>').join('')||'<p>尚未安装本地小程序。</p>')
 const {app,enabled,grant}=row
 const pin=layout.items.find(x=>x.id===toolSlot(app.id))
 const suspended=suspendedTools.has(db.key+':'+app.id)
 return '<div class="prefBlock toolImport">'+toolButton('list','‹ 已安装')+'<h2>'+esc(app.name)+'</h2>'+
  '<small>本地 · '+app.id+' · v'+app.version+'</small><p>'+ (enabled?'已启用':'已停用')+' · '+(grant?'已授权':'未授权')+
  ' · '+(layout.error?'布局不可用':!pin?'未固定':pin.visible?'已固定':'已隐藏')+'</p>'+
  (suspended?'<p role="alert">保存失败，本页暂停读取。请重试，刷新可能恢复原授权。</p>':'')+
  '<p>仅读取 '+toolPermissions(app)+'。停用保留授权和首页位置。</p><div class="homeActions">'+
  toolButton(enabled?'disable':'enable',enabled?'停用':'启用')+
  (grant?toolButton('revoke','撤销授权'):enabled?toolButton('grant','允许读取'):'')+
  (toolReady(row)&&!layout.error?toolButton('pin',!pin?'固定到首页':pin.visible?'查看首页卡片':'在首页显示'):'')+
  toolButton('remove','卸载')+'</div></div>'+toolPanel(row,()=>todaySummary(list),false)+toolImportPanel()
}
// Accept public repository file URLs only. Never reuse archiveFetch or its headers.
function githubManifestURL(input){
 const bad=()=>{throw Error('请粘贴公开 GitHub 的 JSON 文件页或 Raw 链接，不含令牌或其他参数。')}
 const value=input.trim()
 if(!/^https:\/\/(github\.com|raw\.githubusercontent\.com)\//i.test(value)||/[\\\x00-\x1f#]/.test(value))bad()
 const url=new URL(value)
 if(url.search&&!['?raw=1','?raw=true'].includes(url.search))bad()
 const parts=url.pathname.slice(1).split('/').map(decodeURIComponent)
 if(parts.some(p=>!p||p==='.'||p==='..'||/[\/\\\x00-\x1f\x7f]/.test(p)))bad()
 if(url.hostname==='github.com'){
  if(!['blob','raw'].includes(parts[2]))bad()
  parts.splice(2,1)
 }
 if(parts.length<4||!parts.slice(0,2).every(p=>/^[a-zA-Z0-9_.-]+$/.test(p))||!parts.at(-1).toLowerCase().endsWith('.json'))bad()
 return 'https://raw.githubusercontent.com/'+parts.map(encodeURIComponent).join('/')
}
async function fetchToolBytes(url,signal){
 const response=await fetch(url,{signal,credentials:'omit',referrerPolicy:'no-referrer',redirect:'error',cache:'no-store'})
 if(!response.ok||response.redirected||!response.body)throw Error('无法读取公开文件，请检查仓库、分支和文件路径。')
 const reader=response.body.getReader(),bytes=new Uint8Array(8192)
 let count=0
 try{
  while(true){
   const {done,value}=await reader.read()
   if(done)return bytes.subarray(0,count)
   if(count+value.length>bytes.length)throw Error('清单上限为 8192 字节。')
   bytes.set(value,count);count+=value.length
  }
 }finally{reader.cancel().catch(()=>{})}
}
let toolRequest=null
function cancelToolRequest(){
 toolRequest?.abort()
 toolRequest=null
}
function previewGitHub(){
 const input=$('#toolURL')
 if(!input)return
 try{
  const url=githubManifestURL(input.value)
  return previewTool({name:decodeURI(url),github:true,arrayBuffer:async()=>{
   const controller=new AbortController()
   toolRequest=controller
   const timer=setTimeout(()=>controller.abort(),12000)
   const button=$('[data-tool="github"]')
   input.readOnly=true
   if(button){button.disabled=true;button.textContent='正在读取…'}
   try{return await fetchToolBytes(url,controller.signal)}
   catch(e){
    if(e.name==='AbortError'||e.name==='TypeError')throw Error('网络不可用或读取超时。请重试，或改用本地文件。')
    throw e
   }finally{
    input.readOnly=false
    clearTimeout(timer)
    if(button){button.disabled=false;button.textContent='从链接预览'}
    if(toolRequest===controller)toolRequest=null
   }
  }})
 }catch(e){alert(e.message)}
}
async function previewTool(file){
 if(!file||tab!==3||profilePane!=='tools'||!canWriteArchive())return
 cancelToolRequest()
 const db=readTools(),epoch=++toolRead
 const current=()=>epoch===toolRead&&tab===3&&profilePane==='tools'&&db.key===toolKey()
 try{
  if(db.error)throw Error('暂时无法读取工具列表。')
  if(file.size>8192)throw Error('清单上限为 8192 字节。')
  const raw=new TextDecoder('utf-8',{fatal:true}).decode(await file.arrayBuffer())
  if(!current())return
  if(!toolsCurrent(db))throw Error('设置已变化，请重新选择文件。')
  const app=validateTool(raw)
  const old=db.entries.find(x=>x.app.id===app.id)?.app
  if(old&&app.version<=old.version)throw Error(app.version===old.version?'此版本已安装。':'不支持降级，请提高版本号。')
  toolPreview={app,old,db,file:file.name,github:file.github}
  draw();$('[data-tool="install"]')?.focus()
 }catch(e){if(current())alert('无法预览。'+e.message)}
}
function handleTool(op,id){
 if(!canWriteArchive()||archiveReadFailure)return
 if(op==='open'&&(tab===0&&!homeDraft||tab===3&&profilePane==='tools')){
  const row=readTools().entries.find(x=>x.app.id===id)
  if(!row||(tab===0&&!toolReady(row)))return
  clearToolView();toolSelection=id;tab=3;profilePane='tools';draw();scrollTo(0,0);return
 }
 if(tab!==3||profilePane!=='tools'||!toolView)return
 if(op==='github')return previewGitHub()
 if(op==='sample'){download(JSON.stringify(starterTool(),null,2),'mygames.weekend.json');return}
 if(op==='cancel'||op==='list'){clearToolView();draw();return}
 const db=readTools()
 if(db.error||db.key!==toolView.key||db.raw!==toolView.raw){clearToolView();draw();alert('设置已变化，请重试。');return}
 const row=db.entries.find(x=>x.app.id===toolSelection)
 const stamp=db.key+':'+toolSelection
 try{
  if(op==='install'&&toolPreview){
   const {app,db:base}=toolPreview
   if(!toolsCurrent(base))throw Error()
   const existing=db.entries.find(x=>x.app.id===app.id)
   if(existing){
    if(app.version<=existing.app.version)throw Error()
    const prior=toolScopes(existing.app)
    existing.grant=existing.grant&&toolScopes(app).every(k=>prior.includes(k))?toolScopes(app).join('+'):null
    existing.app=app
   }else db.entries.push({app,enabled:false,grant:null})
   writeTools(db)
   clearToolView();toolSelection=app.id;scrollTo(0,0)
  }else if(row&&!toolPreview){
   const slot=toolSlot(row.app.id)
   if(op==='pin'&&toolReady(row)){
    if(!pinToolSlot(slot,toolView.layout))return
    $('[data-tool-id="'+row.app.id+'"]')?.focus()
    return
   }
   if(op==='remove'){
    const layout=readHome()
    if(layout.error||layout.raw!==toolView.layout.raw){draw();alert('请先检查首页布局。');return}
    const pin=layout.items.find(x=>x.id===slot)
    if(!confirm('卸载「'+row.app.name+'」并清除本档案中的授权和设置？'+(pin?'将同时移除首页'+(pin.visible?'卡片。':'隐藏卡片。'):'未固定到首页。')+'游玩记录不变。'))return
    if(!toolsCurrent(db))throw Error()
    db.entries=db.entries.filter(x=>x!==row)
    if(pin){
     layout.items=layout.items.filter(x=>x!==pin)
     saveHomeLayout(layout)
    }
    try{writeTools(db)}catch(e){
     if(pin&&localStorage[layout.key]===homeBytes(layout))localStorage[layout.key]=layout.raw
     throw e
    }
    clearToolView()
   }else{
    if(op==='enable')row.enabled=true
    else if(op==='disable')row.enabled=false
    else if(op==='grant'&&row.enabled)row.grant=toolScopes(row.app).join('+')
    else if(op==='revoke')row.grant=null
    else return
    writeTools(db)
   }
   suspendedTools.delete(stamp)
  }
 }catch{
  if(op==='revoke'||op==='disable'){suspendedTools.add(stamp);draw()}
  alert('未能保存，请检查空间和首页布局后重试。')
 }
 draw()
}

// Trusted built-ins only. The renderer receives two numbers, never session rows.
const weekTool=Object.freeze({id:'builtin.myWeek',name:'我的七天',scope:'week.minutes+week.activeDays@1'})
const miniPaused=new Set()
let miniView=null
function miniKey(){return 'playlogTool:'+weekTool.id+':'+(activeArchive||'local')}
function readMini(){
 const key=miniKey()
 const closed={key,enabled:false,granted:false,ready:false}
 let raw
 try{
  if(archiveMismatch||historyMismatch||(archiveCredential()&&!activeArchive))return {...closed,error:'档案连接待确认，已暂停读取。'}
  raw=localStorage[key]
  if(raw===undefined)return closed
  const value=JSON.parse(raw)
  if(value?.schema!==1||typeof value.enabled!=='boolean'||![null,weekTool.scope].includes(value.grant))
   return {...closed,error:'设置格式不兼容，已暂停读取。'}
  const granted=value.grant===weekTool.scope
  return {key,raw,enabled:value.enabled,granted,ready:value.enabled&&granted&&!miniPaused.has(key)}
 }catch{return {...closed,error:'无法读取小程序设置，已暂停读取。'}}
}
function miniMetrics(summary){
 const {seconds,active}=summary()
 if(!Number.isFinite(seconds)||seconds<0||!Number.isInteger(active)||active<0||active>7)throw Error()
 return {'week.minutes':Math.floor(seconds/60),'week.activeDays':active}
}
function renderMini(values){
 const days=values['week.activeDays']
 return '<div class="miniStats"><div><small>近七天游玩</small><strong>'+values['week.minutes']+' 分钟</strong></div>'+
  '<div><small>活跃日</small><strong>'+days+' / 7 天</strong></div></div>'+
  '<progress aria-label="七天中有游玩的天数" max="7" value="'+days+'"></progress>'+
  (days?'':'<p>近七天暂无游玩记录。</p>')
}
function miniPanel(summary,home=false){
 if(!readMini().ready)return ''
 try{
  return '<div class="prefBlock miniWeek">'+(home?'<button data-mini="open">我的七天 ›</button>':'')+
   renderMini(miniMetrics(summary))+'<small>含今天的七个本地自然日 · 重叠时段只计一次</small></div>'
 }catch{return '<p role="status">我的七天暂不可用，请稍后重试。</p>'}
}
function miniPage(list){
 const pref=readMini(),layout=readHome()
 const item=layout.items.find(x=>x.id===weekTool.id)
 const status=[pref.enabled?'已启用':'未启用',pref.granted?'已授权':'未授权',
  layout.error?'布局不可用':!item?'未固定':item.visible?'已固定':'已隐藏'].join(' · ')
 const btn=(op,text)=>'<button data-mini="'+op+'">'+text+'</button>'
 const warning=pref.error|| (miniPaused.has(pref.key)?'保存失败，本页已暂停统计。请重试，重新加载可能恢复原设置。':'')
 if(profilePane==='tools')return '<button class="backLink" data-profile-pane="home">‹ 我的</button><h1>小程序</h1>'+
  '<p>启用、授权和首页位置仅保存在此浏览器的当前档案。</p>'+
  '<div class="prefBlock menuGroup profileMenu"><button data-profile-pane="myWeek"><div><strong>我的七天</strong><small>内置 · '+status+'</small></div>›</button></div>'+
  (typeof localToolsPage==='function'?localToolsPage(list,layout):'')
 miniView={...pref,layout}
 const actions=btn(pref.enabled?'disable':'enable',pref.enabled?'停用':'启用')+
  (pref.granted?btn('revoke','撤销授权'):pref.enabled?btn('grant','允许读取七天汇总'):'')+
  (pref.ready&&!layout.error?btn('pin',item?.visible?'查看首页卡片':item?'在首页显示':'固定到首页'):'')
 return '<button class="backLink" data-profile-pane="tools">‹ 小程序</button><h1>我的七天</h1>'+
  '<p>'+status+'</p>'+(warning?'<p role="alert">'+warning+'</p>':'')+
  miniPanel(()=>todaySummary(list))+
  '<div class="prefBlock"><h2>只读权限</h2><p>仅提供近七天的总分钟数和活跃天数。不提供游戏名、账号、笔记或单次记录。</p>'+
  '<p>停用保留授权和首页位置。撤销授权后需再次允许才能查看。</p>'+
  (pref.error?'':'<div class="homeActions">'+actions+'</div>')+
  (layout.error?'<p>请先在「今天」检查布局设置。</p>':'')+'</div>'
}
function handleMini(op){
 if(op==='open'&&tab===0&&!homeDraft&&readMini().ready){
  tab=3;profilePane='myWeek';draw();scrollTo(0,0);return
 }
 if(tab!==3||profilePane!=='myWeek'||!miniView)return
 const pref=readMini()
 if(pref.error||pref.key!==miniView.key||pref.raw!==miniView.raw){
  draw();alert('设置已变更，请重新确认。');return
 }
 if(op==='pin'&&pref.ready){
  if(!pinToolSlot(weekTool.id,miniView.layout))return
  $('[data-mini="open"]')?.focus()
  return
 }
 let {enabled,granted}=pref
 if(op==='enable')enabled=true
 else if(op==='disable')enabled=false
 else if(op==='grant'&&enabled)granted=true
 else if(op==='revoke')granted=false
 else return
 try{
  localStorage[pref.key]=JSON.stringify({schema:1,enabled,grant:granted?weekTool.scope:null})
  miniPaused.delete(pref.key)
 }catch{miniPaused.add(pref.key)}
 draw()
}

function pinToolSlot(slot,previous){
  const layout=readHome()
  if(layout.error||layout.raw!==previous.raw){draw();alert('首页布局已变更，请重新确认。');return}
  const item=layout.items.find(x=>x.id===slot)
  if(!item&&layout.items.length>=128){alert('首页已满，请先移除一个组件。');return}
  if(!item?.visible){
   if(item)item.visible=true
   else layout.items.push({id:slot,visible:true,size:'wide'})
   try{saveHomeLayout(layout)}catch{draw();alert('未能固定，请检查首页布局和存储空间。');return}
  }
  tab=0;profilePane='';draw()
  return true
}

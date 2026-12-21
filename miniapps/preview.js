'use strict'
const byId=id=>document.getElementById(id)
const lab=PlayLogLab
const source=byId('source')
source.value=JSON.stringify({api:1,id:'demo.week',name:'我的七天',version:1,cards:[
  {label:'近七天游玩',metric:'week.minutes'},{label:'活跃日',metric:'week.activeDays'}]},null,2)
let custom=lab.parse(source.value)
const backlog=lab.parse(JSON.stringify({api:1,id:'demo.backlog',name:'待玩清单',version:1,
  cards:[{label:'已标为待玩',metric:'library.backlog'}]}))
const defaults=()=>[{id:'custom',visible:true},{id:'backlog',visible:true}]
let layout=defaults()
const samples={normal:{'week.minutes':285,'week.activeDays':4,'library.backlog':12},
  zero:{'week.minutes':0,'week.activeDays':0,'library.backlog':0},missing:{}}
function add(parent,tag,text,cls){
  const node=document.createElement(tag)
  node.textContent=text
  if(cls)node.className=cls
  parent.append(node)
  return node
}
function render(){
  const list=byId('list'),preview=byId('preview')
  list.replaceChildren();preview.replaceChildren()
  const apps={custom,backlog}
  for(const {id,visible} of layout){
    if(!visible)continue
    const card=add(preview,'article','')
    add(card,'h3',apps[id].name)
    const stats=add(card,'div','','tools')
    for(const item of lab.view(apps[id],samples[byId('sample').value])){
      const stat=add(stats,'div','','stat')
      add(stat,'small',item.label);add(stat,'strong',item.text)
    }
  }
  if(!preview.childElementCount)add(preview,'p','当前没有显示的组件，可在下方添加或显示。')
  for(const id of [...layout.map(r=>r.id),...Object.keys(apps).filter(k=>!layout.some(r=>r.id===k))]){
    const index=layout.findIndex(r=>r.id===id)
    const panel=add(list,'article','')
    add(panel,'h3',apps[id].name+(id==='custom'?' · 自定义':' · 内置'))
    const tools=add(panel,'div','','tools')
    function control(label,action,disabled=false){
      const button=add(tools,'button',label)
      button.disabled=disabled
      button.id=id+'-'+action
      button.setAttribute('aria-label',label+' '+apps[id].name)
      button.onclick=()=>{
        layout=lab.edit(layout,id,action)
        render()
        const target=byId(button.id)
        const fallback=byId(id+'-toggle')||byId(id+'-add')
        if(target&&!target.disabled)target.focus()
        else fallback.focus()
      }
    }
    if(index===-1)control('添加','add')
    else{
      control(layout[index].visible?'隐藏':'显示','toggle')
      control('上移','up',index===0);control('下移','down',index===layout.length-1)
      control('移除','remove')
    }
  }
}
function status(value){byId('status').textContent=value}
function apply(){
  try{
    const app=lab.parse(source.value)
    custom=app
    render()
    status('校验通过 · '+app.id+(layout.some(r=>r.id==='custom'&&r.visible)?'':' · 请添加或显示自定义组件'))
    return app
  }catch(e){status('未应用 · '+e.message)}
}
byId('file').onchange=async event=>{
  const file=event.target.files[0]
  if(!file)return
  if(file.size>8192)return status('文件超过 8192 字节')
  try{source.value=await file.text();apply()}catch{status('读取失败')}
}
byId('sample').onchange=render
byId('apply').onclick=apply
byId('reset').onclick=()=>{layout=defaults();render();status('已恢复布局，保留编辑内容')}
byId('save').onclick=()=>{
  const app=apply()
  if(!app)return
  const a=document.createElement('a')
  a.href=URL.createObjectURL(new Blob([JSON.stringify(app,null,2)],{type:'application/json'}))
  a.download=app.id+'.json';a.click()
  setTimeout(()=>URL.revokeObjectURL(a.href),1000)
}
render()

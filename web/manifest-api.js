// The lab accepts JSON only. Author files never supply executable code.
'use strict'
const PlayLogLab = (() => {
  const metrics = new Map([
    ['week.minutes', '分钟'],
    ['week.activeDays', '天'],
    ['library.backlog', '款']
  ])
  function requireField(condition, message) {
    if (!condition) throw Error(message)
  }
  function shape(obj, fields, path) {
    requireField(obj && typeof obj === 'object' && !Array.isArray(obj), path+' 应为对象')
    for (const k of fields) requireField(Object.hasOwn(obj,k), path+' 缺少 '+k)
    for (const k of Object.keys(obj)) requireField(fields.includes(k), path+' 不支持 '+k)
  }
  function label(s,path) {
    requireField(typeof s==='string' && s.trim()===s && s.length>0 && [...s].length<=24 &&
      !/[<>\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]/u.test(s),path+' 需要 1–24 个纯文本字符')
  }
  function parse(raw) {
    requireField(typeof raw==='string' && new TextEncoder().encode(raw).length<=8192,'清单上限为 8192 字节')
    const app=JSON.parse(raw)
    shape(app,['api','id','name','version','cards'],'清单')
    requireField(app.api===1,'仅支持 api 1')
    requireField(typeof app.id==='string' && /^[a-z][a-z0-9-]{0,23}\.[a-z][a-z0-9-]{0,23}$/.test(app.id),'id 格式应为 author.name')
    requireField(Number.isSafeInteger(app.version) && app.version>0,'version 应为正整数')
    label(app.name,'name')
    requireField(Array.isArray(app.cards) && app.cards.length>=1 && app.cards.length<=3,'需要 1–3 张卡片')
    const used=new Set()
    for (const [i,c] of app.cards.entries()) {
      const path='cards['+i+']'
      shape(c,['label','metric'],path)
      label(c.label,path+'.label')
      requireField(metrics.has(c.metric),path+'.metric 未知指标')
      requireField(!used.has(c.metric),path+' 指标重复')
      used.add(c.metric)
    }
    return app
  }
  function view(app,snapshot) {
    return app.cards.map(({label,metric})=>{
      const value=snapshot[metric]
      const valid=Number.isSafeInteger(value)&&value>=0&&(metric!=='week.activeDays'||value<=7)
      return {label,text:valid?value+' '+metrics.get(metric):'暂无数据'}
    })
  }
  // Rows are user choices only. Built-in actions are outside this collection.
  function edit(rows,id,action) {
    const next=rows.map(r=>({...r}))
    const i=next.findIndex(r=>r.id===id)
    if(action==='add' && i===-1)next.push({id,visible:true})
    if(i!==-1){
      if(action==='toggle')next[i].visible=!next[i].visible
      if(action==='remove')next.splice(i,1)
      if(action==='up' && i>0)next.splice(i-1,0,...next.splice(i,1))
      if(action==='down' && i<next.length-1)next.splice(i+1,0,...next.splice(i,1))
    }
    return next
  }
  return {parse,view,edit}
})()
if(typeof module!=='undefined')module.exports=PlayLogLab

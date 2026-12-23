'use strict'
const assert=require('node:assert/strict')
const fs=require('node:fs')
const vm=require('node:vm')
const {spawnSync}=require('node:child_process')
const {parse,view,edit}=require('../../miniapps/core.js')
const read=name=>fs.readFileSync('miniapps/'+name,'utf8')
const app=parse(read('examples/week.json'))
const other=parse(read('examples/backlog.json'))
assert.equal(view(other,{'library.backlog':0})[0].text,'0 款')
assert.equal(view(app,{'week.activeDays':8})[1].text,'暂无数据')
assert.equal(view(app,{'week.minutes':-5})[0].text,'暂无数据')
for(const patch of [{api:2},{version:0},{name:'<b>text</b>'},{id:'bad'},{script:'x'},{cards:[]},
  {cards:[{metric:'private.notes',label:'私密'}]},{cards:[app.cards[0],app.cards[0]]},
  {cards:[{...app.cards[0],html:'x'}]}])assert.throws(()=>parse(JSON.stringify({...app,...patch})))
assert.throws(()=>parse(' '.repeat(8193)))
assert.throws(()=>parse('null'))
assert.throws(()=>parse('{'))
const rows=edit(edit([],app.id,'add'),other.id,'add')
assert.deepEqual(edit(rows,app.id,'add'),rows)
assert.deepEqual(edit(rows,app.id,'up'),rows)
assert.equal(edit(rows,app.id,'down')[1].id,app.id)
assert.equal(edit(rows,other.id,'up')[0].id,other.id)
assert.equal(edit(rows,app.id,'toggle')[0].visible,false)
assert.equal(rows[0].visible,true)
assert.deepEqual(edit(rows,app.id,'remove'),[rows[1]])
const file='miniapps/examples/week.json'
assert.equal(spawnSync(process.execPath,['miniapps/check.js',file,file]).status,1)
// Minimal DOM fixture checks live event wiring, independently of native rendering.
class Element{
  constructor(){this.children=[]}
  append(node){this.children.push(node)}
  setAttribute(){}
  replaceChildren(){this.children=[]}
  get childElementCount(){return this.children.length}
  focus(){}
  find(id){return this.id===id?this:this.children.map(c=>c.find(id)).find(Boolean)}
}
const root=new Element()
for(const [,id] of read('index.html').matchAll(/ id="(\w+)"/g)){
  const element=new Element();element.id=id;root.append(element)
}
const get=id=>root.find(id)
get('sample').value='normal'
const context=vm.createContext({document:{getElementById:get,createElement:()=>new Element()},TextEncoder})
for(const name of ['core.js','preview.js'])vm.runInContext(read(name),context)
const title=()=>get('preview').children[0].children[0].textContent
assert.equal(title(),app.name)
get('custom-down').onclick();assert.equal(title(),other.name)
get('backlog-toggle').onclick();assert.equal(title(),app.name)
get('custom-remove').onclick();assert.equal(get('preview').children[0].textContent.includes('没有显示'),true)
get('custom-add').onclick();assert.equal(title(),app.name)
get('reset').onclick();assert.equal(get('preview').children.length,2)
get('source').value='{';get('apply').onclick();assert.equal(title(),app.name)
assert.match(get('status').textContent,/未应用/)
get('source').value=JSON.stringify({...app,name:'自定义示例'});get('apply').onclick()
assert.equal(title(),'自定义示例')
get('sample').value='missing';get('sample').onchange()
assert.equal(get('preview').children[0].children[1].children[0].children[1].textContent,'暂无数据')
console.log('PASS: miniapp manifests, CLI duplicates, visibility, ordering and preview fixture')

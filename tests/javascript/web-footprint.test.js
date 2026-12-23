// Footprint filtering, period, navigation and immutability fixture (no browser).
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const main={innerHTML:''},nav={},fields={'#editor':{}},handlers={}
const env=vm.createContext({
 document:{querySelector:s=>s==='main'?main:s==='nav'?nav:s==='#sync'?{}:fields[s]||null,querySelectorAll:()=>[],addEventListener(){}},
 localStorage:{},sessionStorage:{},navigator:{},window:{addEventListener(){}},setInterval(){},scrollTo(){},alert:m=>{throw Error(m)},confirm:()=>true,console
})
const run=s=>vm.runInContext(s,env)
run("function playlogIcon(){return ''}")
for(const f of ['identity','stats','core','sync','personal','profile','pages','app'])run(fs.readFileSync('web/'+f+'.js','utf8'))
const click=(id='',dataset={})=>env.document.onclick({target:{closest:()=>({id,dataset,hasAttribute:()=>false})}})
const day=new Date(2024,2,1)/1000
const entry=(id,title,platform,device,start,end,extra={})=>({id,title,platform,device,start,end,rev:0,...extra})
env.fixture=Object.fromEntries([
 entry('cross','First','Steam','Desktop',day-1800,day+1800),
 entry('overlap','Second','Steam','Laptop',day,day+3600),
 entry('zero','Zero','Steam','Laptop',day,day),
 entry('old','Old game','GOG','Desktop',day-50*86400,day-50*86400+3600),
 entry('library','Owned only','Steam','Desktop',day,day+1,{kind:'library'}),
 entry('deleted','Deleted','Steam','Desktop',day,day+500,{deleted:true})
].map(x=>[x.id,x]))
run("state.data=fixture;tab=2;anchor=new Date(2024,2,1);draw()")
const has=id=>main.innerHTML.includes('data-id="'+id+'"')
const before=run('JSON.stringify(state)')
assert.match(main.innerHTML,/2024 年 3 月/)
assert.match(main.innerHTML,/3 场/)
assert(has('cross')&&has('overlap')&&has('zero')&&!has('old')&&!has('library')&&!has('deleted'))
assert.equal(run("report(footprintRows(Object.values(state.data)),2024,2).seconds"),3600)
click('',{footprintScope:'all'});assert(has('old'));assert.match(main.innerHTML,/跨全部日期/)
click('',{footprintScope:'period'});assert(!has('old'))
env.document.onchange({target:{id:'footprintPlatform',value:'GOG'}});assert(!has('cross'));assert.match(main.innerHTML,/没有匹配的记录/)
click('',{footprintScope:'all'});assert(has('old'))
click('clearFootprint');assert(has('cross'));assert.equal(run('footprintPlatform'),'')
fields['#footprintSearchForm']={addEventListener:(name,fn)=>{handlers[name]=fn}}
fields['#footprintQuery']={value:' laptop ',focus(){}}
run('draw()');env.document.oninput({target:{id:'footprintQuery',value:' laptop '}})
assert.equal(run('footprintQuery'),'');handlers.submit({preventDefault(){}})
assert.equal(run('footprintQuery'),'laptop');assert(has('overlap')&&has('zero')&&!has('cross'))
click('',{date:'2024-03-01'});assert.match(main.innerHTML,/当日足迹/);assert.match(main.innerHTML,/2 场/);assert.equal(nav.hidden,true)
assert(!has('cross'));click('clearFootprint');assert(has('cross'));assert.match(main.innerHTML,/完整场次/)
env.document.onchange({target:{id:'day',value:'2024-02-29'}});assert(has('cross')&&!has('overlap')&&!has('zero'))
click('backStats');assert.match(main.innerHTML,/2024 年 2 月/);assert.equal(nav.hidden,false)
click('',{period:'toggle'});assert.match(main.innerHTML,/2024 年/);assert(has('old'))
click('',{footprintScope:'period'});assert(has('old'))
assert.equal(run('JSON.stringify(state)'),before);assert.equal(env.localStorage.playlogLocal,undefined)
run("footprintPlatform='Steam';footprintQuery='test';selectedBar=2;sourceFilter='GOG';resetFootprint()")
assert.equal(run("JSON.stringify([footprintPlatform,footprintQuery,footprintAll,selectedBar,sourceFilter,period])"),'["","",false,-1,"","month"]')
console.log('Footprint: month/year/all, search & platform, day overlap/zero, resetting archive-scoped view and unchanged archive passed')

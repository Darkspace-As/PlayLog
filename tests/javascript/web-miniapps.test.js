// Real page and delegated controls in a VM. Layout geometry needs the browser smoke.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const main={innerHTML:''},nav={innerHTML:'',hidden:false},syncLabel={},remove={}
const editor={elements:Object.fromEntries(['title','device','platform','account','note','cover','achievement','status','start','end'].map(k=>[k,{value:''}]))}
let open=0,fields={},buttons=[]
const context=vm.createContext({
 document:{querySelector:s=>({main,nav,'#editor':editor,'#sync':syncLabel,'#remove':remove,dialog:{showModal(){open++},close(){open--}}}[s]||fields[s]||null),
 querySelectorAll:s=>s==='#shelfResults [data-search]'?buttons:[],addEventListener(){}},
 localStorage:{},sessionStorage:{},navigator:{},window:{addEventListener(k,f){this[k]=f}},setInterval(){},scrollTo(){},alert:m=>{throw Error(m)},confirm:()=>true,crypto:{randomUUID:()=>'new-fixture'},console
})
const run=s=>vm.runInContext(s,context)
run("function playlogIcon(){return ''}")
for(const f of ['identity','stats','core','sync','personal','miniapps','profile','pages','app'])run(fs.readFileSync('web/'+f+'.js','utf8'))
const click=dataset=>context.document.onclick({target:{closest:()=>({dataset,hasAttribute:()=>false})}})
const act=mini=>click({mini}),pane=profilePane=>click({profilePane}),tab=n=>click({tab:String(n)})
const store=context.localStorage,key=run('miniKey()'),layout=run('homeKey()')
const match=re=>assert.match(main.innerHTML,re),absent=re=>assert.doesNotMatch(main.innerHTML,re)
const detail=()=>{tab(3);pane('tools');pane('myWeek')}
const original=run('JSON.stringify(state)')
run('let reads=0,baseSummary=todaySummary;todaySummary=(...args)=>{reads++;return baseSummary(...args)}')
detail();match(/未启用 · 未授权 · 未固定/)
act('grant');assert.equal(store[key],undefined)
act('enable');match(/已启用 · 未授权/);absent(/miniStats/)
pane('tools');pane('myWeek');assert.equal(run('reads'),0)
act('grant');match(/近七天暂无游玩记录/);assert.equal(run('reads'),1)
assert.equal(run('JSON.stringify(state)'),original)
run(`
 const noon=new Date();noon.setHours(0,0,0,0)
 const midnight=noon.getTime()/1000-86400
 const fixture={title:'Private title',note:'Private note',platform:'PC',device:'Desk',rev:0}
 state.data={
 a:{...fixture,id:'a',start:midnight-60,end:midnight+90},
 b:{...fixture,id:'b',start:midnight,end:midnight+125},
 c:{...fixture,id:'c',start:midnight-9000,end:midnight,deleted:true},
 d:{...fixture,id:'d',kind:'library',start:midnight-5000,end:midnight}
 };draw()
`)
match(/3 分钟/);match(/2 \/ 7 天/);absent(/Private|Desk/)
const snapshot=run('JSON.stringify(state)')
run('reads=0');act('pin');match(/miniStats/);assert.equal(run('reads'),1)
match(/data-mini="open"/)
const pinned=store[layout]
act('open');act('pin');assert.equal(store[layout],pinned)
act('open');act('disable');absent(/miniStats/);match(/未启用 · 已授权/)
run('reads=0;draw()');assert.equal(run('reads'),0)
act('enable');match(/miniStats/)
act('revoke');absent(/miniStats/);assert.equal(store[layout],pinned)
tab(0);absent(/miniStats/)
detail();act('grant');act('pin')
click({widget:'edit'});click({widget:'toggle',card:'builtin.myWeek'});click({widget:'save'})
absent(/miniStats/);detail();match(/已隐藏/);act('pin');match(/miniStats/)
click({widget:'edit'});click({widget:'remove',card:'builtin.myWeek'});click({widget:'save'})
absent(/miniStats/);detail();match(/已授权 · 未固定/);act('pin');act('open')
run("activeArchive='b'.repeat(32);draw()");absent(/miniStats/);match(/未授权/)
run("activeArchive='';draw()");match(/miniStats/)
const granted=store[key]
store[key]='{"schema":1,"enabled":true,"grant":null}'
context.window.storage({key});absent(/miniStats/)
store[key]=granted
assert.throws(()=>act('grant'),/设置已变更/)
context.localStorage=new Proxy(store,{set(){throw Error('quota')}})
act('revoke');absent(/miniStats/);match(/保存失败/)
context.localStorage=store
act('revoke');assert.equal(JSON.parse(store[key]).grant,null)
for(const raw of ['{','{"schema":2}','{"schema":1,"enabled":true,"grant":"all"}']){
 store[key]=raw;run('draw()');absent(/miniStats/);match(/已暂停读取/);assert.equal(store[key],raw)
}
store[key]=granted
run('draw()');match(/miniStats/)
run('pauseHistory(false)');absent(/miniStats/);match(/档案连接待确认/)
run("archiveMismatch=false;draw();renderMini=()=>{throw Error('broken card')}")
act('pin');match(/暂不可用/);match(/最近游玩/);match(/编辑首页/)
assert.equal(run('JSON.stringify(state)'),snapshot)
console.log('Web miniapps: consent, union, pin, layout, revocation, isolation, stale views, failed saves and rendering')

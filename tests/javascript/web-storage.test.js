// Simulate browser quota/storage errors while maintaining existing persisted data.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const backing={},alerts=[],main={innerHTML:''},nav={innerHTML:'',hidden:false},syncLabel={}
let blocked=false,closed=0,syncs=0
const storage=new Proxy(backing,{set(target,key,value){
 if(blocked&&String(key).startsWith('playlog'))throw Error('QuotaExceededError')
 target[key]=value;return true
}})
const env={
 document:{querySelector:s=>({main,nav,'#editor':{},'#sync':syncLabel,dialog:{close(){closed++}}}[s]||null),querySelectorAll:()=>[],addEventListener:()=>{}},
 localStorage:storage,sessionStorage:{},navigator:{},window:{addEventListener(){}},setInterval(){},scrollTo(){},
 alert:m=>alerts.push(m),confirm:()=>true,crypto:{randomUUID:()=>'copy'},console
}
vm.createContext(env)
const run=s=>vm.runInContext(s,env)
run("function playlogIcon(){return ''}")
for(const f of ['identity','stats','core','sync','personal','profile','pages','app'])run(fs.readFileSync('web/'+f+'.js','utf8'))
env.countSync=()=>{syncs++}
run('const realSync=sync;sync=countSync')
const row={id:'a',title:'Original',platform:'Steam',device:'PC',start:1,end:2,rev:0}
const check=()=>run('JSON.stringify(state)')
run('change('+JSON.stringify(row)+')')
assert.equal(closed,1)
assert.equal(syncs,1)
let before=check(),disk=storage.playlogLocal
blocked=true
// Failed edit, deletion, and new record must all leave the editor open.
for(const draft of [{...row,title:'Changed'},{...row,deleted:true},{...row,id:'new'}]){
 assert.doesNotThrow(()=>run('change('+JSON.stringify(draft)+')'))
 assert.equal(check(),before)
 assert.equal(storage.playlogLocal,disk)
 assert.equal(closed,1)
 assert.equal(syncs,1)
 assert.match(alerts.at(-1),/存储/)
}
blocked=false
run("change({...state.data.a,title:'Changed'})")
assert.equal(run('state.data.a.title'),'Changed')
assert.equal(JSON.parse(storage.playlogLocal).data.a.title,'Changed')
assert.equal(closed,2)
assert.equal(syncs,2)
const remote='a'.repeat(32)
run(`activeArchive='${remote}';state={data:{a:{...state.data.a,rev:1}},queue:{a:{...state.data.a,rev:1}},conflicts:{a:409},cursor:1,proof:{cursor:1,checkpoint:'1'.repeat(32)}};save()`)
const key='playlogRemote:'+remote
before=check();disk=storage[key]
function action(dataset){
 env.document.onclick({target:{closest:()=>({dataset,hasAttribute:()=>false})}})
}
blocked=true
assert.doesNotThrow(()=>run("change({...state.queue.a,title:'Unsaved edit'})"))
assert.equal(check(),before)
assert.equal(storage[key],disk)
assert.equal(closed,2)
assert.equal(syncs,2)
for(const actionData of [{copyPending:'a'},{discardPending:'a'}]){
 assert.doesNotThrow(()=>action(actionData))
 assert.equal(check(),before)
 assert.equal(storage[key],disk)
 assert.equal(syncs,2)
 assert.match(alerts.at(-1),/存储/)
}
blocked=false
action({copyPending:'a'})
const next=JSON.parse(storage[key])
assert.equal(next.queue.a,undefined)
assert.equal(next.conflicts.a,undefined)
assert.equal(next.queue.copy.id,'copy')
assert.equal(next.queue.copy.rev,0)
assert.equal(next.cursor,0)
assert.equal(next.proof.cursor,1)
assert.equal(syncs,3)
assert.equal(check(),storage[key])
;(async()=>{
 // Local version groups and personal profiles should never claim a failed write.
 run("activeArchive='';state=readArchive('');draw()")
 before=check();disk=storage.playlogLocal
 const group={id:'g',title:'Group',members:[{platform:'steam',appId:'1'},{platform:'epic',appId:'2'}]}
 blocked=true
 await run('saveGameGroups('+JSON.stringify([group])+')')
 assert.equal(check(),before)
 assert.equal(storage.playlogLocal,disk)
 assert.match(alerts.at(-1),/存储/)
 const message={textContent:''}
 const form={dataset:{revision:'',key:'fixture'},querySelector:()=>message}
 env.form=form
 run("personalDraft=()=>({...profileFor(personalIdentity(state.data.a)),note:'Saved note'})")
 await run('savePersonalForm(form)')
 assert.equal(check(),before)
 assert.equal(storage.playlogLocal,disk)
 assert.match(message.textContent,/存储/)
 assert.equal(form.dataset.revision,'')
 blocked=false
 await run('savePersonalForm(form)')
 assert.match(message.textContent,/已保存/)
 assert.equal(run('state.personalProfiles[0].note'),'Saved note')
 assert.equal(check(),storage.playlogLocal)
 // A failed durable pre-upload checkpoint must not post queued events.
 run(`sync=realSync;localStorage.key='fixture';activeArchive='${remote}';state={data:{a:{...state.data.a}},queue:{a:{...state.data.a}},cursor:0,proof:zeroProof()};save()`)
 before=check();disk=storage[key];let posts=0
 env.fetch=async(path,options={})=>{
  if(options.method==='POST')posts++
  return {ok:true,status:200,headers:{get:k=>k==='X-PlayLog-Cursor'?'0':'0'.repeat(32)},json:async()=>path==='/archive/info'?{id:remote}:[]}
 }
 blocked=true
 await run('sync()')
 assert.equal(posts,0)
 assert.equal(check(),before)
 assert.equal(storage[key],disk)
 assert.match(syncLabel.textContent,/本机存储失败/)
 assert.equal(run('busy'),false)
 blocked=false
 console.log('Web storage failure: edits, deletion, new records, conflict resolution, personal profiles, version groups and sync checkpoint preserve persisted data until retry succeeds')
})().catch(error=>{console.error(error);process.exitCode=1})

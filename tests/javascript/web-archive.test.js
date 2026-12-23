const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const main={innerHTML:''},nav={innerHTML:'',hidden:false},editor={},syncLabel={}
const A='a'.repeat(32),B='b'.repeat(32)
const local={id:'local',title:'Local game',platform:'本地',device:'Web',start:1,end:10,rev:0}
const pending={id:'pending',title:'Cloud A',platform:'Steam',device:'Web',start:1,end:10,rev:0}
const old={data:{local},queue:{local},cursor:0}
const calls=[]
let remote=A,allowMerge=false
const histories={[A]:[],[B]:[]}
let seq=0
const proof=(r)=>r?String(r.rev).padStart(32,'0'):'0'.repeat(32)
const env={
 document:{querySelector:s=>({'main':main,'nav':nav,'#editor':editor,'#sync':syncLabel,'dialog':{close(){}}}[s]||null),querySelectorAll:()=>[],addEventListener:()=>{}},
 localStorage:{playlog:JSON.stringify(old)},sessionStorage:{},navigator:{},window:{addEventListener:()=>{}},setInterval:()=>{},scrollTo:()=>{},console,
 alert:s=>{throw Error(s)},confirm:()=>allowMerge,crypto:{randomUUID:()=>'generated'},
 fetch:async(path,options={})=>{
  calls.push({path,options})
  let rows=histories[remote],last=rows.at(-1),result=[],cursor=0,token=proof(null)
  if(path==='/archive/info')result={id:remote,cursor:last?.rev||0,checkpoint:proof(last)}
  else if(path==='/archive/import')result={added:1,existing:0,retained:0,total:1}
  else if(path==='/game-groups')result={revision:0,groups:[]}
  else if(path==='/events'){
   result={...JSON.parse(options.body),rev:++seq};rows.push(result);cursor=result.rev;token=proof(result)
  }else if(path.startsWith('/events?after=')){
   const after=Number(path.split('=')[1]),guard=Number(options.headers['X-PlayLog-Cursor'])
   if(guard&&!rows.some(r=>r.rev===guard&&proof(r)===options.headers['X-PlayLog-Checkpoint']))return {ok:false,status:412,json:async()=>({error:'history_changed'})}
   result=rows.filter(r=>r.rev>after);last=result.at(-1)||rows.find(r=>r.rev===after)
   cursor=last?.rev||0;token=proof(last)
  }
  return {ok:true,headers:{get:k=>k==='X-PlayLog-Cursor'?String(cursor):token},json:async()=>result}
 }
}
vm.createContext(env)
const run=source=>vm.runInContext(source,env)
run("function playlogIcon(){return ''}")
for(const file of ['identity','stats','core','sync','personal','profile','pages','app'])run(fs.readFileSync('web/'+file+'.js','utf8'))
;(async()=>{
 assert(run("state.data.local.title==='Local game'"))
 await run("connectArchive('key-A')")
 assert.equal(run('activeArchive'),A)
 assert(!run('state.data.local'))
 assert(!calls.some(c=>c.path==='/events'&&c.options.method==='POST'))
 allowMerge=true
 await run('copyLocalArchive()')
 const copied=calls.find(c=>c.path==='/archive/import')
 assert.equal(JSON.parse(copied.options.body).archiveId,A)
 assert.equal(JSON.parse(copied.options.body).rows[0].id,'local')
 run('state.data.pending=state.queue.pending='+JSON.stringify(pending)+';save()')
 remote=B
 await run('sync()')
 assert(syncLabel.textContent.includes('档案已变化'))
 assert(!calls.some(c=>c.path==='/events'&&c.options.method==='POST'))
 allowMerge=false
 await run("connectArchive('key-B')")
 assert.equal(run('activeArchive'),B)
 assert(!run('state.data.pending'))
 assert(run('readArchive("'+A+'").queue.pending.id==="pending"'))
 run("selectArchive('');delete localStorage.key")
 assert(run('state.data.local.id==="local"'))
 assert(!run('state.data.pending'))
 assert.equal(run('Object.keys(state.queue).length'),0)
 remote=A
 await run("connectArchive('key-A')")
 assert(calls.some(c=>c.path==='/events'&&c.options.method==='POST'&&c.options.headers['X-PlayLog-Archive']===A))
 assert(!run('state.queue.pending'))
 assert(run('state.proof.cursor>0'))
 // Same server ID, but a restored history has lost the acknowledged event.
 const saved=histories[A].slice();histories[A]=[]
 run("state.data.later=state.queue.later={id:'later',title:'Later',platform:'Steam',device:'Web',start:2,end:10,rev:0};save()")
 const writes=calls.filter(c=>c.path==='/events'&&c.options.method==='POST').length
 await run('sync()')
 assert(run('historyMismatch'))
 assert(run('state.queue.later.id==="later"'))
 assert.equal(calls.filter(c=>c.path==='/events'&&c.options.method==='POST').length,writes)
 assert(syncLabel.textContent.includes('历史已回退'))
 histories[A]=saved
 await run('sync()')
 assert(!run('state.queue.later'))
 assert(!run('historyMismatch'))
 // Old cached edits with no checkpoint must not be automatically sent.
 run("delete state.proof;state.data.pending=state.queue.pending={...state.data.pending,title:'Old edited record'};save()")
 const legacyWrites=calls.filter(c=>c.path==='/events'&&c.options.method==='POST').length
 await run('sync()')
 assert(run('legacyUnverified'))
 assert.equal(calls.filter(c=>c.path==='/events'&&c.options.method==='POST').length,legacyWrites)
 allowMerge=true
 await run('awaitLegacyRecovery()')
 assert(!run('legacyUnverified'))
 assert(!run('state.queue.pending'))
 assert.equal(run("JSON.parse(localStorage['playlogHistoryRecovery:'+activeArchive]).queue.pending.title"),'Old edited record')
 console.log('Web archive isolation, old local migration, explicit copy and mismatched server protection passed')
})().catch(e=>{console.error(e);process.exitCode=1})

// A real Storage object has a key(index) method even with an empty archive.
{
 const map=new Map()
 const context=vm.createContext({localStorage:{
  key:i=>[...map.keys()][i],getItem:k=>map.get(k)??null,
  setItem:(k,v)=>map.set(k,v),removeItem:k=>map.delete(k)
 }})
 const evaluate=src=>vm.runInContext(src,context)
 evaluate(fs.readFileSync('web/core.js','utf8'))
 assert.equal(evaluate('archiveCredential()'),undefined)
 evaluate('storeArchiveCredential("fixture")')
 assert.equal(map.get('key'),'fixture')
 assert.equal(evaluate('archiveCredential()'),'fixture')
 evaluate('forgetArchiveCredential()')
 assert.equal(evaluate('archiveCredential()'),undefined)
 assert.equal(evaluate('typeof localStorage.key'),'function')
}

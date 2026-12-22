// Drive a real AbortController from a deterministic fake timeout clock. No upstream service.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const main={innerHTML:''},nav={innerHTML:'',hidden:false},status={},alerts=[]
const controllers=[]
const A='a'.repeat(32),row={id:'pending',title:'Test',platform:'Steam',device:'Web',start:1,end:10,rev:0}
const env={
 document:{querySelector:s=>({main,nav,'#editor':{},'#sync':status,'dialog':{}}[s]||null),querySelectorAll:()=>[],addEventListener(){}},
 localStorage:{},sessionStorage:{},navigator:{},window:{addEventListener(){}},setInterval(){},scrollTo(){},console,
 alert:m=>alerts.push(m),confirm:()=>false,crypto:{randomUUID:()=>'fixture'},
 AbortSignal:{timeout(ms){assert([8000,30000].includes(ms));const controller=new AbortController();controllers.push(controller);return controller.signal}}
}
vm.createContext(env)
const run=s=>vm.runInContext(s,env)
run("function playlogIcon(){return ''}")
for(const f of ['identity','stats','core','sync','personal','profile','pages','app'])run(fs.readFileSync('web/'+f+'.js','utf8'))
run(`localStorage.key='fixture';activeArchive='${A}';state={data:{pending:${JSON.stringify(row)}},queue:{pending:${JSON.stringify(row)}},cursor:0,proof:zeroProof()};save()`)
const key='playlogRemote:'+A
const hang=signal=>new Promise((_,reject)=>{if(signal.aborted)reject(Error('aborted'));else signal.addEventListener('abort',()=>reject(Error('aborted')),{once:true})})
const tick=()=>new Promise(resolve=>setImmediate(resolve))
const reply=(value,rev=0)=>({ok:true,status:200,headers:{get:k=>k==='X-PlayLog-Cursor'?String(rev):String(rev).padStart(32,'0')},json:async()=>value})
let mode='identity',saved=null,posts=0,signals=[]
env.fetch=async(path,options)=>{
 const {signal,headers}=options
 assert(signal,'archive request requires timeout signal')
 signals.push(signal)
 if(path==='/archive/info'){
  if(mode==='identity')return hang(signal)
  return reply({id:A})
 }
 assert.equal(headers['X-PlayLog-Archive'],A)
 if(path.startsWith('/events?')){
  if(mode==='body')return {...reply([],0),json:()=>hang(signal)}
  const after=Number(path.split('=')[1])
  return reply(saved&&after<1?[saved]:[],saved?1:0)
 }
 if(path==='/events'){
  posts++
  assert.equal(JSON.parse(options.body).id,row.id)
  if(saved)assert.equal(JSON.parse(options.body).rev,0,'retry original unacknowledged write')
  else saved={...JSON.parse(options.body),rev:1}
  if(mode==='ack')return {...reply(saved,1),json:()=>hang(signal)}
  return reply(saved,1)
 }
 if(mode==='optional')return hang(signal)
 return reply(path==='/game-groups'?{revision:0,groups:[]}:path==='/personal/shelves'?{revision:0,items:[]}:[])
}
;(async()=>{
 const stored=env.localStorage[key]
 for(const stage of ['identity','body']){
  mode=stage;signals=[]
  const promise=run('sync()')
  await tick()
  assert.equal(run('busy'),true)
  controllers.at(-1).abort()
  await promise
  assert.equal(run('busy'),false)
  assert.match(status.textContent,/同步超时/)
  assert.equal(env.localStorage[key],stored)
  assert.equal(posts,0)
  assert.equal(new Set(signals).size,1)
 }
 mode='ack';signals=[]
 let promise=run('sync()');await tick()
 assert.equal(posts,1)
 assert(saved,'server applied event before reply timed out')
 controllers.at(-1).abort();await promise
 assert.equal(run('busy'),false)
 assert.equal(JSON.parse(env.localStorage[key]).queue.pending.rev,0)
 assert.equal(new Set(signals).size,1)
 mode='success';signals=[]
 await run('sync()')
 assert.equal(posts,2)
 assert.equal(run('Object.keys(state.queue).length'),0)
 assert.equal(run('state.data.pending.rev'),1)
 assert.match(status.textContent,/已同步/)
 assert.equal(new Set(signals).size,1)
 mode='optional';signals=[]
 promise=run('sync()');await tick();controllers.at(-1).abort();await promise
 assert.equal(run('busy'),false)
 assert.equal(JSON.parse(env.localStorage[key]).data.pending.rev,1)
 assert.match(status.textContent,/同步超时/)
 assert.equal(posts,2)
 // A manually started connection also releases the busy flag after timeout.
 mode='identity'
 promise=run("connectArchive('other')");await tick();controllers.at(-1).abort();await promise
 assert.equal(run('busy'),false)
 assert.equal(env.localStorage.key,'fixture')
 assert.match(alerts.at(-1),/无法确认服务器连接/)
 let callback
 env.AbortSignal={};env.AbortController=AbortController;env.setTimeout=(fn,ms)=>{assert.equal(ms,30000);callback=fn}
 const fallback=run('deadlineSignal()')
 assert.equal(fallback.aborted,false);callback();assert.equal(fallback.aborted,true)
 console.log('Web timeout: identity, stalled response body, lost receipt, replay, optional cache and manual connection recover without losing queued data')
})().catch(e=>{console.error(e);process.exitCode=1})

// A successful HTTP response is not enough: preserve pending edits on a malformed receipt.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const main={innerHTML:''},nav={},status={}
const id='a'.repeat(32),queued={id:'session',title:'Original',platform:'Steam',device:'PC',start:100,end:200,rev:0}
const env=vm.createContext({
 document:{querySelector:s=>({main,nav,'#editor':{},'#sync':status}[s]||null),querySelectorAll:()=>[],addEventListener(){}},
 localStorage:{},sessionStorage:{},navigator:{},window:{addEventListener(){}},setInterval(){},scrollTo(){},alert(){},confirm:()=>false,console
})
const run=s=>vm.runInContext(s,env)
run("function playlogIcon(){return ''}")
for(const f of ['identity','stats','core','sync','personal','profile','recaps','pages','app'])run(fs.readFileSync('web/'+f+'.js','utf8'))
env.queued=queued
run(`activeArchive='${id}';localStorage.key='fixture';state={data:{session:queued},queue:{session:queued},cursor:0,proof:zeroProof()};save()`)
const key='playlogRemote:'+id
let mode='malformed history',posts=0,historyQueries=[]
const reply=(value,rev=0)=>({ok:true,status:200,headers:{get:k=>k==='X-PlayLog-Cursor'?String(rev):String(rev).padStart(32,'0')},json:async()=>value})
env.fetch=async(path,options)=>{
 if(path==='/archive/info')return reply({id})
 if(path.startsWith('/events?')){
  historyQueries.push(path)
  if(mode==='malformed history')return reply([{id:'broken',rev:1}],1)
  if(mode==='conflict'||mode==='reload')return path.endsWith('=0')?reply([{...queued,title:'Verified server',rev:2}],2):reply([],2)
  return reply([],0)
 }
 if(path==='/events'){posts++;assert.equal(JSON.parse(options.body).title,'Original')
  if(mode==='conflict')return {...reply({...queued,title:'UNVERIFIED BODY',rev:999},999),ok:false,status:409}
  return mode==='wrong receipt'?reply({...queued,title:'Different',rev:1},1):reply({...queued,rev:1},1)
 }
 if(path==='/game-groups')return reply({revision:0,groups:[null]})
 if(path==='/personal/profiles')return reply([null])
 if(path==='/personal/shelves')return reply({revision:0,items:[null]})
 return reply([])
}
;(async()=>{
 const raw=env.localStorage[key]
 await run('sync()');assert.equal(posts,0);assert.equal(env.localStorage[key],raw)
 mode='wrong receipt';await run('sync()')
 assert.equal(posts,1);assert.equal(JSON.parse(env.localStorage[key]).queue.session.title,'Original');assert.equal(run('busy'),false)
 mode='valid';await run('sync()')
 const saved=JSON.parse(env.localStorage[key]);assert.equal(posts,2);assert.deepEqual(saved.queue,{});assert.equal(saved.data.session.rev,1)
 assert.equal(saved.groups,undefined);assert.equal(saved.personalProfiles,undefined);assert.equal(saved.personalShelves,undefined)
 assert.match(status.textContent,/档案待刷新/)
 mode='conflict';run('state={...state,cursor:0,queue:{session:queued},data:{session:queued},conflicts:{}};save()')
 await run('sync()')
 assert.equal(run("state.conflicts.session"),409)
 assert.match(run("comparePending('session',409)"),/Verified server/)
 assert.doesNotMatch(run("comparePending('session',409)"),/UNVERIFIED BODY/)
 assert.equal(run("state.queue.session.title"),'Original')
 mode='reload';run('conflictViews.clear()');const n=posts
 await run('sync()')
 assert.equal(historyQueries.at(-1),'/events?after=0');assert.equal(posts,n)
 assert.match(run("comparePending('session',409)"),/Verified server/)
 assert.equal(run("state.queue.session.title"),'Original')
 console.log('Sync: malformed history rejected, wrong receipt retains queue, valid receipt commits, malformed optional snapshots ignored')
})().catch(e=>{console.error(e);process.exitCode=1})

const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const main={innerHTML:''},nav={innerHTML:'',hidden:false},editor={},syncLabel={}
const A='a'.repeat(32),B='b'.repeat(32)
const local={id:'local',title:'Local game',platform:'本地',device:'Web',start:1,end:10,rev:0}
const pending={id:'pending',title:'Cloud A',platform:'Steam',device:'Web',start:1,end:10,rev:0}
const old={data:{local},queue:{local},cursor:0}
const calls=[]
let remote=A,allowMerge=false
const env={
 document:{querySelector:s=>({'main':main,'nav':nav,'#editor':editor,'#sync':syncLabel,'dialog':{close(){}}}[s]||null),querySelectorAll:()=>[],addEventListener:()=>{}},
 localStorage:{playlog:JSON.stringify(old)},sessionStorage:{},navigator:{},window:{addEventListener:()=>{}},setInterval:()=>{},scrollTo:()=>{},console,
 alert:s=>{throw Error(s)},confirm:()=>allowMerge,crypto:{randomUUID:()=>'generated'},
 fetch:async(path,options={})=>{
  calls.push({path,options})
  const result=path==='/archive/info'?{id:remote}:path==='/archive/import'?{added:1,existing:0,retained:0,total:1}:path==='/game-groups'?{revision:0,groups:[]}:path==='/events'?{...JSON.parse(options.body),rev:2}:[]
  return {ok:true,json:async()=>result}
 }
}
vm.createContext(env)
const run=source=>vm.runInContext(source,env)
run("function playlogIcon(){return ''}")
for(const file of ['identity','stats','app'])run(fs.readFileSync('web/'+file+'.js','utf8'))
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
 console.log('Web archive isolation, old local migration, explicit copy and mismatched server protection passed')
})().catch(e=>{console.error(e);process.exitCode=1})

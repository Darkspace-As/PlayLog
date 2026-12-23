// Real HTTP integration of actual classic Web scripts in independent VM contexts.
// No browser rendering, actual browser storage, Steam account or device involved.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const {randomUUID}=require('node:crypto'),{setTimeout:delay}=require('node:timers/promises')
const base=new URL(process.env.PLAYLOG_TEST_URL)
assert(base.protocol==='http:'&&base.hostname==='127.0.0.1'&&base.pathname==='/')
const config=JSON.parse(fs.readFileSync(process.env.PLAYLOG_FIXTURE_CONFIG,'utf8'))
const allowed=new Set(['/archive/info','/events','/game-groups','/steam/activity','/personal/profiles','/personal/shelves','/presence'])
const sources=['icons','identity','stats','discover','core','sync','personal','profile','recaps','pages','app'].map(f=>fs.readFileSync(__dirname+'/../../web/'+f+'.js','utf8'))
function client(storage={}){
 const main={innerHTML:''},nav={innerHTML:'',hidden:false},editor={},syncLabel={}
 const calls=[],control={offline:false,loseReceipt:false}
 const env={
  document:{querySelector:s=>({'main':main,'nav':nav,'#editor':editor,'#sync':syncLabel,'dialog':{close(){}}}[s]||null),querySelectorAll:()=>[],addEventListener:()=>{}},
  localStorage:storage,sessionStorage:{},navigator:{},window:{addEventListener(){}},setInterval(){},scrollTo(){},console,AbortSignal,
  alert:()=>{throw Error('unexpected client alert')},confirm:()=>false,crypto:{randomUUID},
  fetch:async(path,options={})=>{
   const url=new URL(path,base)
   assert.equal(url.origin,base.origin);assert(allowed.has(url.pathname))
   if(control.offline)throw Error('fixture offline')
   const r=await fetch(url,{...options,redirect:'error'})
   calls.push({path:url.pathname,method:options.method||'GET',status:r.status})
   if(control.loseReceipt&&url.pathname==='/events'&&options.method==='POST'&&r.ok){
    control.loseReceipt=false;await r.arrayBuffer();throw Error('fixture lost acknowledged response')
   }
   return r
  }
 }
 vm.createContext(env)
 const run=s=>vm.runInContext(s,env)
 for(const source of sources)run(source)
 return {run,storage,calls,control,
  async idle(){for(let i=0;i<500;i++){if(!run('busy||recorderLoading'))return;await delay(20)}throw Error('client not idle')},
  async connect(key){env.fixtureKey=key;await run('connectArchive(fixtureKey)');await this.idle()},
  queue(row){env.fixtureRow=row;run('commitState({...state,data:{...state.data,[fixtureRow.id]:fixtureRow},queue:{...state.queue,[fixtureRow.id]:fixtureRow}})')},
  row(id){env.fixtureId=id;return JSON.parse(run('JSON.stringify(state.data[fixtureId]||null)'))},
  pending(id){env.fixtureId=id;return run('!!state.queue[fixtureId]')},
  async sync(){await run('sync()');await this.idle()}
 }
}
const row=(id,title)=>({id,title,platform:'Steam',device:'Fixture Web',start:100,end:200,rev:0,note:'fixture-private-note'})
async function first(){
 const a=client(),b=client()
 await a.connect(config.owner);await b.connect(config.device)
 assert.equal(a.run('activeArchive'),config.archive);assert.equal(b.run('activeArchive'),config.archive)
 assert.equal(a.row('r5-pc').title,'Fixture Desktop')
 a.control.offline=true
 a.queue(row('r5-web','Fixture Offline'));await a.sync()
 assert(a.pending('r5-web'));assert(!b.row('r5-web'))
 a.control.offline=false;a.control.loseReceipt=true;await a.sync()
 assert(a.pending('r5-web'),'lost receipt must retain durable queue')
 await a.sync();assert(!a.pending('r5-web'))
 await b.sync();assert.equal(b.row('r5-web').title,'Fixture Offline')
 assert.equal(a.row('r5-web').rev,b.row('r5-web').rev)
 a.control.offline=b.control.offline=true
 a.queue({...a.row('r5-web'),title:'Fixture A edit'})
 b.queue({...b.row('r5-web'),title:'Fixture B edit'})
 await a.sync();await b.sync()
 a.control.offline=b.control.offline=false
 await a.sync();assert(!a.pending('r5-web'))
 await b.sync();assert(b.pending('r5-web'));assert.equal(b.run('state.conflicts["r5-web"]'),409)
 const comparison=b.run('comparePending("r5-web",409)')
 assert.match(comparison,/Fixture A edit/);assert.match(comparison,/Fixture B edit/)
 assert.equal(b.row('r5-web').title,'Fixture B edit')
 assert.equal(a.row('r5-web').title,'Fixture A edit')
 a.control.offline=true;a.queue(row('r5-web-pending','Fixture pending restore'));await a.sync()
 fs.writeFileSync(config.storage,JSON.stringify(a.storage),{mode:0o600,flag:'wx'})
 assert(a.pending('r5-web-pending'))
 console.log('PASS: independent owner/device clients, actual HTTP, offline queue, lost receipt retry, 409 comparison and conflict retention')
}
async function restored(){
 const storage=JSON.parse(fs.readFileSync(config.storage,'utf8')),oldKey='playlogRemote:'+config.archive,raw=storage[oldKey]
 const a=client(storage);await a.idle();await a.sync()
 assert(a.run('archiveMismatch'));assert(a.pending('r5-web-pending'));assert.equal(storage[oldKey],raw)
 assert(!a.calls.some(c=>c.method==='POST'),'old archive must not upload to restore')
 await a.connect(config.owner)
 assert.equal(a.run('activeArchive'),config.restored)
 assert.equal(storage[oldKey],raw);assert(!a.row('r5-web-pending'))
 assert.equal(a.row('r5-web').title,'Fixture A edit')
 assert.equal(a.row('r5-pc').title,'Fixture Desktop')
 assert(!a.calls.some(c=>c.method==='POST'))
 console.log('PASS: restored archive pauses old Web queue, explicit reconnect preserves old scoped bytes')
}
;(process.argv[2]==='sync'?first():process.argv[2]==='restore'?restored():Promise.reject(Error('invalid phase'))).catch(e=>{console.error(e);process.exitCode=1})

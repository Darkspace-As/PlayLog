// Shared storage and a deterministic Web Locks stand-in. No real browser is used.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const scripts=['identity','stats','core','sync','personal','profile','pages','app'].map(f=>fs.readFileSync('web/'+f+'.js','utf8'))
const row=(id,title)=>({id,title,platform:'Steam',device:'PC',start:1,end:2,rev:0})
function page(storage,locks){
 const handlers={},alerts=[],main={},nav={},sync={},add={}
 let closed=0,reloads=0,requests=0
 const env={document:{querySelector:s=>({main,nav,'#add':add,'#sync':sync,'#editor':{},dialog:{close(){closed++}}}[s]||null),addEventListener(){}},
  localStorage:storage,sessionStorage:{},navigator:locks?{locks}:{},window:{addEventListener:(event,fn)=>{handlers[event]=fn}},
  setInterval(){},scrollTo(){},alert:m=>alerts.push(m),confirm:()=>true,location:{reload(){reloads++}},console,
  fetch:async()=>{requests++;throw Error('Unexpected request')}}
 vm.createContext(env)
 const run=code=>vm.runInContext(code,env)
 run("function playlogIcon(){return ''}")
 for(const script of scripts)run(script)
 return {run,handlers,alerts,main,nav,sync,add,get closed(){return closed},get reloads(){return reloads},get requests(){return requests}}
}
const flush=()=>new Promise(resolve=>setImmediate(resolve))
function locksFixture(){
 let held=false
 return {get held(){return held},request(name,opts,cb){
  assert.equal(name,'playlog-archive-writer-v1');assert.equal(opts.mode,'exclusive');assert.equal(opts.ifAvailable,true)
  return Promise.resolve().then(async()=>{
   if(held)return cb(null)
   held=true
   try{return await cb({name})}finally{held=false}
  })
 }}
}
const change=(p,r)=>p.run('change('+JSON.stringify(r)+')')
;(async()=>{
 // No migration or sync before acquiring exclusivity. The contender must not
 // even initialize the old storage or expose the normal archive page.
 const backing={playlog:JSON.stringify({data:{legacy:row('legacy','Legacy')},cursor:0,queue:{}})}
 const locks=locksFixture(),first=page(backing,locks),second=page(backing,locks)
 assert.equal(first.run('writerMode'),'waiting')
 assert.equal(backing.playlogScoped,undefined)
 await flush()
 assert.equal(first.run('writerMode'),'owned')
 assert.equal(second.run('writerMode'),'paused')
 assert.equal(locks.held,true)
 assert.equal(first.run('state.data.legacy.title'),'Legacy')
 assert.equal(second.nav.hidden,true);assert.equal(second.add.disabled,true)
 assert.match(second.main.innerHTML,/此页面已暂停/)
 assert.equal(change(first,row('a','First')),true)
 const before=backing.playlogLocal
 assert.equal(change(second,row('b','Second')),false)
 await second.run("connectArchive('fixture')")
 await second.run('sync()')
 assert.equal(second.requests,0);assert.equal(second.closed,0)
 assert.equal(backing.playlogLocal,before)
 // Release on pagehide; even direct late commits from the old page cannot
 // overwrite a newer page. Restoring a BFCache document forces fresh startup.
 first.handlers.pagehide()
 await flush()
 assert.equal(locks.held,false)
 const third=page(backing,locks)
 await flush()
 assert.equal(third.run('writerMode'),'owned')
 assert.equal(third.run('state.data.a.title'),'First')
 assert.equal(change(third,row('c','Fresh')),true)
 assert.equal(change(first,row('d','Stale')),false)
 first.handlers.pageshow({persisted:true})
 assert.equal(first.reloads,1)
 assert.deepEqual(Object.keys(JSON.parse(backing.playlogLocal).data).sort(),['a','c','legacy'])
 third.handlers.pagehide();await flush()
 // Locks unavailable: detect an updated raw snapshot even when storage
 // event delivery is delayed. Keep unsaved edits open, do not silently merge.
 const fallbackStore={playlogScoped:'1'},a=page(fallbackStore),b=page(fallbackStore)
 assert.equal(a.run('writerMode'),'fallback');assert.equal(b.run('writerMode'),'fallback')
 assert.equal(change(a,row('a','Saved')),true)
 assert.equal(change(b,row('b','Stale draft')),false)
 assert.equal(b.run('writerMode'),'paused')
 assert.equal(b.closed,0);assert.equal(b.requests,0)
 assert.equal(JSON.parse(fallbackStore.playlogLocal).data.a.title,'Saved')
 assert.equal(JSON.parse(fallbackStore.playlogLocal).data.b,undefined)
 const fresh=page(fallbackStore)
 fresh.handlers.storage({key:'plThemeColor',newValue:'rose'})
 assert.equal(fresh.run('writerMode'),'fallback')
 fresh.handlers.storage({key:'playlogActiveArchive',newValue:'a'.repeat(32)})
 assert.equal(fresh.run('writerMode'),'paused')
 assert.equal(change(fresh,row('c','Blocked')),false)
 const ignored=page(fallbackStore)
 ignored.handlers.storage({storageArea:{},key:null})
 assert.equal(ignored.run('writerMode'),'fallback')
 ignored.handlers.storage({key:'playlogLocal',newValue:'changed'})
 assert.equal(ignored.run('writerMode'),'paused')
 // Failure to request a real lock is not permission to write without it.
 const rejected=page({}, {request:async()=>{throw Error('lock denied')}})
 await flush()
 assert.equal(rejected.run('writerMode'),'paused')
 assert.equal(change(rejected,row('x','Blocked')),false)
 console.log('Web multi-tab: exclusive startup, contention, late writes, pagehide/BFCache, stale snapshot fallback, storage changes and lock errors')
})().catch(e=>{console.error(e);process.exitCode=1})

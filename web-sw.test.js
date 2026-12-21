// Service worker cache isolation and failure injection, independent of browser installation.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const handlers={},deleted=[],opened=[],cached=[],installed=[],background=[]
let networkFail=false,openFail=false,putFail=false,matchFail=false,networkCalls=0,writeHold=null
const response={ok:true,clone:()=>({body:'fresh clone'}),body:'fresh'},offline={body:'cached'},error={type:'error'}
const cache={
 async put(req,res){if(putFail)throw Error('quota');if(writeHold)await writeHold;cached.push([req,res])},
 async match(req){if(matchFail)throw Error('cache error');return offline},
 async addAll(files){installed.push(...files)}
}
const env={URL,Response:{error:()=>error},self:{location:{origin:'https://playlog.test'},addEventListener:(name,handler)=>{handlers[name]=handler}},
 caches:{open:async key=>{opened.push(key);if(openFail)throw Error('storage unavailable');return cache},
  keys:async()=>['playlog-shell-v14','unrelated','playlog-shell-v23'],delete:async key=>{deleted.push(key)},
  // Global matching could accidentally return a stale/foreign application's cache.
  match:async()=>{throw Error('unscoped cache lookup')}
 },
 fetch:async()=>{networkCalls++;if(networkFail)throw Error('offline');return response}
}
vm.createContext(env);vm.runInContext(fs.readFileSync('web/sw.js','utf8'),env)
function request(path,extra={}){
 let result
 handlers.fetch({request:{method:'GET',url:path.startsWith('http')?path:'https://playlog.test'+path,headers:{has:()=>false},...extra},respondWith:p=>{result=p},waitUntil:p=>background.push(p)})
 return result
}
const flush=()=>Promise.all(background.splice(0))
async function soon(promise){
 let timer
 try{return await Promise.race([promise,new Promise((_,reject)=>{timer=setTimeout(()=>reject(Error('network blocked by cache write')),200)})])}
 finally{clearTimeout(timer)}
}
const lifecycle=name=>new Promise((resolve,reject)=>handlers[name]({waitUntil:p=>p.then(resolve,reject)}))
;(async()=>{
 await lifecycle('install')
 assert(['/', '/app.js','/core.js','/sync.js','/profile.js','/personal.js','/pages.js','/style.css'].every(path=>installed.includes(path)))
 await lifecycle('activate')
 assert.deepEqual(deleted,['playlog-shell-v14'])
 for(const [path,extra] of [['/events?after=0',{}],['/archive/info',{}],['/app.js?x=1',{}],['/app.js',{method:'POST'}],['/app.js',{headers:{has:k=>k==='Authorization'}}],['https://foreign.test/app.js',{}]])assert.equal(request(path,extra),undefined)
 assert.equal(networkCalls,0)
 assert.equal(await request('/app.js'),response)
 await flush()
 assert.equal(cached.length,1)
 assert.equal(opened.at(-1),'playlog-shell-v23')
 let release;writeHold=new Promise(r=>release=r)
 assert.equal(await soon(request('/app.js')),response,'network response is not delayed by a pending cache write')
 assert.equal(cached.length,1)
 release();await flush();writeHold=null
 assert.equal(cached.length,2)
 openFail=true
 assert.equal(await request('/app.js'),response,'cache open failure must not discard valid network response')
 await flush();openFail=false;putFail=true
 assert.equal(await request('/style.css'),response,'cache write error must not discard response')
 await flush();putFail=false
 response.redirected=true;const redirectBefore=cached.length
 assert.equal(await request('/app.js'),response);await flush()
 assert.equal(cached.length,redirectBefore)
 response.redirected=false;response.ok=false
 const before=opened.length
 assert.equal(await request('/app.js'),response,'HTTP error is not a successful shell update')
 await flush();assert.equal(opened.length,before)
 response.ok=true;networkFail=true
 assert.equal(await request('/app.js'),offline,'offline fallback must use this worker version')
 assert.equal(opened.at(-1),'playlog-shell-v23')
 matchFail=true
 assert.equal(await request('/app.js'),error)
 matchFail=false;openFail=true
 assert.equal(await request('/app.js'),error)
 await flush()
 console.log('PWA shell: allowlist, authenticated requests bypass, version-scoped cache, cache failure does not break live HTTP, offline fallback and cleanup')
})().catch(e=>{console.error(e);process.exitCode=1})

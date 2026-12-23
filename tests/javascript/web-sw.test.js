// Service worker cache generation and failure injection; not browser installation.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const handlers={},deleted=[],opened=[],cached=[],installed=[]
let networkFail=false,openFail=false,matchFail=false,missing=false,installFail=false,networkCalls=0,rootVersion='v34'
const response={ok:true,redirected:false,clone:()=>({text:async()=>'<html data-shell="'+rootVersion+'">'}),body:'fresh'},offline={body:'cached'},error={type:'error'}
const cache={
 async put(req,res){cached.push([req,res])},
 async match(req){if(matchFail)throw Error('cache error');return missing?undefined:offline},
 async addAll(files){if(installFail)throw Error('asset unavailable');installed.push(...files.map(r=>new URL(r.url).pathname+new URL(r.url).search))}
}
const env={URL,Request,Response:{error:()=>error},self:{location:{origin:'https://playlog.test'},addEventListener:(name,handler)=>{handlers[name]=handler}},
 caches:{open:async key=>{opened.push(key);if(openFail)throw Error('storage unavailable');return cache},
  keys:async()=>['playlog-shell-v23','playlog-shell-v33','unrelated','playlog-shell-v34'],delete:async key=>{deleted.push(key)},
  match:async()=>{throw Error('unscoped cache lookup')}
 },
 fetch:async()=>{networkCalls++;if(networkFail)throw Error('offline');return response}
}
vm.createContext(env);vm.runInContext(fs.readFileSync('web/sw.js','utf8'),env)
function request(path,extra={}){
 let result
 handlers.fetch({request:{method:'GET',url:path.startsWith('http')?path:'https://playlog.test'+path,headers:{has:()=>false},...extra},respondWith:p=>{result=p}})
 return result
}
const lifecycle=name=>new Promise((resolve,reject)=>handlers[name]({waitUntil:p=>p.then(resolve,reject)}))
;(async()=>{
 rootVersion='v35'
 await assert.rejects(lifecycle('install'),/generation mismatch/)
 assert.equal(cached.length,0);assert.equal(installed.length,0)
 rootVersion='v34';installFail=true
 await assert.rejects(lifecycle('install'),/asset unavailable/)
 assert.equal(cached.length,0)
 installFail=false;await lifecycle('install')
 assert(['/app.js','/core.js','/sync.js','/manifest-api.js','/local-tools.js','/miniapps.js','/profile.js','/personal.js','/recaps.js','/pages.js','/style.css'].every(path=>installed.includes(path+'?shell=v34')))
 assert.deepEqual(cached,[['/',response]])
 await lifecycle('activate')
 assert.deepEqual(deleted,['playlog-shell-v23','playlog-shell-v33'])
 const before=networkCalls
 for(const [path,extra] of [['/events?after=0',{}],['/archive/info',{}],['/app.js?x=1',{}],['/app.js',{}],['/app.js?shell=v33',{}],['/app.js?shell=v34',{method:'POST'}],['/app.js?shell=v34',{headers:{has:k=>k==='Authorization'}}],['https://foreign.test/app.js?shell=v34',{}]])assert.equal(request(path,extra),undefined)
 assert.equal(await request('/'),offline)
 assert.equal(await request('/app.js?shell=v34'),offline)
 assert.equal(networkCalls,before,'a cached generation must not refresh on navigation')
 assert.equal(opened.at(-1),'playlog-shell-v34')
 missing=true
 assert.equal(await request('/app.js?shell=v34'),response)
 assert.equal(cached.length,1,'a network fallback cannot mutate the installed generation')
 matchFail=true;assert.equal(await request('/style.css?shell=v34'),response)
 openFail=true;assert.equal(await request('/app.js?shell=v34'),response)
 networkFail=true;assert.equal(await request('/app.js?shell=v34'),error)
 openFail=false;matchFail=false;missing=false
 assert.equal(await request('/app.js?shell=v34'),offline)
 assert.equal(cached.length,1)
 // An old HTML shell loading the unversioned new app must stop before touching storage.
 const main={},add={}
 const stale={document:{currentScript:{src:'https://playlog.test/app.js'},documentElement:{dataset:{}},querySelector:s=>s==='main'?main:s==='#add'?add:{}},get localStorage(){throw Error('storage touched')}}
 assert.throws(()=>vm.runInNewContext(fs.readFileSync('web/app.js','utf8'),stale),/Incomplete PlayLog application shell/)
 assert.equal(add.disabled,true);assert(main.innerHTML.includes('需要更新'))
 console.log('PWA shell: complete installation, versioned allowlist, private bypass, cache-first isolation and fallback')
})().catch(e=>{console.error(e);process.exitCode=1})

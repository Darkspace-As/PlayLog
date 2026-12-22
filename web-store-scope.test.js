const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm')
const root={innerHTML:'',querySelector:()=>null},nav={hidden:false}
const env={
 document:{querySelector:s=>s==='#discoverPage'?root:s==='nav'?nav:null,hidden:false,addEventListener:()=>{}},
 localStorage:{key:'same-key'},setInterval:()=>{},scrollTo:()=>{},URLSearchParams,console,Date,Intl,
 activeArchive:'a'.repeat(32),archiveMismatch:false,state:{data:{}},esc:s=>String(s??''),fmt:()=>'',protectedHeaders:()=>({}),
 fetch:async()=>({ok:true,json:async()=>[]})
}
const run=s=>vm.runInContext(s,env)
vm.createContext(env);env.archiveCredential=()=>env.localStorage.key
 run(fs.readFileSync('web/discover.js','utf8'))
;(async()=>{
 run("ensureShopScope();shopState.mode='收藏';shopState.watches=[{appid:42,name:'private watch',region:'cn'}];shopState.alerts={unread:2,releases:[{name:'private alert'}]};paintShop()")
 assert(root.innerHTML.includes('private watch'))
 env.activeArchive='b'.repeat(32)
 run('paintShop()')
 assert(!root.innerHTML.includes('private watch'))
 assert.equal(run('shopState.alerts'),null);assert.equal(run('shopState.watches.length'),0)
 let release
 env.fetch=async()=>({ok:true,json:()=>new Promise(r=>{release=r})})
 const pending=run("shopAPI('/watch/list')")
 await new Promise(r=>setImmediate(r))
 env.activeArchive='c'.repeat(32);release([{name:'late private watch'}])
 await assert.rejects(pending,/连接已变更/)
 run('ensureShopScope()')
 env.archiveMismatch=true;run("shopState.id=1;paintShop()")
 assert(root.innerHTML.includes('档案连接已变更'));assert.equal(run('shopState.id'),null)
 env.archiveMismatch=false;run('ensureShopScope()')
 run("shopState.rating={checked:100,count:10,positive:8};shopState.recent={checked:200,count:4,positive:3};shopState.recentStale=true")
 const label=run('reviewFresh(shopState)')
 assert(label.includes('总体 · 更新于'));assert(label.includes('近30天 · 上次成功'))
 console.log('Web store archive scope, late response rejection and independent review freshness passed')
})().catch(e=>{console.error(e);process.exitCode=1})

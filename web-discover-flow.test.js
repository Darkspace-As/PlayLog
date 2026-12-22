// Async view-state fixtures, not Steam integration or browser layout evidence.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const root={innerHTML:'',querySelector:()=>null,contains:()=>true},nav={},listeners={},requests=[]
const env=vm.createContext({
 document:{querySelector:s=>s==='#discoverPage'?root:s==='nav'?nav:null,addEventListener:(kind,fn)=>{listeners[kind]=fn}},
 localStorage:{key:'fixture',shopRegion:'cn'},activeArchive:'one',archiveMismatch:false,
 state:{data:{}},setInterval(){},scrollTo(){},URLSearchParams,Intl,console,Date,
 esc:s=>String(s??'').replace(/[&<>"']/g,c=>'&#'+c.charCodeAt(0)+';'),protectedHeaders:()=>({}),fmt:()=>'',fetch:(path,options)=>new Promise(resolve=>requests.push({path,options,resolve}))
})
const run=s=>vm.runInContext(s,env)
env.archiveCredential=()=>env.localStorage.key
 run(fs.readFileSync('web/discover.js','utf8'))
const tick=()=>new Promise(r=>setImmediate(r))
const reply=(request,data,status=200)=>request.resolve({ok:status===200,status,json:async()=>data})
const game=(name,price)=>({id:12,name,price})
const click=(attrs={},dataset={})=>listeners.click({target:{closest:()=>({dataset,hasAttribute:a=>Boolean(attrs[a])})}})
const submit=q=>listeners.submit({target:{id:'shopSearch',elements:{q:{value:q}}},preventDefault(){}})
;(async()=>{
 const base=run('loadShop()');assert.match(root.innerHTML,/正在读取 Steam 数据/)
 assert.doesNotMatch(root.innerHTML,/暂无游戏/)
 reply(requests.shift(),{'热销':[game('CN title','CNY 20')],'特惠':[]});await base
 assert.match(root.innerHTML,/CN title/);assert.match(root.innerHTML,/该分类暂无游戏/);assert.match(root.innerHTML,/暂未提供此分类/)
 submit('first');const first=requests.shift()
 assert.doesNotMatch(root.innerHTML,/CN title/);assert.match(first.path,/region=cn&q=first/)
 listeners.input({target:{form:{id:'shopSearch'},name:'q',value:'draft <safe>'}})
 reply(first,{'搜索':[game('first result','CNY 10')]});await tick()
 assert.match(root.innerHTML,/first result/);assert.match(root.innerHTML,/value="draft &#60;safe&#62;"/)
 submit('old');const old=requests.shift();submit('new');const newer=requests.shift()
 reply(newer,{'搜索':[]});await tick();assert.match(root.innerHTML,/没有匹配的游戏/)
 reply(old,{'搜索':[game('late obsolete','CNY 99')]});await tick();assert.doesNotMatch(root.innerHTML,/late obsolete/)
 submit('regional');const cn=requests.shift();reply(cn,{'搜索':[game('CN only','CNY 88')]});await tick()
 listeners.change({target:{value:'jp',dataset:{},hasAttribute:a=>a==='data-shop-region'}})
 const jp=requests.shift();assert.match(jp.path,/region=jp&q=regional/);assert.doesNotMatch(root.innerHTML,/CN only/)
 reply(jp,null,429);await tick()
 assert.match(root.innerHTML,/Steam 请求较多/);assert.doesNotMatch(root.innerHTML,/没有匹配|CN only|显示 0/)
 await click({'data-shop-retry':true});const retry=requests.shift();reply(retry,{'搜索':[game('JP price','JPY 200')]});await tick()
 assert.match(root.innerHTML,/JP price/);assert.match(root.innerHTML,/日本 · 地区报价/)
 await click({'data-shop-clear':true});const clear=requests.shift();assert.match(clear.path,/q=$/);reply(clear,{'热销':[]});await tick()
 // A watched game can be in a different region without changing the browsing region.
 run("shopState.mode='收藏';shopState.loaded=true;shopState.watches=[{appid:12,name:'HK watch',region:'hk'}];paintShop()")
 const detail=run("openShop(12,'hk')");assert.equal(run('shopState.returnRegion'),'jp')
 for(const request of requests.splice(0))reply(request,request.path.startsWith('/store/details')?{...game('HK item','HKD 20'),shots:[]}:null)
 await tick()
 for(const request of requests.splice(0))reply(request,{entries:[],count:0});await detail
 await click({'data-shop-back':true});assert.equal(run('shopState.region'),'jp');assert.equal(env.localStorage.shopRegion,'jp')
 reply(requests.shift(),[]);await tick()
 // A delayed mark-read must never continue in another archive.
 run("shopState.mode='提醒';shopState.alerts={entries:[{id:1}],releases:[{id:2}],unread:1,releaseUnread:1};shopState.busy=false")
 const marking=click({'data-shop-seen':true});const marked=requests.shift();assert.equal(marked.path,'/watch/seen')
 env.activeArchive='two';run('ensureShopScope()');reply(marked,{});await marking
 assert.equal(requests.length,0);assert.equal(run('shopState.alerts'),null)
 console.log('Discover: loading/error/empty, draft, late search/region response, retry, regional watch return and archive-scoped mark-read passed')
})().catch(e=>{console.error(e);process.exitCode=1})

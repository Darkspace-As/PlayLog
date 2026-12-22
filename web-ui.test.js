// Presentation logic / state-machine fixtures. No browser or upstream data required.
const assert=require('assert'),fs=require('fs'),vm=require('vm')
const root={innerHTML:'',contains:()=>true,querySelector:()=>null}
const nav={hidden:false}
const listeners={}
const context=vm.createContext({
 document:{documentElement:{dataset:{},style:{setProperty(){}}},hidden:false,
  querySelector:s=>s==='#discoverPage'?root:s==='nav'?nav:null,
  addEventListener:(kind,fn)=>{(listeners[kind]??=[]).push(fn)}},
 localStorage:{key:'fixture'},setInterval:()=>{},scrollTo:()=>{},confirm:()=>true,
 URLSearchParams,Intl,console,Date,Math,Number,Set,JSON,
 esc:s=>String(s??'').replace(/[&<>"']/g,c=>'&#'+c.charCodeAt(0)+';'),
 protectedHeaders:(key,extra={})=>({Authorization:'Bearer '+key,'X-PlayLog-Archive':'a'.repeat(32),'X-PlayLog-Cursor':'0','X-PlayLog-Checkpoint':'0'.repeat(32),...extra}),
 state:{data:{}},total:()=>0,fmt:()=>'',gameIdentity:()=>({appID:()=>''}),
 fetch:async(path)=>({ok:true,json:async()=>path.startsWith('/store/details')?game:path.startsWith('/store/activity')?activity:path.startsWith('/watch/item')?null:path.startsWith('/store/reviews')?{entries:[],positive:90,count:100}:path.startsWith('/store/news')?{entries:[{title:'Update',source:'Steam',url:'https://store.steampowered.com/news/app/12',date:111,excerpt:'News'}],checked:123}:[]})
})
const game={id:12,name:'Fixture',image:'https://example.com/art',shots:[],price:'¥20',discount:20,genres:['RPG'],capabilities:['多人','在线多人'],description:'Intro',full_description:'Complete intro',release:'2024',developers:'Dev',publishers:'Publisher',systems:['Windows'],features:['Co-op'],languages:'Chinese',requirements:[['Windows','CPU']],achievement_total:10,metacritic:89,dlc:[2]}
const activity={players:100,peak24:350,peak7:500,checked:123,stale:false,history:[{stamp:100,players:40},{stamp:10000,players:100}]}
const run=source=>vm.runInContext(source,context)
;(async()=>{
 run(fs.readFileSync('web/theme.js','utf8'))
 assert.equal(run('appearance().mode'),'system')
 run("localStorage.plThemeMode='dark';localStorage.plThemeColor='violet';applyAppearance()")
 assert.equal(context.document.documentElement.dataset.appearance,'dark')
 assert.equal(context.document.documentElement.dataset.palette,'violet')
 assert(run('appearancePanel()').includes('液态模糊'))
 context.archiveCredential=()=>context.localStorage.key
 run(fs.readFileSync('web/discover.js','utf8'))
 await run('openShop(12)')
 assert(root.innerHTML.includes('在线多人'))
 assert(root.innerHTML.includes('Dev'))
 assert(root.innerHTML.includes('当前在线'))
 assert(root.innerHTML.includes('100'))
 assert(!root.innerHTML.includes('data-shop-follow disabled'))
 assert(nav.hidden)
 run("shopState.pane='数据';paintShop()")
 assert(root.innerHTML.includes('24小时采样峰值'))
 assert(root.innerHTML.includes('7天采样峰值'))
 assert(root.innerHTML.includes('SteamDB'))
 assert(root.innerHTML.includes('350'))
 assert(run('marketChart(shopState.players)').includes('M39.0')&&run('marketChart(shopState.players)').includes('M299.0'))
 run("shopState.subpage='完整简介';paintShop()")
 assert(root.innerHTML.includes('Complete intro'))
 assert(!root.innerHTML.includes('shopGallery'))
 run("shopState.subpage='游戏公告';paintShop()")
 await run('loadNews()')
 assert(root.innerHTML.includes('Update'))
 assert(root.innerHTML.includes('https://store.steampowered.com/news/app/12'))
 run("shopState.subpage='';shopState.pane='评测';paintShop()")
 assert(root.innerHTML.includes('评测数'))
 console.log('Web appearance, Steam detail, activity gaps, and secondary screens passed')
})().catch(e=>{console.error(e);process.exitCode=1})

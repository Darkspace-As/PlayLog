const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const read=f=>fs.readFileSync(f,'utf8')
const main={},storage={},answers=[]
const c=vm.createContext({TextEncoder,TextDecoder,console,localStorage:storage,sessionStorage:{},navigator:{},scrollTo(){},setInterval(){},
 document:{querySelector:s=>({main,nav:{},'#sync':{},'#editor':{elements:{account:{}}}}[s]||null),querySelectorAll:()=>[],addEventListener(){},documentElement:{dataset:{},style:{setProperty(){}}}},
 window:{addEventListener(){}},confirm:()=>true,alert:m=>{throw Error(m)},prompt:()=>answers.shift(),crypto:{randomUUID:()=>'fresh'}})
const run=s=>vm.runInContext(s,c)
for(const [,file] of read('web/index.html').matchAll(/src="\/(.+?\.js)\?shell=/g))run(read('web/'+file))
const click=dataset=>c.document.onclick({target:{closest:()=>({dataset,hasAttribute:()=>false})}})
const widget=(widget,card)=>click({widget,card})
const action=(recap,ref)=>click({recap,ref})
async function test(){
 run(`
 const stamp=new Date(2020,1,29)/1000
 const base={title:'Secret <game>',platform:'Steam',appId:'5',device:'Desk',account:'private',note:'my note',achievement:'private badge',rev:0}
 const a={...base,id:'a',start:stamp-60,end:stamp+120}
 const b={...base,id:'b',start:stamp,end:stamp+180,account:'other'}
 const g={...base,id:'g',title:'Merged',platform:'GOG',appId:'7',kind:'library',start:0,end:0}
 const f={...g,id:'f',title:'Favorite',appId:'8'}
 state.data={a,b,g,f}
 state.personalProfiles=[{identity:personalIdentity(a),status:'未玩',collections:[],challenges:[]},
  {identity:personalIdentity(g),status:'在玩',collections:['待玩'],challenges:[]},
  {identity:personalIdentity(f),status:'未设置',favorite:true,collections:[],challenges:[]}]
 draw()
 `)
 assert.equal(run('backlogCount()'),2)
 run("state.localGroups={groups:[{id:'combined',title:'Both',members:[a,g]}]};draw()")
 assert.equal(run('backlogCount()'),1)
 widget('edit');widget('add','builtin.next');assert.match(main.innerHTML,/Both/)
 run("state={...state,personalProfiles:[],localGroups:{groups:[]}}")
 widget('size','builtin.next');assert.doesNotMatch(main.innerHTML,/Both/)
 widget('cancel')
 run("state.personalProfiles=[{identity:personalIdentity(a),status:'未玩',collections:[],challenges:[]}];state.localGroups={groups:[{id:'combined',title:'Both',members:[a,g]}]};draw()")
 const initial=run('JSON.stringify(state)')
 const app=c.validateTool(read('miniapps/examples/backlog.json'))
 const tool={app,enabled:true,grant:'library.backlog'}
 assert.match(c.toolPanel(tool,()=>{throw Error('should not compute week')},false),/1 款/)
 tool.grant=null;assert.equal(c.toolPanel(tool,()=>{},false),'')
 assert.equal(run("anniversaryRows([a,b,g],new Date(2024,1,29))[0].seconds"),180)
 assert.equal(run("anniversaryRows([a,b],new Date(2024,2,1)).length"),0)
 assert.match(run("monthPanel([a,b],new Date(2020,1,29))"),/2 月回顾/)
 assert.match(c.releaseLabel('2026年3月9日',new Date(2026,2,8)),/还有 1 天/)
 assert.equal(c.releaseLabel('2026-02-30'),'2026-02-30')
 assert.equal(c.releaseLabel('Coming soon'),'Coming soon')
 widget('edit')
 for(const id of ['next','month','memories','market','continue'])widget('add','builtin.'+id)
 widget('save')
 assert.match(main.innerHTML,/继续上一次/);assert.match(main.innerHTML,/那年今天/)
 assert.match(main.innerHTML,/价格与发售/);assert.match(main.innerHTML,/今晚玩什么/)
 action('template','a');assert.equal(storage[run('templateKey()')],'["a"]')
 run('let captured;edit=x=>captured=x')
 action('again','a')
 assert.equal(run('captured.account'),'')
 assert.equal(run('captured.id'),'fresh')
 assert.equal(run('captured.note||captured.achievement'),undefined)
 assert.equal(run('captured.appId'),'5')
 answers.push('Chapter 1','Resume here','Chapter 2','Next')
 action('run','a');action('finish','a');action('run','a')
 assert.equal(run('readRuns(a).runs.length'),2)
 assert.equal(run('readRuns(a).runs[0].goal'),'Chapter 1')
 run("activeArchive='a'.repeat(32)")
 assert.equal(run('readRuns(a).runs.length'),0);assert.equal(run('templates().ids.length'),0)
 run("activeArchive=''")
 const pack=c.layoutPackage([{id:'local.private',visible:true,size:'wide'},{id:'builtin.month',visible:false,size:'compact',note:'private'}])
 assert.equal(JSON.stringify(pack),'{"schema":1,"page":"today","items":[{"id":"builtin.month","size":"compact","visible":false}]}')
 widget('edit')
 await c.loadLayout({size:100,text:async()=>JSON.stringify(pack)})
 assert.equal(run('homeDraft.items.length'),1);widget('cancel')
 const report=run("report([a,b],2020,null,[a,b])")
 assert.equal(report.ranking[0].title,'Both');report.ranking[0].title='Secret <game>'
 const svg=c.yearImage(2020,report,Array(12).fill(0))
 assert.doesNotMatch(svg,/Secret|private|my note|Steam|Desk|<image|https:/)
 assert.match(c.yearImage(2020,report,Array(12).fill(0),true),/Secret &#60;game&#62;/)
 assert.equal(run('JSON.stringify(state)'),initial)
 run("state.queue={a};conflictViews.set('a',{row:a,scope:'',remote:{...a,note:'server <draft>'}})")
 assert.match(run("comparePending('a',409)"),/server &#60;draft&#62;/)
 assert.match(run("comparePending('a',400)"),/修正输入/)
 run('resetRecaps()');assert.doesNotMatch(run("comparePending('a',409)"),/draft/)
 console.log('M7: merged backlog, scopes, reminders, recaps, private exports, repeat, replay history, conflict comparison')
}
(process.argv.includes("--performance")?Promise.resolve().then(benchmarkCards):test()).catch(e=>{console.error(e);process.exitCode=1})

// Optional fixed archive. The VM measures scripting, not DOM or rendering cost.
function benchmarkCards(){
 c.performance=require('node:perf_hooks').performance
 run(`
 resetRecaps();state=blankArchive();tab=0
 const fixed=new Date(2026,11,22,12).getTime()/1000
 const baseDate=Date
 Date=class extends baseDate{
  constructor(...args){if(args.length)super(...args);else super(fixed*1000)}
  static now(){return fixed*1000}
 }
 for(let i=0;i<10000;i++){
  const start=fixed-((i*2718281)%(366*86400))-7200
  state.data['t'+i]={id:'t'+i,title:'Fixture '+i%240,platform:'PC',device:'Desktop',appId:String(i%240+1),start,end:start+1800,rev:0}
 }
 for(const count of [0,3,10]){
  const items=[...defaultHome(),...Array.from(recapCards.keys(),id=>({id,visible:true,size:'wide'}))].slice(0,count)
  localStorage[homeKey()]=JSON.stringify({schema:1,page:'today',revision:1,items})
  homeDraft=null
  const t0=performance.now();draw()
  const first=performance.now()-t0
  editHome('edit')
  const samples=[]
  for(let n=0;n<20;n++){
   const start=performance.now()
   if(count)editHome('size',items[0].id)
   else draw()
   samples.push(performance.now()-start)
  }
  samples.sort((x,y)=>x-y)
  console.log('VM widgets',count,'first ms',first.toFixed(1),'redraw P95 ms',samples[18].toFixed(1))
 }
 `)
}

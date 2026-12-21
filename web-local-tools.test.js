// Execute the deployed script order twice to cover cold local reuse.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const read=path=>fs.readFileSync(path,'utf8')
assert.equal(read('web/manifest-api.js'),read('miniapps/core.js'),'sync the API 1 runtime copy before shipping')
const sample=JSON.parse(read('miniapps/examples/week.json'))
const raw=JSON.stringify,store={},alerts=[]
const scripts=[...read('web/index.html').matchAll(/src="\/(.+?\.js)\?shell=/g)].map(m=>m[1])
function start(){
 const main={},nav={},sync={}
 const context=vm.createContext({
  URL,AbortController,setTimeout,clearTimeout,TextEncoder,TextDecoder,console,localStorage:store,sessionStorage:{},navigator:{},scrollTo(){},setInterval(){},
  document:{querySelector:s=>({main,nav,'#sync':sync,'#editor':{}}[s]||null),querySelectorAll:()=>[],addEventListener(){},
   documentElement:{dataset:{},style:{setProperty(){}}}},
  window:{addEventListener(k,f){this[k]=f}},alert:m=>alerts.push(m),confirm:()=>true
 })
 const run=s=>vm.runInContext(s,context)
 for(const script of scripts)run(read('web/'+script))
 const click=dataset=>context.document.onclick({target:{closest:()=>({dataset,hasAttribute:()=>false})}})
 const tools=()=>{click({tab:'3'});click({profilePane:'tools'})}
 const act=(tool,toolId='')=>click({tool,toolId})
 const preview=app=>{
  const bytes=Buffer.from(typeof app==='string'?app:raw(app))
  return context.previewTool({size:bytes.length,name:'<x>.json',arrayBuffer:async()=>bytes})
 }
 return {run,act,tools,context,preview,click,match:re=>assert.match(main.innerHTML,re),missing:re=>assert.doesNotMatch(main.innerHTML,re)}
}
async function test(){
 const {run,act,tools,context,preview,click,match,missing}=start()
 const key=run('toolKey()'),layout=run('homeKey()'),state=run('JSON.stringify(state)')
 tools();match(/选择清单/)
 run("let example;download=body=>{example=validateTool(body)}")
 act('sample');assert.equal(run('example.id'),'mygames.weekend')
 assert.deepEqual(JSON.parse(run('JSON.stringify(example)')),JSON.parse(read('miniapps/examples/footprint.json')))
 for(const bad of ['{',' '.repeat(8193),{...sample,id:'builtin.fake'},{...sample,script:'bad'},
  {...sample,cards:[{label:'bad',metric:'unknown'}]},JSON.parse(read('miniapps/examples/backlog.json'))]){
  await preview(bad);assert.match(alerts.pop(),/无法预览/);assert.equal(store[key],undefined)
 }
 process.env.TZ='America/New_York'
 const fixtures=JSON.parse(read('miniapps/contract.json'))
 for(const [url,expected] of fixtures.links){
  if(expected)assert.equal(context.githubManifestURL(url),expected)
  else assert.throws(()=>context.githubManifestURL(url))
 }
 for(const [name,valid] of Object.entries(fixtures.samples)){
  const load=()=>context.validateTool(read('miniapps/examples/'+name))
  if(valid)assert(load());else assert.throws(load)
 }
 for(const bad of fixtures.invalid)assert.throws(()=>context.validateTool(raw(bad)))
 for(const week of fixtures.weeks){
  const rows=week.spans.map(([a,b])=>({start:Date.parse(a)/1000,end:Date.parse(b)/1000}))
  const values=context.miniMetrics(()=>context.todaySummary(rows,new Date(week.anchor)))
  assert.equal(values['week.minutes'],week.minutes)
  assert.equal(values['week.activeDays'],week.days)
 }
 const payload=new Uint8Array(8192)
 payload.fill(32);payload.set(Buffer.from(raw(sample)))
 context.fetch=async()=>new Response(payload)
 assert.equal((await context.fetchToolBytes(fixtures.links[0][1])).byteLength,8192)
 context.fetch=async()=>new Response(new ReadableStream({start(c){c.enqueue(payload);c.enqueue(new Uint8Array([1]));c.close()}}))
 await assert.rejects(context.fetchToolBytes(fixtures.links[0][1]),/8192/)
 const input={value:fixtures.links[0][0]},query=context.document.querySelector
 context.document.querySelector=s=>s==='#toolURL'?input:query(s)
 let calls=0
 context.fetch=async(url,options)=>{
  calls++
  assert.equal(url,fixtures.links[0][1])
  assert.equal(options.credentials,'omit');assert.equal(options.redirect,'error')
  assert.equal(options.referrerPolicy,'no-referrer');assert.equal(options.headers,undefined)
  return new Response(raw(sample))
 }
 await context.previewGitHub();match(/GitHub · https:/);match(/确认安装/);assert.equal(store[key],undefined)
 act('cancel');input.value=fixtures.links[4][0];await context.previewGitHub()
 assert.match(alerts.pop(),/公开 GitHub/);assert.equal(calls,1)
 input.value=fixtures.links[0][0]
 for(const response of [new Response('missing',{status:404}),new Response('x'.repeat(8193)),new Response('not json')]){
  context.fetch=async()=>response
  await context.previewGitHub();assert.match(alerts.pop(),/无法预览/);assert.equal(store[key],undefined)
 }
 let complete
 context.fetch=()=>new Promise(resolve=>{complete=resolve})
 const late=context.previewGitHub()
 await preview({...sample,name:'wins'})
 complete(new Response(raw(sample)));await late;match(/wins/);act('cancel')
 const first={...sample,name:'Test " &',cards:sample.cards.slice(0,1)}
 await preview(first);match(/285 分钟/);missing(/<x>|4 天/)
 act('cancel');assert.equal(store[key],undefined)
 await preview(first);act('install');match(/已停用 · 未授权/)
 const entry=()=>JSON.parse(store[key]).entries[0]
 assert.equal(entry().enabled,false);assert.equal(entry().grant,null)
 act('enable');missing(/miniStats/);act('grant');match(/0 分钟/);missing(/0 天/)
 act('pin');match(/local|demo.week/);match(/0 分钟/)
 const pinned=store[layout]
 const cold=start();cold.match(/0 分钟/);cold.match(/demo.week/)
 act('open',first.id);act('pin');assert.equal(store[layout],pinned)
 click({widget:'edit'});missing(/aria-label="Test " /);click({widget:'toggle',card:'local.demo.week'});click({widget:'save'})
 missing(/demo.week/);tools();act('open',first.id);act('pin');match(/demo.week/)
 act('open',first.id)
 await preview(first);assert.match(alerts.pop(),/已安装/)
 const v2={...sample,version:2}
 await preview(v2);match(/新增 七天活跃天数/);const before=store[key]
 context.localStorage=new Proxy(store,{set(){throw Error('quota')}})
 act('install');assert.equal(store[key],before);assert.match(alerts.pop(),/未能保存/)
 context.localStorage=store;act('install')
 assert.equal(entry().grant,null);missing(/miniStats/);match(/已启用 · 未授权/)
 act('grant');match(/0 天/)
 await preview(first);assert.match(alerts.pop(),/降级/)
 await preview({...first,version:3});act('install')
 assert.equal(entry().grant,'week.minutes');match(/0 分钟/);missing(/0 天/)
 act('disable');missing(/miniStats/);act('enable');match(/0 分钟/)
 act('revoke');missing(/miniStats/);act('grant')
 const other={...sample,id:'another.week'}
 await preview(other);act('install');assert.equal(JSON.parse(store[key]).entries.length,2)
 act('list');act('open',first.id)
 const prior=store[layout];context.confirm=()=>false;act('remove');assert.equal(store[layout],prior)
 context.confirm=()=>true
 const oldLayout=store[layout]
 context.localStorage=new Proxy(store,{set(t,k,v){if(k===key)throw Error('quota');t[k]=v;return true}})
 act('remove');assert.equal(store[layout],oldLayout);assert.match(alerts.pop(),/未能保存/)
 context.localStorage=store;act('remove')
 assert.equal(entry().app.id,other.id);assert.equal(JSON.parse(store[key]).entries.length,1)
 assert(!store[layout].includes('local.demo.week'))
 assert.equal(run('JSON.stringify(state)'),state)
 await preview(first);store[key]+=' ';act('install');assert.match(alerts.pop(),/设置已变化/)
 let settle
 const pending=context.previewTool({size:100,name:'old.json',arrayBuffer:()=>new Promise(done=>{settle=done})})
 run("activeArchive='b'.repeat(32);draw()");settle(Buffer.from(raw(sample)));await pending
 missing(/确认安装|another.week/)
 assert.equal(store[run('toolKey()')],undefined)
 run("activeArchive='';draw()");match(/another.week/)
 store[key]='{';context.window.storage({key});match(/已暂停本地工具/);assert.equal(store[key],'{')
 assert.deepEqual(alerts,[])
 console.log('Local JSON + GitHub: links, bounded stream, DST, preview, rejection, scoped install, cold reopen, grants, upgrade, rollback, uninstall and late reads')
}
test().catch(e=>{console.error(e);process.exitCode=1})

const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const host={innerHTML:'',textContent:''},main={innerHTML:''},nav={innerHTML:'',hidden:false}
const env={
 document:{querySelector:s=>({'main':main,'nav':nav,'#editor':{},'#sync':{},'dialog':{},'#librarySources':host}[s]||null),querySelectorAll:()=>[],addEventListener:()=>{}},
 localStorage:{},sessionStorage:{},navigator:{},window:{addEventListener:()=>{}},setInterval:()=>{},scrollTo:()=>{},console,alert:()=>{},confirm:()=>true,
 crypto:{randomUUID:()=>'id'},fetch:async()=>({ok:true,json:async()=>[
  {platform:'Epic',account:'<script>not markup</script>',source:'web-login',games:205,synced:1700000000},
  {platform:'Amazon Games',account:'PC',source:'heroic',games:10,synced:1700000001},
  {platform:'GOG',account:'GOG:fixture',source:'gog-public',profile:'Fixture',games:25,synced:1700000001}
 ]})
}
vm.createContext(env)
const run=source=>vm.runInContext(source,env)
run("function playlogIcon(){return ''}")
for(const file of ['identity','stats','core','sync','personal','profile','pages','app'])run(fs.readFileSync('web/'+file+'.js','utf8'))
;(async()=>{
 run("localStorage.key='fixture';activeArchive='a'.repeat(32);state.proof=zeroProof()")
 await run('showLibrarySources()')
 assert(host.innerHTML.includes('205 个条目'))
 assert(host.innerHTML.includes('Amazon Games'))
 assert(host.innerHTML.includes('在电脑端更新'))
 assert(host.innerHTML.includes('在 iPhone 重新登录更新'))
 assert(host.innerHTML.includes('非持续授权'))
 assert(host.innerHTML.includes('公开游戏与时长'))
 assert(host.innerHTML.includes('data-gog-profile="Fixture"'))
 assert(!host.innerHTML.includes('<script>'))
 const previous=host.innerHTML
 env.fetch=async()=>{env.localStorage.key='new key';return {ok:true,json:async()=>[]}}
 await run('showLibrarySources()')
 assert.equal(host.innerHTML,previous)
 env.fetch=async()=>({ok:false})
 await run('showLibrarySources()')
 assert(host.textContent.includes('暂未确认'))
 console.log('Web imported libraries, source labels, escaping, and connection change passed')
})().catch(e=>{console.error(e);process.exitCode=1})

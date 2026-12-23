const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const host={innerHTML:'',textContent:''},main={innerHTML:''},nav={innerHTML:'',hidden:false}
const env={
 document:{querySelector:s=>({'main':main,'nav':nav,'#editor':{},'#sync':{},'dialog':{},'#steamLinks':host}[s]||null),querySelectorAll:()=>[],addEventListener:()=>{}},
 localStorage:{},sessionStorage:{},navigator:{},window:{addEventListener:()=>{}},setInterval:()=>{},scrollTo:()=>{},console,alert:()=>{},confirm:()=>true,
 crypto:{randomUUID:()=>'id'}
}
vm.createContext(env)
const run=source=>vm.runInContext(source,env)
run("function playlogIcon(){return ''}")
for(const file of ['identity','stats','core','sync','personal','profile','pages','app'])run(fs.readFileSync('web/'+file+'.js','utf8'))
;(async()=>{
 run("localStorage.key='fixture';activeArchive='a'.repeat(32);state.proof=zeroProof()")
 let statusCalls=0,code=404
 env.fetch=async path=>{
  if(path.includes('/status?')){statusCalls++;return {ok:false,status:code}}
  return {ok:true,json:async()=>[]}
 }
 const start=()=>run("sessionStorage.steamAttempt='fixture-attempt';sessionStorage.steamDeadline=String(Date.now()+600000)")
 start();await run('showAccounts()')
 assert.equal(env.sessionStorage.steamAttempt,undefined)
 assert(host.innerHTML.includes('已失效'))
 start();code=502;await run('showAccounts()')
 assert.equal(env.sessionStorage.steamAttempt,'fixture-attempt')
 assert(host.innerHTML.includes('暂不可读取'))
 run("sessionStorage.steamDeadline=String(Date.now()-1)")
 const prior=statusCalls;await run('showAccounts()')
 assert.equal(statusCalls,prior);assert.equal(env.sessionStorage.steamAttempt,undefined)
 assert(host.innerHTML.includes('超时'))
 env.fetch=async()=>{run("activeArchive='b'.repeat(32)");return {ok:true,json:async()=>[]}}
 await assert.rejects(run("steamAPI('accounts')"),/连接已变更/)
 console.log('Web login terminal status, deadline, retry and archive switch passed')
})().catch(e=>{console.error(e);process.exitCode=1})

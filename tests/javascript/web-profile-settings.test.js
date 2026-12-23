// Profile status, owner/read-only authorization and delayed response fixtures.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const main={innerHTML:''},nav={},status={textContent:'本机'},fields={},handlers={},requests=[],alerts=[]
const env=vm.createContext({
 document:{querySelector:s=>({main,nav,'#sync':status,'#editor':{}}[s]||fields[s]||null),querySelectorAll:()=>[],addEventListener:(kind,fn)=>(handlers[kind]??=[]).push(fn)},
 localStorage:{},sessionStorage:{},navigator:{clipboard:{writeText:async()=>{}}},window:{addEventListener(){}},setInterval(){},scrollTo(){},console,alert:m=>alerts.push(m),confirm:()=>true,
 fetch:(path,options)=>new Promise(resolve=>requests.push({path,options,resolve})),URL,crypto:{randomUUID:()=> 'fixture'}
})
const run=s=>vm.runInContext(s,env)
run("function playlogIcon(){return ''}")
for(const f of ['identity','stats','core','sync','personal','profile','pages','app'])run(fs.readFileSync('web/'+f+'.js','utf8'))
const A='a'.repeat(32),B='b'.repeat(32),token='pld_'+'x'.repeat(43)
const tick=()=>new Promise(r=>setImmediate(r))
function reply(r,data,status=200){r.resolve({ok:status===200,status,json:async()=>data})}
const clickDevice=(id,dataset={})=>handlers.click.find(fn=>fn.toString().includes('issueDevice'))({target:{closest:s=>s==='button'?{id,dataset}:null}})
;(async()=>{
 run('tab=3;draw()');assert.match(main.innerHTML,/本机档案/);assert.match(main.innerHTML,/备份与导出/)
 run("profilePane='sync';draw()");assert.match(main.innerHTML,/type="password"/);assert.doesNotMatch(main.innerHTML,/id="stop"/)
 run("profilePane='backup';draw()");assert.match(main.innerHTML,/不是完整服务器备份/);assert.match(main.innerHTML,/id="json"/)
 assert.equal(env.localStorage.playlogLocal,undefined)
 run(`localStorage.key='private-key';activeArchive='${A}';state.proof=zeroProof();profilePane='sync';draw()`)
 assert.match(main.innerHTML,/服务器档案/);assert.match(main.innerHTML,/id="stop"/);assert.doesNotMatch(main.innerHTML,/private-key/)
 fields['#profileSyncSummary']={innerHTML:''};run('state.queue.example={};state.conflicts={example:409};paintProfileSync()')
 assert.match(fields['#profileSyncSummary'].innerHTML,/<strong>1<\/strong><small>待上传/)
 delete fields['#profileSyncSummary']
 run('state.queue={};state.conflicts={};profilePane="devices"')
 const host=fields['#deviceAccess']={innerHTML:'',textContent:''},issued=fields['#issuedDevice']={innerHTML:''};fields['#deviceName']={value:'Fixture device'}
 let pending=run('showDevices()');reply(requests.shift(),{owner:false});await pending
 assert.match(host.textContent,/独立授权设备/);assert.equal(requests.length,0)
 pending=run('showDevices()');reply(requests.shift(),{owner:true});await tick()
 reply(requests.shift(),[{id:'9'.repeat(32),name:'<device>',seen:0,revoked:0}]);await pending
 assert.match(host.innerHTML,/&#60;device&#62;/);assert.match(host.innerHTML,/生成新设备连接码/)
 // Delayed issue body must not inject the token in another archive, even if key repeats.
 pending=clickDevice('issueDevice');const first=requests.shift()
 assert.equal(first.path,'/devices/issue');assert.equal(JSON.parse(first.options.body).name,'Fixture device')
 await clickDevice('issueDevice');assert.equal(requests.length,0)
 let release
 first.resolve({ok:true,status:200,json:()=>new Promise(r=>{release=r})});await tick()
 run(`activeArchive='${B}';connectionEpoch++`);release({token});await pending
 assert.equal(issued.innerHTML,'');assert.equal(requests.length,0)
 // A successful issuance keeps the code separate from list repaint and never persists it.
 run(`activeArchive='${A}';connectionEpoch++`)
 pending=clickDevice('issueDevice');reply(requests.shift(),{token});await tick()
 assert.match(issued.innerHTML,new RegExp(token))
 reply(requests.shift(),{owner:true});await tick();reply(requests.shift(),[]);await pending
 assert.match(issued.innerHTML,new RegExp(token));assert.doesNotMatch(JSON.stringify(env.localStorage),new RegExp(token))
 fields['#deviceToken']={value:token};env.confirm=()=>false;assert.equal(run('allowSettingsLeave()'),false)
 env.confirm=()=>true;assert.equal(run('allowSettingsLeave()'),true);delete fields['#deviceToken']
 await clickDevice('hideDeviceToken');assert.equal(issued.innerHTML,'')
 // GOG requests send only the public identifier and preserve archive scope.
 const clickGOG=(id,dataset={})=>handlers.click.find(fn=>fn.toString().includes('/gog/public/import'))({target:{closest:s=>s==='button'?{id,dataset}:null}})
 run("profilePane='gogPublic'")
 fields['#gogProfile']={value:'https://www.gog.com/u/fixture'}
 const gogStatus=fields['#gogStatus']={textContent:''}
 pending=clickGOG('gogImport');const gog=requests.shift()
 assert.equal(gog.path,'/gog/public/import')
 assert.deepEqual(JSON.parse(gog.options.body),{profile:'https://www.gog.com/u/fixture'})
 await clickGOG('gogImport');assert.equal(requests.length,0)
 reply(gog,{},502);await pending
 assert.match(gogStatus.textContent,/原记录保留/)
 pending=clickGOG('gogImport');const staleGOG=requests.shift()
 run(`activeArchive='${B}';connectionEpoch++`)
 reply(staleGOG,{games:2,withMinutes:1});await pending
 assert.equal(requests.length,0)
 run(`activeArchive='${A}';connectionEpoch++`)
 const savedSync=run('sync');env.savedSync=savedSync;run('sync=async()=>{}')
 pending=clickGOG('gogImport');reply(requests.shift(),{games:2,withMinutes:1});await pending
 assert.match(gogStatus.textContent,/已同步 2 款，1 款提供时长/)
 run('sync=savedSync')
 // A delayed Steam status must not clear a new attempt or mutate another archive.
 fields['#steamLinks']={innerHTML:'',textContent:''}
 run("sessionStorage.steamAttempt='old-attempt';sessionStorage.steamDeadline=String(Date.now()+60000)")
 pending=run('showAccounts()');const old=requests.shift()
 run(`activeArchive='${B}';connectionEpoch++;sessionStorage.steamAttempt='new-attempt'`)
 reply(old,{state:'success',games:1});await pending
 assert.equal(env.sessionStorage.steamAttempt,'new-attempt');assert.equal(requests.length,0)
 // Scope is checked after parsing even a failure body; stale 412 must not pause new archive.
 pending=run("deviceAPI('/me')");const error=requests.shift();let fail
 error.resolve({ok:false,status:412,json:()=>new Promise(r=>{fail=r})});await tick()
 run(`activeArchive='${A}';connectionEpoch++`);fail({error:'history_changed'})
 await assert.rejects(pending,/连接已变更/);assert.equal(run('archiveMismatch'),false)
 pending=run("deviceAPI('/me')");reply(requests.shift(),{error:'history_changed'},412)
 await assert.rejects(pending,/档案连接已变更/);assert.equal(run('historyMismatch'),true)
 assert.match(host.textContent,/同步保护/)
 assert.equal(run("validSessionDraft({title:'A',platform:'Steam',device:'PC',start:1,end:2})"),true)
 assert.equal(run("validSessionDraft({title:'A',platform:'Steam',device:'PC',start:NaN,end:2})"),false)
 assert.equal(run("validSessionDraft({title:'A',platform:'Steam',device:'PC',start:-1,end:2})"),false)
 assert.throws(()=>run("validateBundleReceipt({profilesAdded:1,profilesRetained:1,shelvesAdded:0,shelvesRetained:0},{profiles:[{}],shelves:[]})"))
 // A missing shell dependency stops boot before migrating or touching storage.
 const incomplete={main:{innerHTML:''},add:{disabled:false},localStorage:{playlog:'legacy'}}
 const minimal={document:{querySelector:s=>s==='main'?incomplete.main:s==='#add'?incomplete.add:null},localStorage:incomplete.localStorage}
 assert.throws(()=>vm.runInNewContext(fs.readFileSync('web/app.js','utf8'),minimal),/Incomplete PlayLog/)
 assert.equal(incomplete.localStorage.playlog,'legacy');assert.equal(incomplete.localStorage.playlogScoped,undefined)
 assert.equal(incomplete.add.disabled,true);assert.match(incomplete.main.innerHTML,/需要更新 PlayLog/)
 console.log('Settings: private scope status, owner role, issue dedupe, delayed token/login/412, leave confirmation, draft and bundle receipt passed')
})().catch(e=>{console.error(e);process.exitCode=1})

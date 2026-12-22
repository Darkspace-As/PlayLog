// Game detail and personal-profile behavior fixtures; no real browser/account.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const main={innerHTML:''},nav={innerHTML:'',hidden:false},syncLabel={},handlers={}
let fields={},confirmLeave=false,confirmations=0,alerts=[]
const env={document:{querySelector:s=>({main,nav,'#editor':{},'#sync':syncLabel,dialog:{}}[s]||fields[s]||null),querySelectorAll:()=>[],addEventListener(){}},
 localStorage:{},sessionStorage:{},navigator:{},window:{addEventListener:(n,cb)=>{handlers[n]=cb},removeEventListener:(n,cb)=>{if(handlers[n]===cb)delete handlers[n]}},
 setInterval(){},scrollTo(){},alert:m=>alerts.push(m),confirm:()=>{confirmations++;return confirmLeave},crypto:{randomUUID:()=>'f'.repeat(32)},console}
vm.createContext(env)
const run=code=>vm.runInContext(code,env)
run("function playlogIcon(){return ''}")
for(const script of ['identity','stats','core','sync','personal','profile','pages','app'])run(fs.readFileSync('web/'+script+'.js','utf8'))
const old=new Date();old.setDate(old.getDate()-2);old.setHours(12,34,56,0)
const completed=old.getTime()/1000
run(`localStorage.key='fixture';activeArchive='a'.repeat(32);state.proof=zeroProof()
state.data={
 a:{id:'a',title:'Same <game>',platform:'Steam',appId:'101',account:'76561198000000001',kind:'library',minutes:120,start:0,end:0,rev:0},
 b:{id:'b',title:'Same <game>',platform:'Steam',appId:'101',account:'76561198000000002',kind:'library',minutes:30,start:0,end:0,rev:0},
 c:{id:'c',title:'Same <game> DLC',platform:'Steam',appId:'102',account:'76561198000000001',kind:'library',minutes:15,start:0,end:0,rev:0},
 d:{id:'d',title:'GOG alias',platform:'GOG',appId:'g1',account:'<alias>',kind:'library',start:0,end:0,rev:0},
 e:{id:'e',title:'Same <game>',platform:'Steam',appId:'101',start:${completed},end:${completed+3600},rev:0,device:'PC'},
 f:{id:'f',title:'GOG alias',platform:'GOG',appId:'g1',start:${completed+1800},end:${completed+5400},rev:0,device:'PC'}
};state.groups={revision:1,groups:[{id:'joined',title:'Merged <safe>',members:[{platform:'Steam',appId:'101'},{platform:'Steam',appId:'102'},{platform:'GOG',appId:'g1'}]}]}
state.steamActivity=[{uid:'76561198000000001',synced:0,failed:1,automatic:1,entries:[{appId:'101',minutes:0,recentMinutes:0,lastPlayed:null}]}]
state.personalProfiles=[{...profileFor(personalIdentity(state.data.a)),revision:'1'.repeat(32),status:'通关',completedAt:${completed},note:'original'}]
tab=1;detail='group:joined';draw()`)
assert.equal(nav.hidden,true)
assert.match(main.innerHTML,/Merged &#60;safe&#62;/)
assert.match(main.innerHTML,/PlayLog 实际记录<\/small><strong>1h 30m/)
assert.match(main.innerHTML,/平台累计（最长）<\/small><strong>0h 30m/)
assert.match(main.innerHTML,/不与实际记录相加/)
assert.match(main.innerHTML,/Steam 账号尾号 000001/)
assert.match(main.innerHTML,/Steam 账号尾号 000002/)
assert.doesNotMatch(main.innerHTML,/2h 0m/) // current zero, not stale 120 min
assert.match(main.innerHTML,/同步时间未提供/)
assert.match(main.innerHTML,/&#60;alias&#62;/)
assert.equal((main.innerHTML.match(/data-open-store=/g)||[]).length,2)
assert.equal(run('personalVersions(Object.values(state.data)).length'),3)
run("personalChoice=personalKey(personalIdentity(state.data.a))")
assert.equal(run("detailRecordSeed(Object.values(state.data)).account"),'')
assert.equal(run("detailRecordSeed(Object.values(state.data)).appId"),'101')
run("personalChoice=personalKey(personalIdentity(state.data.d))")
assert.equal(run("detailRecordSeed(Object.values(state.data)).account"),'<alias>')
assert.equal(run("detailRecordSeed(Object.values(state.data)).appId"),'g1')
assert.match(run("metadataPanel(Object.values(state.data))"),/GOG · GOG alias · g1/)
run("personalChoice=personalKey(personalIdentity(state.data.a))")
const message={},fieldset={},summary={},challengeCount={},challengeInput={value:''}
const checkbox={checked:true},challengeTitle={value:'Challenge <safe>'}
const challenge={dataset:{challenge:'c1',done:''},querySelector:s=>s==='input[type=hidden]'?challengeTitle:checkbox}
const form={dataset:{key:run('personalChoice'),revision:'1'.repeat(32),dirty:'0'},
 elements:{status:{value:'通关'},rating:{value:'8'},favorite:{checked:true},collections:{value:'tag，tag'},note:{value:'new note'},completed:{value:run('local('+completed+').slice(0,10)')}},
 querySelector:s=>({'#personalMessage':message,'#personalFields':fieldset,'#newChallenge':challengeInput,'#personalChallengeCount':challengeCount}[s]),
 querySelectorAll:()=>[challenge],addEventListener(){}}
fields={'#personalForm':form,'#personalSummary':summary}
env.form=form
run('markPersonalDirty(form)')
assert.equal(form.dataset.dirty,'1')
assert.equal(challengeCount.textContent,'1 / 1 已完成')
const unload={preventDefault(){this.prevented=true}}
handlers.beforeunload(unload)
assert.equal(unload.prevented,true)
const nextChoice=run("personalKey(personalIdentity(state.data.d))")
const select={id:'personalChoice',value:nextChoice}
env.document.onchange({target:select})
assert.equal(select.value,form.dataset.key)
assert.equal(form.dataset.dirty,'1');assert.equal(confirmations,1)
const leave={id:'',dataset:{tab:'1'},hasAttribute:()=>false}
env.document.onclick({target:{closest:()=>leave}})
assert.equal(run('detail'),'group:joined')
assert.equal(form.elements.note.value,'new note')
challengeInput.value='Not yet added'
assert.throws(()=>run('personalDraft(form)'),/添加或清空/)
challengeInput.value=''
assert.equal(run('personalDraft(form).completedAt'),completed)
const response=(status,value)=>({status,ok:status===200,json:async()=>value})
let requests=0,lastBody
const draft=JSON.parse(run('JSON.stringify(personalDraft(form))'))
let reply=(body)=>response(200,{...body,identity:{...body.identity,value:'wrong'},revision:'2'.repeat(32)})
env.fetch=async(path,options)=>{requests++;lastBody=JSON.parse(options.body);return reply(lastBody)}
;(async()=>{
 const disk=run('JSON.stringify(state)')
 await run('savePersonalForm(form)')
 assert.equal(run('JSON.stringify(state)'),disk);assert.match(message.textContent,/未确认保存/);assert.equal(form.dataset.dirty,'1')
 reply=body=>response(200,{...body,note:'wrong content',revision:'2'.repeat(32)})
 await run('savePersonalForm(form)')
 assert.equal(run('JSON.stringify(state)'),disk);assert.match(message.textContent,/回执与提交内容不一致/)
 reply=body=>response(409,{...body,note:'server version',revision:'3'.repeat(32)})
 await run('savePersonalForm(form)')
 assert.match(message.textContent,/其他设备已修改/)
 assert.equal(form.elements.note.value,'new note');assert.equal(form.dataset.dirty,'1')
 assert.equal(form.dataset.revision,'1'.repeat(32));assert.equal(run('state.personalProfiles[0].note'),'server version')
 const count=requests;await run('savePersonalForm(form)');assert.equal(requests,count);assert.match(message.textContent,/档案已更新/)
 // A confirmed reload obtains the current revision; a valid save must keep
 // the completion timestamp and newly assigned challenge timestamp.
 confirmLeave=true;assert.equal(run('allowPersonalLeave()'),true);assert.equal(form.dataset.dirty,'0')
 assert.equal(handlers.beforeunload,undefined)
 form.dataset.revision='3'.repeat(32);form.elements.note.value='after reload';run('markPersonalDirty(form)')
 let release
 reply=body=>new Promise(resolve=>{release=()=>resolve(response(200,{...body,revision:'4'.repeat(32)}))})
 const saving=run('savePersonalForm(form)')
 assert.equal(fieldset.disabled,true);assert.equal(run('allowPersonalLeave()'),false);assert.match(alerts.at(-1),/正在保存/)
 release();await saving
 assert.equal(fieldset.disabled,false);assert.equal(form.dataset.dirty,'0')
 assert.equal(form.dataset.revision,'4'.repeat(32));assert.match(message.textContent,/已保存/)
 assert.equal(run('state.personalProfiles[0].completedAt'),completed)
 assert.equal(Number(challenge.dataset.done),lastBody.challenges[0].doneAt)
 assert.equal(run('personalDraft(form).challenges[0].doneAt'),lastBody.challenges[0].doneAt)
 assert.match(summary.textContent,/通关 · 已收藏/)
 assert.equal(JSON.parse(env.localStorage['playlogRemote:'+'a'.repeat(32)]).personalProfiles[0].note,'after reload')
 // A same-account request returning late cannot replace the newer response.
 const achievementPanel={dataset:{}},account={value:'76561198000000001/101'},table={},filter={value:'all',addEventListener(){}}
 const host={isConnected:true,querySelector:s=>s==='#achievementFilter'?filter:table}
 fields={'#gameAchievements':achievementPanel,'#achievementAccount':account,'#achievementEntries':host}
 const pending=[];env.fetch=()=>new Promise(resolve=>pending.push(resolve))
 const stale=run('showAchievements()'),fresh=run('showAchievements()')
 const snapshot=name=>({entries:[{name,description:'',unlocked:true,unlockTime:completed}],updated:completed,stale:false})
 pending[1](response(200,snapshot('New result')));await fresh
 assert.match(table.innerHTML,/New result/)
 pending[0](response(200,snapshot('Old result')));await stale
 assert.match(table.innerHTML,/New result/);assert.doesNotMatch(table.innerHTML,/Old result/)
 console.log('Web game detail: distinct source totals, product/account scope, dirty drafts, receipt validation, conflict, timestamps and stale achievement request')
})().catch(e=>{console.error(e);process.exitCode=1})

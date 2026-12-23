const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const main={innerHTML:''},nav={innerHTML:'',hidden:false},root={innerHTML:''}
const env={document:{querySelector:s=>({'main':main,'nav':nav,'#discoverPage':root,'#editor':{},'#sync':{},'dialog':{}}[s]||null),querySelectorAll:()=>[],addEventListener:()=>{}},localStorage:{},sessionStorage:{},navigator:{},window:{addEventListener:()=>{}},setInterval:()=>{},scrollTo:()=>{},console,alert:()=>{},confirm:()=>true,crypto:{randomUUID:()=>'id'}}
vm.createContext(env)
const run=src=>vm.runInContext(src,env)
run("function playlogIcon(){return ''}")
for(const file of ['identity','stats','core','sync','personal','profile','pages','app','discover'])run(fs.readFileSync('web/'+file+'.js','utf8'))
run(`const t=new Date(new Date().getFullYear(),0,1,12)/1000;
state.data={a:{id:'a',title:'A <title>',platform:'Epic',appId:'id-1',start:t,end:t+3600,device:'PC',rev:0},b:{id:'b',title:'A <title>',platform:'Steam',appId:'1',start:t+1800,end:t+5400,device:'PC',rev:0}};
state.personalProfiles=[{...profileFor(personalIdentity(state.data.a)),revision:'rev',status:'通关',favorite:true,rating:9,collections:['<tag>'],note:'<script>',completedAt:t,challenges:[{id:'c',title:'<challenge>',doneAt:t}]}]`)
assert.equal(run("profileFor(personalIdentity(state.data.b)).status"),'未设置')
assert.equal(run("progressFilter='通关';personalMatches([state.data.a])"),true)
assert.equal(run("personalMatches([state.data.b])"),false)
assert.equal(run("collectionFilter='<tag>';personalMatches([state.data.a])"),true)
const profile=run("profilePanel([state.data.a,state.data.b])")
assert(profile.includes('&#60;script&#62;'))
assert(profile.includes('&#60;challenge&#62;'))
const annual=run("annualPanel(Object.values(state.data),Object.values(state.data))")
assert(annual.includes('1h 30m'))
assert(annual.includes('通关次数'))
const milestones=run("milestonePanel(Object.values(state.data),[])")
assert(milestones.includes('&#60;challenge&#62;')&&milestones.includes('个人通关'))
run("localStorage.key='mock';shopState.mode='提醒';shopState.alerts={unread:0,entries:[],releaseUnread:1,releases:[{id:1,appid:1,name:'New <game>',region:'jp',stamp:t,seen:false}]};paintShop()")
assert(root.innerHTML.includes('已发行')&&root.innerHTML.includes('提醒 · 1')&&root.innerHTML.includes('&#60;game&#62;'))
// A replay keeps the previous round, without changing sessions or durations.
const rounds=run(`(()=>{const prior=profileFor(personalIdentity(state.data.a));const replay=retainPastRounds({...prior,status:'在玩',completedAt:null},prior);const next=retainPastRounds({...replay,status:'通关',completedAt:prior.completedAt+100},replay);const bundle=checkedBundle({format:'playlog-personal',version:1,profiles:[next],shelves:[]});return [completionDates(bundle.profiles[0]),roundsMarkup(next)]})()`)
assert.equal(rounds[0].length,2);assert.match(rounds[1],/通关历史 · 2 次/)
assert.throws(()=>run(`checkedBundle({format:'playlog-personal',version:1,profiles:[{...profileFor(personalIdentity(state.data.a)),pastCompletions:[null]}],shelves:[]})`),/通关历史格式无效/)
console.log('Web personal identity, collection filters, escaping, overlapping annual records, milestones, regional release alerts passed')

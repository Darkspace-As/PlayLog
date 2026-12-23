const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const main={innerHTML:''},nav={innerHTML:'',hidden:false}
let seq=0
const env={document:{querySelector:s=>({'main':main,'nav':nav,'#editor':{},'#sync':{},'dialog':{}}[s]||null),querySelectorAll:()=>[],addEventListener:()=>{}},localStorage:{},sessionStorage:{},navigator:{},window:{addEventListener:()=>{}},setInterval:()=>{},scrollTo:()=>{},console,alert:()=>{},confirm:()=>true,crypto:{randomUUID:()=>String(++seq).padStart(32,'0')}}
vm.createContext(env)
const run=src=>vm.runInContext(src,env)
run("function playlogIcon(){return ''}")
for(const file of ['identity','stats','core','sync','personal','profile','pages','app','discover'])run(fs.readFileSync('web/'+file+'.js','utf8'))
run(`const epic={id:'1',title:'Demo',platform:'Epic',appId:'product1',start:0,end:0,kind:'library',device:'PC',rev:0};
const steam={...epic,id:'2',platform:'Steam',appId:'123'};
const p={...profileFor(personalIdentity(epic)),status:'通关',collections:['A'],note:'<private>'};
const q={...profileFor(personalIdentity(steam)),status:'在玩',collections:['B']};
const list={id:'s1',name:'<Shelf>',platform:'Epic',progress:'通关',collection:'A',search:'Demo'};
state.data={1:epic,2:steam};
const input={format:'playlog-personal',version:1,profiles:[p,q],shelves:[list]};
const receipt=mergePersonalLocal(input)`)
assert.equal(run('receipt.profilesAdded'),2)
assert.equal(run('receipt.shelvesAdded'),1)
assert.equal(run('mergePersonalLocal(input).profilesAdded'),0)
assert.equal(run('mergePersonalLocal(input).shelvesRetained'),1)
assert.equal(run("progressFilter='通关';collectionFilter='B';personalMatches([epic,steam])"),false)
assert.equal(run("collectionFilter='A';personalMatches([epic,steam])"),true)
assert.throws(()=>run("mergePersonalLocal({...input,profiles:[p,{...q,rating:50}]})"))
assert.equal(run('state.personalProfiles.length'),2)
assert(run('savedShelvesPage()').includes('&#60;Shelf&#62;'))
run("applyShelf(list)")
assert.equal(run("shelfPlatform"),'Epic')
assert.equal(run("query"),'Demo')
assert.equal(run("progressFilter"),'通关')
assert(run("backupPage()").includes('个人档案备份'))
assert.equal(run("personalBundle().profiles[0].note"),'<private>')
run("selectArchive('another')")
assert.equal(run("personalBundle().profiles.length"),0)
assert.equal(run("personalBundle().shelves.length"),0)
console.log('Web portable bundle validation, no-overwrite import, same-version filtering, smart shelves and archive isolation passed')

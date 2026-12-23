const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const main={innerHTML:''},nav={innerHTML:'',hidden:false},editor={},syncLabel={}
const env={document:{querySelector:s=>({'main':main,'nav':nav,'#editor':editor,'#sync':syncLabel,'dialog':{}}[s]||null),
 querySelectorAll:()=>[],addEventListener:()=>{}},localStorage:{},sessionStorage:{},navigator:{},window:{addEventListener:()=>{}},setInterval:()=>{},
 scrollTo:()=>{},alert:(s)=>{throw Error(s)},confirm:()=>true,crypto:{randomUUID:()=>'generated-id'},console}
vm.createContext(env)
const run=source=>vm.runInContext(source,env)
run("function playlogIcon(){return ''}")
for(const file of ['identity','stats','core','sync','personal','profile','pages','app'])run(fs.readFileSync('web/'+file+'.js','utf8'))
;(async()=>{
 run(`state.data={
 a:{id:'a',title:'Demo',platform:'Steam',appId:'1',kind:'library',minutes:120,start:0,end:0},
 b:{id:'b',title:'Demo',platform:'GOG',appId:'2',kind:'library',minutes:90,start:0,end:0},
 c:{id:'c',title:'Demo Remastered',platform:'Steam',appId:'3',kind:'library',minutes:5,start:0,end:0}}
 tab=1;draw()`)
 assert(main.innerHTML.includes('平台 2h 0m'))
 assert(main.innerHTML.includes('版本管理'))
 run("detail='@groups';draw()")
 assert(main.innerHTML.includes('合并所选版本'))
 run("groupSelected.add(gameIdentity(Object.values(state.data)).key(state.data.a));groupSelected.add(gameIdentity(Object.values(state.data)).key(state.data.b));")
 await run('mergeSelected()')
 assert.equal(run('currentGameGroups().length'),1)
 assert.equal(run('currentGameGroups()[0].members.length'),2)
 run("detail='';draw()")
 assert(main.innerHTML.includes('平台最长 2h 0m'))
 assert.equal(run('gameIdentity(Object.values(state.data),currentGameGroups()).groups(Object.values(state.data)).size'),2)
 await run('saveGameGroups([])')
 assert.equal(run('gameIdentity(Object.values(state.data),currentGameGroups()).groups(Object.values(state.data)).size'),3)
 run("shelfGrid=false;shelfPlatform='GOG';draw()")
 assert(main.innerHTML.includes('shelfList'))
 assert(!main.innerHTML.includes('Demo Remastered'))
 console.log('Web library, version merge/unmerge, filter and independent historical time passed')
})().catch(e=>{console.error(e);process.exitCode=1})

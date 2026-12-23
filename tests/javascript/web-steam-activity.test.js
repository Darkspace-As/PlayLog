const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const main={innerHTML:''},nav={innerHTML:'',hidden:false}
const env={document:{querySelector:s=>({'main':main,'nav':nav,'#editor':{},'#sync':{},'dialog':{}}[s]||null),querySelectorAll:()=>[],addEventListener:()=>{}},localStorage:{},sessionStorage:{},navigator:{},window:{addEventListener:()=>{}},setInterval:()=>{},scrollTo:()=>{},console,alert:()=>{},confirm:()=>true,crypto:{randomUUID:()=>'id'}}
vm.createContext(env)
const run=source=>vm.runInContext(source,env)
run("function playlogIcon(){return ''}")
for(const file of ['identity','stats','core','sync','personal','profile','pages','app','discover'])run(fs.readFileSync('web/'+file+'.js','utf8'))
run(`state.data={
 a:{id:'a',title:'Played',platform:'Steam',kind:'library',account:'76561198000000001',appId:'101',minutes:600,start:0,end:0},
 b:{id:'b',title:'Played',platform:'Steam',kind:'library',account:'76561198000000002',appId:'101',minutes:20,start:0,end:0},
 c:{id:'c',title:'Untimed',platform:'Steam',kind:'library',account:'76561198000000001',appId:'102',minutes:45,start:0,end:0},
 d:{id:'d',title:'Zero',platform:'Steam',kind:'library',account:'76561198000000001',appId:'103',minutes:0,start:0,end:0}
};state.steamActivity=[
 {uid:'76561198000000001',synced:1700000001,failed:1,automatic:1,entries:[
   {appId:'101',minutes:600,recentMinutes:90,lastPlayed:1700000000},
   {appId:'102',minutes:null,recentMinutes:null,lastPlayed:null},
   {appId:'103',minutes:0,recentMinutes:0,lastPlayed:null}
 ]},
 {uid:'76561198000000002',synced:1700000001,failed:0,automatic:0,entries:[{appId:'101',minutes:20,recentMinutes:0,lastPlayed:null}]}
];tab=1;shelfOrder='platformRecent';draw()`)
assert(main.innerHTML.indexOf('Played')<main.innerHTML.indexOf('Zero'))
assert(main.innerHTML.indexOf('Zero')<main.innerHTML.indexOf('Untimed'))
assert(main.innerHTML.includes('Steam 近两周最长 1h 30m'))
assert(main.innerHTML.includes('Steam 近两周 0h 0m'))
assert(!main.innerHTML.includes('0h 45m'))
run("detail=gameIdentity(Object.values(state.data)).key(state.data.a);draw()")
assert(main.innerHTML.includes('平台最后游玩'))
assert(main.innerHTML.includes('最近同步失败'))
assert(main.innerHTML.includes('自动同步暂停'))
assert(main.innerHTML.includes('1h 30m'))
assert(main.innerHTML.includes('未提供'))
run("detail=gameIdentity(Object.values(state.data)).key(state.data.c);draw()")
assert(main.innerHTML.includes('未提供'))
assert(!main.innerHTML.includes('0h 45m')) // current unknown isn't the archived 45 minutes
run("shopState.id=101;shopState.detail={id:101,name:'Played',genres:[],capabilities:[],shots:[]};shopState.pane='我的数据'")
const detail=run('shopDetail()')
assert(detail.includes('Steam 平台游玩数据'))
assert(detail.includes('1h 30m'))
assert(detail.includes('最近同步失败'))
const missing=run("steamAccountCard({uid:'76561198000000001',name:'<Player>',games:0,synced:0,failed:1,automatic:1})")
assert(missing.includes('游戏库暂不可读取'))
assert(missing.includes('重试同步'))
assert(missing.includes('&#60;Player&#62;'))
assert(!missing.includes('0 款游戏'))
assert(!missing.includes('1970'))
const saved=run("steamAccountCard({uid:'76561198000000001',games:12,synced:1700000000,failed:1,automatic:1})")
assert(saved.includes('12 款游戏'))
assert(saved.includes('已保留原档案'))
console.log('Web Steam account activity, missing vs zero, recent sorting, store personal data passed')

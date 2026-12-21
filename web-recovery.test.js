// Invalid persisted data must never be silently replaced by an empty archive.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const A='a'.repeat(32),B='b'.repeat(32),keyA='playlogRemote:'+A,keyB='playlogRemote:'+B
const row={id:'valid',title:'Existing',platform:'Steam',device:'PC',start:1,end:2,rev:0}
const good=JSON.stringify({data:{valid:row},queue:{},cursor:0})
function fixture(initial){
 const data={...initial},main={innerHTML:''},nav={innerHTML:'',hidden:false},status={},add={},alerts=[],exports=[]
 let writesBlocked=false,reloads=0,requests=0,ask=true
 const storage=new Proxy(data,{set(target,key,value){if(writesBlocked&&key.startsWith('playlog'))throw Error('Quota');target[key]=value;return true}})
 const env={document:{querySelector:s=>({main,nav,'#editor':{},'#sync':status,'#add':add,'dialog':{}}[s]||null),querySelectorAll:()=>[],addEventListener(){}},
  localStorage:storage,sessionStorage:{},navigator:{},window:{addEventListener(){}},setInterval(){},scrollTo(){},console,
  alert:m=>alerts.push(m),confirm:()=>ask,crypto:{randomUUID:()=>'new'},location:{reload(){reloads++}},fetch:async()=>{requests++;throw Error('unexpected automatic request')}}
 vm.createContext(env)
 const run=s=>vm.runInContext(s,env)
 run("function playlogIcon(){return ''}")
 for(const f of ['identity','stats','core','sync','personal','profile','pages','app'])run(fs.readFileSync('web/'+f+'.js','utf8'))
 env.exportFixture=(raw,name)=>exports.push({raw,name});run('download=exportFixture')
 const click=(id,dataset={})=>env.document.onclick({target:{closest:()=>({id,dataset,hasAttribute:()=>false})}})
 return {data,env,main,nav,status,add,alerts,exports,run,click,block:value=>{writesBlocked=value},confirm:value=>{ask=value},reloads:()=>reloads,requests:()=>requests}
}
;(async()=>{
 for(const raw of ['{broken','null','[]','{}','{"data":null}',JSON.stringify({data:{valid:null},queue:{},cursor:0}),JSON.stringify({data:{},queue:[],cursor:0}),JSON.stringify({data:{},queue:{},cursor:0,personalProfiles:{}})]){
  const f=fixture({playlogScoped:'1',playlogLocal:raw})
  assert(f.main.innerHTML.includes('导出原始文件'))
  assert(f.nav.hidden&&f.add.disabled)
  assert.match(f.status.textContent,/同步暂停/)
  f.click('exportCorruptArchive')
  assert.equal(f.exports[0].raw,raw)
  await f.run('sync()')
  assert.equal(f.requests(),0)
  assert.equal(f.run('change('+JSON.stringify(row)+')'),false)
  assert.equal(f.data.playlogLocal,raw)
  f.confirm(false);f.click('resetCorruptArchive')
  assert.equal(f.data.playlogLocal,raw)
  assert.equal(f.reloads(),0)
  f.confirm(true);f.block(true);f.click('resetCorruptArchive')
  assert.equal(f.data.playlogLocal,raw)
  assert.equal(f.reloads(),0)
  f.block(false);f.click('resetCorruptArchive')
  assert.equal(f.data['playlogCorruptBackup:playlogLocal'],raw)
  assert.deepEqual(JSON.parse(f.data.playlogLocal),{data:{},queue:{},cursor:0})
  assert.equal(f.reloads(),1)
  const reopened=fixture(f.data)
  assert(!reopened.add.disabled)
  reopened.run("tab=3;profilePane='advanced';draw()")
  assert(reopened.main.innerHTML.includes('档案恢复副本'))
  reopened.click('',{exportCorrupt:'playlogCorruptBackup:playlogLocal'})
  assert.equal(reopened.exports[0].raw,raw)
 }
 const legacy=fixture({playlog:'bad legacy',playlogRecovery:'earlier recovery'})
 assert.equal(legacy.data.playlogScoped,undefined)
 legacy.click('resetCorruptArchive')
 assert.equal(legacy.data.playlog,'bad legacy')
 assert.equal(legacy.data.playlogRecovery,'earlier recovery')
 assert.equal(legacy.data['playlogCorruptBackup:playlog'],'bad legacy')
 assert.equal(legacy.data.playlogScoped,'1')
 const remote=fixture({playlogScoped:'1',key:'secret',playlogActiveArchive:A,[keyA]:'corrupt remote',playlogLocal:good})
 assert.equal(remote.requests(),0)
 remote.click('resetCorruptArchive')
 assert.equal(remote.data.playlogLocal,good)
 assert.equal(remote.data['playlogCorruptBackup:'+keyA],'corrupt remote')
 // Invalid destination must not alter current archive pointer, credentials or data.
 const switching=fixture({playlogScoped:'1',playlogLocal:good,[keyB]:'bad destination'})
 switching.env.fetch=async()=>({ok:true,json:async()=>({id:B})})
 await switching.run("connectArchive('new key')")
 assert.equal(switching.run('activeArchive'),'')
 assert.equal(switching.data.key,undefined)
 assert.equal(switching.data.playlogLocal,good)
 assert.equal(switching.data[keyB],'bad destination')
 assert(switching.main.innerHTML.includes('需要恢复本机档案'))
 // A corrupt independent local archive doesn't break a healthy connected one.
 const connected=fixture({playlogScoped:'1',playlogLocal:'bad local',[keyA]:good})
 connected.run(`archiveReadFailure=null;activeArchive='${A}';state=readArchive(activeArchive);localStorage.key='secret';tab=3;profilePane='advanced';draw()`)
 assert(connected.main.innerHTML.includes('本机档案需要恢复'))
 assert.equal(connected.data.playlogLocal,'bad local')
 connected.click('recoverLocalArchive')
 assert(connected.main.innerHTML.includes('需要恢复本机档案'))
 // Backups must never overwrite an earlier distinct recovery copy.
 const previous=fixture({playlogScoped:'1',playlogLocal:'corrupt new','playlogCorruptBackup:playlogLocal':'earlier'})
 previous.click('resetCorruptArchive')
 assert.equal(previous.data.playlogLocal,'corrupt new')
 assert.equal(previous.data['playlogCorruptBackup:playlogLocal'],'earlier')
 assert.equal(previous.reloads(),0)
 console.log('Web archive recovery: invalid JSON and shape, export, explicit reset, backup failure/conflict, legacy migration, remote/local isolation and safe archive switch')
})().catch(e=>{console.error(e);process.exitCode=1})

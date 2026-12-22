const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const context=vm.createContext({crypto:require('node:crypto'),localStorage:{},console,window:{addEventListener(){}}})
const run=src=>vm.runInContext(src,context)
for(const file of ['web/identity.js','web/core.js','web/personal.js','android/transfer.js'])run(fs.readFileSync(file,'utf8'))
const game={id:'lib-1',title:'Sample',platform:'Steam',account:'Steam1',device:'导入',rev:1,start:0,end:0,appId:'730',kind:'library',minutes:30}
const p={format:'playlog-mobile',version:1,device:'00000000-0000-4000-8000-000000000001',accounts:[{
  alias:'Steam1',site:'Steam',nickname:'游戏',uid:'a'.repeat(64),selected:['730'],games:[{title:'Sample',appId:'730',cover:'',minutes:30}]
}],rows:[game],personal:{format:'playlog-personal',version:1,profiles:[],shelves:[]}}
context.p=p
run('let state=blankArchive();state=MobileTransfer.plan(p,state).next')
assert.equal(run('state.data["lib-1"].minutes'),30)
assert.equal(run('MobileTransfer.plan(p,state).next.mobileAccounts.length'),1)
assert.throws(()=>run('MobileTransfer.plan({...p,rows:[...p.rows,...p.rows]},state)'))
assert.throws(()=>run('MobileTransfer.plan({...p,version:99},state)'))
assert.equal(run('MobileTransfer.plan({...p,rows:[{...p.rows[0],title:"different"}]},state).next.data["lib-1"].title'),'Sample')
assert.equal(run('Object.keys(MobileTransfer.plan({...p,accounts:[{...p.accounts[0],uid:"b".repeat(64)}],rows:[{...p.rows[0],id:"another"}]},state).next.data).length'),1)
run('state.data.test={title:"Android",device:"phone",platform:"PSN",start:1,end:2,id:"test",rev:0};state.key="never"')
const packet=run('MobileTransfer.snapshot()')
assert.equal(packet.rows.find(r=>r.id==='test').rev,1)
assert(!JSON.stringify(packet).includes('never'))
assert.equal(packet.accounts[0].selected[0],'730')
if(process.argv[2])fs.writeFileSync(process.argv[2],JSON.stringify(packet,null,2)+'\n')
console.log('Android transfer validation, duplicate merge, account conflict, export passed')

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
const updated={...p,accounts:[{...p.accounts[0],games:[{...p.accounts[0].games[0],minutes:999},{title:'Second',appId:'777',cover:'',minutes:0}],selected:['777']}]}
context.updated=updated
assert.equal(run('MobileTransfer.plan(updated,state).next.mobileAccounts[0].games[0].minutes'),30)
assert.equal(run('MobileTransfer.plan(updated,state).next.mobileAccounts[0].games[1].minutes'),0)
assert.deepEqual(Array.from(run('MobileTransfer.plan(updated,state).next.mobileAccounts[0].selected')),['730','777'])
assert.equal(run('MobileTransfer.plan(updated,MobileTransfer.plan(updated,state).next).next.mobileAccounts[0].games.length'),2)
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
run("writerMode='owned';activeArchive='';let archiveImporting=false,busy=false,homeDraft=null,groupSaving=false;const document={querySelector:()=>null}")
context.input={title:"独立场次",minutes:"31",platform:"Steam",account:"Steam1"}
const action=(op,args='input')=>run("MobileTransfer.nativeAction('"+op+"',"+args+")")
assert.equal(action('add').ok,true)
assert.equal(action('add').overlap,true)
assert.equal(action('summary').recent[0].account,'Steam1')
assert.equal(action('summary').count,2)
assert.equal(action('add','{...input,minutes:-1}'),null)
assert.equal(action('add','{...input,title:" "}'),null)
assert.equal(action('snapshot').rows.length,3)
context.receipt={text:JSON.stringify({...p,rows:[{...game,id:'received',appId:'620'}]})}
assert.equal(action('receive','receipt'),null)
const preview=()=>action('preview','receipt')
context.confirmed=preview()
assert.equal(action('receive','{...confirmed,text:receipt.text.replace("received","substitute")}'),null)
assert.equal(run("state.data.substitute"),undefined)
assert.equal(action('receive','confirmed'),null)
context.confirmed=preview()
assert.equal(action('cancel').ok,true)
assert.equal(action('receive','confirmed'),null)
context.confirmed=preview()
run('commitState({...state,data:{...state.data,test:{...state.data.test,title:"Local edit"}}})')
assert.equal(action('receive','confirmed'),null)
assert.equal(run('state.data.test.title'),'Local edit')
context.confirmed=preview()
assert.equal(action('receive','confirmed').ok,true)
assert.equal(action('receive','confirmed'),null)
assert.throws(()=>run('MobileTransfer.plan({...p,rows:[{...p.rows[0],deleted:true}]},state)'))
assert.throws(()=>run('MobileTransfer.plan({...p,accounts:[{...p.accounts[0],portrait:"AA"}]},state)'))
assert.equal(action('preview','{text:JSON.stringify({...p,device:localStorage.mobileDevice.toLowerCase()})}'),null)
assert.equal(run('state.data.received.title'),game.title)
run("activeArchive='remote'")
assert.equal(action('snapshot'),null)
assert.equal(action('add'),null)
run("activeArchive='';writerMode='paused'")
assert.equal(action('snapshot'),null)
console.log('Native session, overlap, preview, stale confirmation and writer guards passed')

run("writerMode='owned'")
context.localAccount={site:'Steam',alias:'Steam2',nickname:'Second player'}
assert.equal(action('createAccount','localAccount').ok,true)
assert.equal(action('createAccount','localAccount'),null)
assert.equal(action('createAccount','{...localAccount,site:"Unknown"}'),null)
assert.equal(action('createAccount','{...localAccount,alias:"  "}'),null)
assert.equal(action('createAccount','{...localAccount,site:"GOG"}').ok,true)
assert.equal(action('snapshot').accounts.length,3)
assert.equal(action('snapshot').accounts.filter(a=>a.alias==='Steam2').length,2)
assert(action('snapshot').accounts.slice(1).every(a=>/^[a-f0-9]{64}$/.test(a.uid)&&a.games.length===0&&!a.externalID&&!a.lastRead))
const search=(text,offset=0)=>{context.searchArgs={query:text,offset};return action('games','searchArgs')}
assert.equal(search('Steam1').items.filter(r=>r.appId==='730').length,1)
assert.equal(search('620').items[0].id,'received')
assert.equal(search('no such title').total,0)
const artwork='https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/620/header.jpg'
context.artwork=artwork
run('commitState({...state,data:{...state.data,received:{...state.data.received,cover:artwork}}})')
context.chosen={title:'Sample',platform:'Steam',account:'Steam1',minutes:20,confirmed:true,gameId:'received',appId:'620',cover:artwork}
assert.equal(action('add','chosen').ok,true)
const exported=action('snapshot')
const saved=exported.rows.find(r=>r.device==='Android'&&r.appId==='620')
assert.equal(saved.title,'Sample')
assert.equal(saved.account,'Steam1')
assert.equal(saved.cover,artwork)
assert.equal(action('add','{...chosen,account:"Steam2"}'),null)
assert.equal(action('add','{...chosen,appId:"other"}'),null)
assert.equal(action('add','{...chosen,cover:"https://wrong.invalid/a.jpg"}'),null)
assert.equal(action('add','{...chosen,gameId:undefined,title:"Manual"}').ok,true)
assert.equal(action('snapshot').rows.find(r=>r.title==='Manual').appId,undefined)
assert.equal(run('Object.hasOwn(MobileTransfer.plan({...p,rows:[{...p.rows[0],id:"alternate"}]},state).next.data,"alternate")'),false)
// Export a packet generated by the exact native quick-record path, for Swift
// CI to decode using its actual transfer type.
if(process.argv[3])fs.writeFileSync(process.argv[3],JSON.stringify(action('snapshot'),null,2)+'\n')
run("function art(g){return '<span>'+esc(g.title)+'</span>'}")
context.longPreview={uid:'c'.repeat(64),site:'Steam',alias:'Large',games:Array.from({length:71},(_,i)=>({title:'Game-'+i+'<unsafe>',appId:String(i),cover:''}))}
const first=run('MobileTransfer.previewRows(longPreview,0)')
assert(first.includes('Game-19')&&!first.includes('Game-20')&&!first.includes('<unsafe>')&&first.includes('data-mobile-offset="20"'))
const next=run('MobileTransfer.previewRows(longPreview,20)')
assert(next.includes('Game-20')&&!next.includes('Game-19')&&next.includes('上一页')&&next.includes('下一页'))
assert.equal(run('MobileTransfer.previewRows(longPreview,71)'),'')
assert(run('MobileTransfer.panel()').includes('添加本机账号'))
console.log('Native game search, identity preservation, duplicate ID protection, manual fallback and export passed')
console.log('Local account creation, additive preview and pagination passed')
context.metadataAccount={uid:'d'.repeat(64),site:'Epic',alias:'Epic1',games:[{title:'Example',appId:'epic-product',cover:'',steamMetadataID:22,productKind:'game',epicStoreURL:'https://store.epicgames.com/p/example'}],selected:['epic-product']}
const transferred=run('MobileTransfer.plan({...p,rows:[],accounts:[metadataAccount]},state).next.mobileAccounts.find(a=>a.site==="Epic").games[0]')
assert.equal(transferred.steamMetadataID,22)
assert.equal(transferred.productKind,'game')
assert.equal(transferred.epicStoreURL,'https://store.epicgames.com/p/example')
for(const change of [{steamMetadataID:-1},{productKind:'wrong'},{epicStoreURL:'https://store.epicgames.com.evil/p/example'}]){
 context.change=change
 assert.throws(()=>run('MobileTransfer.plan({...p,rows:[],accounts:[{...metadataAccount,games:[{...metadataAccount.games[0],...change}]}]},state)'))
}
console.log('Epic shared metadata, explicit product type and store URL transfer validation passed')

// Public GOG numeric identity is optional on older packets and preserved;
// a same-alias/same-UID packet for a different player is blocked.
context.gogPacket={...p,accounts:[{...p.accounts[0],site:'GOG',alias:'GOG1',externalID:'sample',publicPlayerID:'918'}],rows:[]}
assert.equal(run('MobileTransfer.plan(gogPacket,blankArchive()).next.mobileAccounts[0].publicPlayerID'),'918')
assert.equal(run('MobileTransfer.plan(gogPacket,blankArchive()).next.mobileAccounts[0].publicPlayerID'),'918')
assert.throws(()=>run('MobileTransfer.plan({...gogPacket,accounts:[{...gogPacket.accounts[0],publicPlayerID:"invalid"}]},blankArchive())'))
assert.equal(run('MobileTransfer.plan({...gogPacket,accounts:[{...gogPacket.accounts[0],publicPlayerID:"919"}]},MobileTransfer.plan(gogPacket,blankArchive()).next).next.mobileAccounts[0].publicPlayerID'),'918')
console.log('GOG public identity round-trip and conflict guard passed')


// Personal completion history is portable and differing unpaired profiles
// remain untouched with a conflict count (including old-client snapshots).
context.roundsPacket=run(`({...p,rows:[],accounts:[],personal:{...p.personal,profiles:[{
 identity:{platform:'steam',kind:'id',value:'730'},revision:'',status:'在玩',
 favorite:false,rating:null,collections:[],note:'',completedAt:null,challenges:[],pastCompletions:[100,200]
}]}})`)
const roundsState=run('MobileTransfer.plan(roundsPacket,blankArchive()).next')
assert.deepEqual(Array.from(roundsState.personalProfiles[0].pastCompletions),[100,200])
context.roundsState=roundsState
const retained=run('MobileTransfer.plan({...roundsPacket,personal:{...roundsPacket.personal,profiles:[{...roundsPacket.personal.profiles[0],pastCompletions:[100]}]}},roundsState)')
assert.deepEqual(Array.from(retained.next.personalProfiles[0].pastCompletions),[100,200])
assert.match(retained.summary,/冲突 1/)
console.log('Android completion history preserved with divergent profile conflict')

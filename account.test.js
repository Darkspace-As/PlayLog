const assert=require('node:assert/strict')
const AsyncFunction=Object.getPrototypeOf(async function(){}).constructor
const read=new AsyncFunction('platform','location','fetch',require('fs').readFileSync('ios/AccountRead.js','utf8'))
async function run(){
 const location={protocol:'https:',hostname:'www.gog.com',pathname:'/account',href:'https://www.gog.com/account'}
 let page=0
 const games=JSON.parse(await read('GOG',location,async()=>({ok:true,json:()=>({products:[{title:'Game',id:++page}],totalPages:2})})))
 assert.equal(games.length,2)
 await assert.rejects(read('GOG',{...location,hostname:'example.com'},()=>assert.fail()))
 await assert.rejects(read('GOG',location,async()=>({ok:true,json:()=>({products:[{title:'Missing ID'}],totalPages:1})})),/identity/)
 await assert.rejects(read('GOG',location,async()=>({ok:true,json:()=>({products:[{title:'Same',id:1}],totalPages:2})})),/repeated page/)
 await assert.rejects(read('GOG',location,async()=>({ok:true,json:()=>({products:[],totalPages:201})})),/format/)
 await assert.rejects(read('GOG',{...location,pathname:'/accountfake'},()=>assert.fail()),/origin/)
 await assert.rejects(read('GOG',location,async()=>({ok:true,json:()=>({products:[],totalPages:2})})),/incomplete page/)
 const cover=JSON.parse(await read('GOG',location,async()=>({ok:true,json:()=>({products:[{id:1,title:'Game',image:'https://images.gog-statics.com/art.jpg?secret=private#abc'}],totalPages:1})})))
 assert.equal(cover[0].cover,'https://images.gog-statics.com/art.jpg')
 await assert.rejects(read('GOG',location,async()=>({ok:true,headers:{get:()=>String(5*1024*1024)},json:()=>assert.fail()})),/limit/)
 location.hostname='accounts.epicgames.com'
 const items=JSON.parse(await read('Epic',location,async()=>({ok:true,json:()=>({orders:[{status:'REFUNDED',items:[{description:'Removed'}]},{items:[{description:'Game',offerId:1}]}]})})))
 assert.deepEqual(items,[{title:'Game',appId:'1',cover:''}])
 await assert.rejects(read('Epic',location,async()=>({ok:true,json:()=>({orders:[{items:[{description:'No stable ID'}]}]})})),/identity/)
 await assert.rejects(read('Epic',location,async()=>({ok:true,json:()=>({orders:[],nextPageToken:42})})),/pagination/)
 await assert.rejects(read('Epic',location,async()=>({ok:true,json:()=>({orders:[{status:'COMPLETE'}]})})),/format/)
 const safe=JSON.parse(await read('Epic',location,async()=>({ok:true,json:()=>({orders:[{status:'CHARGEBACK',items:[{description:'Removed'}]},{items:[{description:'Game',offerId:2}]}]})})))
 assert.equal(safe.length,1)
}
run().catch(e=>{console.error(e);process.exitCode=1})

async function mobileLibrary(){
 const parse=new AsyncFunction('platform','location','fetch','document',require('fs').readFileSync('ios/AccountRead.js','utf8'))
 const page={protocol:'https:',hostname:'steamcommunity.com',pathname:'/id/example/games/'}
 const document={querySelectorAll:()=>['https://store.steampowered.com/app/730/','https://store.steampowered.com/app/730/','https://example.org/app/12/'].map(href=>({href,textContent:'CS2',querySelector:()=>null}))}
 assert.deepEqual(JSON.parse(await parse('Steam',page,assert.fail,document)),[{title:'CS2',appId:'730',cover:'https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/730/library_600x900.jpg'}])
 await assert.rejects(parse('GOG',page,assert.fail,document),/origin/)
 await assert.rejects(parse('Steam',{...page,pathname:'/login/'},assert.fail,document),/origin/)
 const gog={protocol:'https:',hostname:'www.gog.com',pathname:'/en/account/'}
 const cards={querySelectorAll:()=>[{getAttribute:()=>"123",querySelector:()=>({textContent:" GOG item "})}]}
 assert.deepEqual(JSON.parse(await parse("GOG",gog,async()=>({ok:false}),cards)),[{title:"GOG item",appId:"123",cover:""}])
 await assert.rejects(parse("GOG",gog,async()=>({ok:false,status:401}),cards),/sign-in-required/)
 assert.equal(await parse('GOG',gog,async()=>({ok:true,json:()=>({totalPages:0,products:[]})})), '[]')
}
mobileLibrary().catch(error=>{console.error(error);process.exitCode=1})

async function consoleLibraries(){
 const parse=new AsyncFunction('platform','location','fetch','document',require('fs').readFileSync('ios/AccountRead.js','utf8'))
 function cards(key,id,caption){
  return {querySelectorAll:()=>[{
   getAttribute:k=>k===key?id:null,innerText:caption,
   querySelector:q=>q.includes('a[href')?{href:'https://psnprofiles.com/trophies/45-game/player'}:{textContent:'Title'}
  }]}
 }
 const psn={protocol:'https:',hostname:'psnprofiles.com',pathname:'/example'}
 const xbox={protocol:'https:',hostname:'www.xbox.com',pathname:'/en-us/play/user/example'}
 const nintendo={protocol:'https:',hostname:'accounts.nintendo.com',pathname:'/history'}
 const [a]=JSON.parse(await parse('PSN',psn,assert.fail,cards('','', '12 of 50 Trophies')))
 assert.equal(a.earned,12);assert.equal(a.total,50);assert.equal(a.appId,'45-game')
 const [b]=JSON.parse(await parse('Xbox',xbox,assert.fail,cards('data-title-id','771','4/30 成就')))
 assert.equal(b.earned,4);assert.equal(b.total,30);assert.equal(b.appId,'771')
 const [c]=JSON.parse(await parse('Switch',nintendo,assert.fail,cards('data-nsa-id','101','1,200 小时')))
 assert.equal(c.minutes,72000)
 for(const platform of ['Switch','PSN','Xbox']){
   await assert.rejects(parse(platform,{...psn,hostname:'example.org'},assert.fail,cards()),/origin/)
 }
 const steam={protocol:'https:',hostname:'steamcommunity.com',pathname:'/profiles/76561111111111111/games/'}
 const list={querySelectorAll:()=>[{href:'https://store.steampowered.com/app/730/',closest:()=>({querySelector:q=>({textContent:q.includes('hours_played')?'1.5 hrs':'Game'})})}]}
 const [row]=JSON.parse(await parse('Steam',steam,assert.fail,list))
 assert.equal(row.minutes,90)
 console.log('Account previews: Steam hours, PSN trophies, Xbox achievements, Switch and host checks passed')
}
consoleLibraries().catch(error=>{console.error(error);process.exitCode=1})
;(async()=>{
 const epic={protocol:'https:',hostname:'www.epicgames.com',pathname:'/account',href:'https://www.epicgames.com/account'}
 const result=JSON.parse(await read('Epic',epic,async()=>({ok:true,json:()=>({orders:[{items:[
  {description:'Example',offerId:'x',keyImages:[{type:'OfferImageWide',url:'https://cdn1.epicgames.com/w.jpg'},{type:'DieselGameBoxTall',url:'https://cdn1.epicgames.com/t.jpg?private=1'}]},
  {description:'Blocked',offerId:'y',imageUrl:'https://example.com/foreign.jpg'}]}]})})))
 assert.equal(result[0].cover,'https://cdn1.epicgames.com/t.jpg')
 assert.equal(result[1].cover,'')
 const gog=JSON.parse(await read('GOG',{...epic,hostname:'www.gog.com',href:'https://www.gog.com/account'},async()=>({ok:true,json:()=>({totalPages:1,products:[{id:1,title:'Known',image:'//images.gog-statics.com/hash'}]})})))
 assert.equal(gog[0].cover,'https://images.gog-statics.com/hash')
 console.log('Epic and GOG art selection and source filtering passed')
})().catch(e=>{console.error(e);process.exitCode=1})

;(async()=>{
 const parse=new AsyncFunction('platform','location','fetch','document',require('fs').readFileSync('ios/AccountRead.js','utf8'))
 const epic={protocol:'https:',hostname:'www.epicgames.com',pathname:'/account',href:'https://www.epicgames.com/account'}
 await assert.rejects(read('Epic',epic,async()=>({ok:false,status:401})),/sign-in-required/)
 await assert.rejects(read('Epic',epic,async()=>({ok:false,status:503})),/unavailable/)
 const [game]=JSON.parse(await read('Epic',epic,async()=>({ok:true,json:()=>({orders:[{items:[{
  description:'Game',catalogItemId:'original',keyImages:[{type:'DieselGameBoxTall',url:'https://example.org/unknown.jpg'},
  {type:'Thumbnail',url:'https://cdn1.epicgames.com/small.jpg?x=1'}]}]}]})})))
 assert.equal(game.appId,'original')
 assert.equal(game.cover,'https://cdn1.epicgames.com/small.jpg')
 const steam={protocol:'https:',hostname:'steamcommunity.com',pathname:'/id/example/games/'}
 const doc={querySelectorAll:q=>q==='a[href]'?[]:[false,true].map(hidden=>({
   hidden,getAttribute:key=>key==='data-appid'?(hidden?'12':'620'):null,
   querySelector:key=>({textContent:key.includes('hours_played')?'20 mins':'Portal 2'})
 }))}
 const cards=JSON.parse(await parse('Steam',steam,assert.fail,doc))
 assert.equal(cards.length,1)
 assert.deepEqual([cards[0].appId,cards[0].title,cards[0].minutes],['620','Portal 2',20])
 console.log('Account access, fallback artwork and linkless Steam library cards passed')
})().catch(e=>{console.error(e);process.exitCode=1})

;(async()=>{
 const parse=new AsyncFunction('platform','location','fetch','document',require('fs').readFileSync('ios/AccountRead.js','utf8'))
 const steam={protocol:'https:',hostname:'steamcommunity.com',pathname:'/id/sample/games/',href:'https://steamcommunity.com/id/sample/games/'}
 const entries=Array.from({length:600},(_,i)=>({id:String(1000+i),name:'Sample '+i}))
 let offset=0
 const scroll={scrollHeight:18000,clientHeight:400,get scrollTop(){return offset},set scrollTop(x){offset=x}}
 const doc={body:{innerText:'所有游戏 (600)'},scrollingElement:scroll,querySelectorAll(q){
   if(q==='a[href]')return []
   const page=Math.min(29,Math.floor(offset/340))
   return entries.slice(page*20,page*20+20).map(game=>({
     getAttribute:key=>key==='data-appid'?game.id:null,
     innerText:'总游玩时间 101.3 小时\n成就 44/67',
     querySelector:key=>key.includes('game_name')?{textContent:game.name}:null
   }))
 }}
 const rows=JSON.parse(await parse('Steam',steam,assert.fail,doc))
 assert.equal(rows.length,600)
 assert.equal(new Set(rows.map(x=>x.appId)).size,600)
 assert.equal(rows[0].minutes,6078)
 assert.equal(rows[0].earned,44)
 assert.equal(rows[0].total,67)
 assert.equal(offset,0)
 console.log('Modern virtualized Steam list: 600 synthetic games, durations, achievements')
})().catch(e=>{console.error(e);process.exitCode=1})

;(async()=>{
 const epic={protocol:'https:',hostname:'www.epicgames.com',pathname:'/account',href:'https://www.epicgames.com/account'}
 const result=JSON.parse(await read('Epic',epic,async()=>({ok:true,json:()=>({orders:[{items:[
  {description:'Example base',catalogItemId:'base',productType:'BASE_GAME'},
  {description:'Example extension',catalogItemId:'extension',offerType:'DLC'},
  {description:'Unknown order',catalogItemId:'unknown'}
 ]}]})})))
 assert.deepEqual(result.map(x=>x.productKind),['game','dlc',undefined])
 console.log('Explicit Epic product kinds preserved; unknown order stays unknown')
})().catch(e=>{console.error(e);process.exitCode=1})

;(async()=>{
 const epic={protocol:'https:',hostname:'www.epicgames.com',pathname:'/account',href:'https://www.epicgames.com/account'}
 const result=JSON.parse(await read('Epic',epic,async()=>({ok:true,json:()=>({orders:[{items:[
  {description:'Explicit',catalogItemId:'url',productUrl:'https://store.epicgames.com/en-US/p/explicit?tracking=1#tag'},
  {description:'Slug',catalogItemId:'slug',productSlug:'confirmed-slug'},
  {description:'Bad URL',catalogItemId:'bad',storeUrl:'https://store.epicgames.com.invalid/p/game'},
  {description:'No guess',catalogItemId:'missing'},
  {description:'Bad slug',catalogItemId:'bad-slug',productSlug:'../evil'}
 ]}]})})))
 assert.deepEqual(result.map(x=>x.epicStoreURL),['https://store.epicgames.com/en-US/p/explicit','https://store.epicgames.com/p/confirmed-slug',undefined,undefined,undefined])
 console.log('Epic explicit product link allowlist and no title guessing passed')
})().catch(e=>{console.error(e);process.exitCode=1})

;(async()=>{
 const epic={protocol:'https:',hostname:'www.epicgames.com',pathname:'/account',href:'https://www.epicgames.com/account'}
 const [entry]=JSON.parse(await read('Epic',epic,async()=>({ok:true,json:()=>({orders:[
  {items:[{title:'Example',catalogItemId:'stable',productType:'BASE_GAME',productSlug:'new',keyImages:[{type:'OtherPublicArt',url:'https://cdn1.epicgames.com/new.jpg?private=1'}]}]},
  {items:[{title:'Example',catalogItemId:'stable',imageUrl:'https://cdn1.epicgames.com/old.jpg'}]},
  {items:[{title:'Example',catalogItemId:'stable',productType:'DLC',productSlug:'old'}]}
 ]})})))
 assert.equal(entry.appId,'stable')
 assert.equal(entry.cover,'https://cdn1.epicgames.com/new.jpg')
 assert.equal(entry.productKind,'game')
 assert.equal(entry.epicStoreURL,'https://store.epicgames.com/p/new')
 assert.equal(entry.minutes,undefined)
 console.log('Repeated Epic purchases preserve latest explicit metadata; no invented time')
})().catch(e=>{console.error(e);process.exitCode=1})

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
 assert.deepEqual(JSON.parse(await parse('Steam',page,assert.fail,document)),[{title:'CS2',appId:'730',cover:'https://cdn.cloudflare.steamstatic.com/steam/apps/730/library_600x900.jpg'}])
 await assert.rejects(parse('GOG',page,assert.fail,document),/origin/)
 await assert.rejects(parse('Steam',{...page,pathname:'/login/'},assert.fail,document),/origin/)
 const gog={protocol:'https:',hostname:'www.gog.com',pathname:'/en/account/'}
 const cards={querySelectorAll:()=>[{getAttribute:()=>"123",querySelector:()=>({textContent:" GOG item "})}]}
 assert.deepEqual(JSON.parse(await parse("GOG",gog,async()=>({ok:false}),cards)),[{title:"GOG item",appId:"123",cover:""}])
 assert.equal(await parse('GOG',gog,async()=>({ok:true,json:()=>({totalPages:0,products:[]})})), '[]')
}
mobileLibrary().catch(error=>{console.error(error);process.exitCode=1})

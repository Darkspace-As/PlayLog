const assert=require('node:assert/strict')
const AsyncFunction=Object.getPrototypeOf(async function(){}).constructor
const read=new AsyncFunction('platform','location','fetch',require('fs').readFileSync('ios/AccountRead.js','utf8'))
async function run(){
 const location={protocol:'https:',hostname:'www.gog.com',pathname:'/account',href:'https://www.gog.com/account'}
 let page=0
 const games=JSON.parse(await read('GOG',location,async()=>({ok:true,json:()=>({products:[{title:'Game',id:++page}],totalPages:2})})))
 assert.equal(games.length,2)
 await assert.rejects(read('GOG',{...location,hostname:'example.com'},()=>assert.fail()))
 location.hostname='accounts.epicgames.com'
 const items=JSON.parse(await read('Epic',location,async()=>({ok:true,json:()=>({orders:[{status:'REFUNDED',items:[{description:'Removed'}]},{items:[{description:'Game',offerId:1}]}]})})))
 assert.deepEqual(items,[{title:'Game',appId:'1',cover:''}])
}
run().catch(e=>{console.error(e);process.exitCode=1})

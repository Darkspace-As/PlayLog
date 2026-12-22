'use strict'
// Reduced, anonymous account-page examples. No requests to upstream services.
const assert = require('node:assert/strict')
const fs = require('node:fs')
const AsyncFunction = Object.getPrototypeOf(async function(){}).constructor
const read = new AsyncFunction('platform','location','fetch','document', fs.readFileSync('ios/AccountRead.js','utf8'))
const steam = new URL('https://steamcommunity.com/id/player/games/?tab=all')
const gog = new URL('https://www.gog.com/account')
const epic = new URL('https://www.epicgames.com/account/transactions/purchases')
function link(id,title,playtime,owner=id){
 const card={getAttribute:key=>key==='data-appid'?String(owner):null,
  querySelector:key=>({textContent:key.includes('hours_played')?playtime:title})}
 return {href:'https://store.steampowered.com/app/'+id+'/',textContent:title,querySelector:()=>null,
  closest:()=>playtime==null?null:card}
}
async function main(){
 const list=[link(730,'Game'),link(730,'Game','1.5 hrs'),link(99,'Wrong card','9 hrs',100),
  link(11,'Mins','42 分钟'),link(22,'Comma','1,5 hrs'),link(33,'Grouped','1,234.5 hrs'),
  link(44,'Mixed','2 小时 15 分钟'),link(55,'None','Coming soon'),link(66,'Short','< 1 hr')]
 const games=JSON.parse(await read('Steam',steam,assert.fail,{querySelectorAll:()=>list}))
 const lookup=id=>games.find(g=>g.appId===String(id))
 assert.equal(lookup(730).minutes,90)
 assert.equal(lookup(99),undefined)
 assert.equal(lookup(11).minutes,42)
 assert.equal(lookup(22).minutes,90)
 assert.equal(lookup(33).minutes,74070)
 assert.equal(lookup(44).minutes,135)
 assert.equal(lookup(55).minutes,undefined)
 assert.equal(lookup(66).minutes,undefined)
 assert.equal(games.length,7)
 const replies=values=>async()=>({ok:true,text:async()=>JSON.stringify(values.shift())})
 const game=id=>({id,title:'Sample '+id})
 const page=ids=>({products:ids.map(game),totalPages:2})
 for(const pages of [[page([1]),page([])],[page([1,2]),page([2,3])]]){
  await assert.rejects(read('GOG',gog,replies(pages)),/incomplete|overlap/)
 }
 await assert.rejects(read('GOG',gog,replies([page([1])])),/./)
 const loaded=await read('GOG',gog,replies([page([1]),page([2])]))
 assert.equal(JSON.parse(loaded).length,2)
 await assert.rejects(read('Epic',epic,replies([{orders:[],hasMore:true}])),/pagination/)
 await assert.rejects(read('Epic',epic,replies([{orders:[{items:[{offerId:'1',title:'Example'}]}],nextPageToken:'x'},{orders:[]}])) ,/pagination/)
 console.log('PASS: account cards, time formats, GOG page drift and interrupted Epic pages')
}
main().catch(error=>{console.error(error);process.exitCode=1})

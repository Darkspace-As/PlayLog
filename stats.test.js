const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const ctx={}
vm.runInNewContext(fs.readFileSync('web/identity.js','utf8'),ctx)
vm.runInNewContext(fs.readFileSync('web/stats.js','utf8'),ctx)
const a=new Date(2024,2,1)/1000
const rows=[{title:'A',start:a-1800,end:a+1800},{title:'B',start:a,end:a+3600}]
const feb=ctx.report(rows,2024,1),mar=ctx.report(rows,2024,2),year=ctx.report(rows,2024,null)
assert.equal(feb.days.length,29)
assert.equal(feb.seconds,1800)
assert.equal(mar.seconds,3600)
assert.equal(year.seconds,5400)
assert.equal(year.active,2)
assert.equal(year.days.length,366)
assert.equal(mar.ranking[0].title,'B')
assert.equal(ctx.report([],2024,0).seconds,0)
const today=new Date(2024,2,1,12)
const input=rows.map((x,i)=>({...x,platform:i?'GOG':'Epic'}))
for(const count of [7,30,90]){
 const r=ctx.rolling(input,count,-1,'',today)
 assert.equal(r.seconds,5400)
 assert.equal(r.days,2)
 assert.equal(r.bars.reduce((n,b)=>n+b.seconds,0),5400)
 assert.equal(ctx.rolling(input,count,-1,'Epic',today).seconds,3600)
}
assert.equal(ctx.rolling(input,7,6,'',today).seconds,3600)
assert.equal(ctx.rolling(input,7,5,'',today).seconds,1800)
assert.equal(ctx.rolling([{...rows[0],deleted:true}],7,-1,'',today).seconds,0)

const same=[{title:'Same',platform:'Steam',appId:'1',start:a,end:a+60},{title:'Same',platform:'Steam',appId:'2',start:a,end:a+60},{title:'Same',platform:'Steam',start:a,end:a+60},{title:'Same',platform:'GOG',appId:'1',start:a,end:a+60}]
assert.equal(ctx.gameIdentity(same).groups(same).size,4)
const unique=same.filter(x=>x.appId!=='2')
assert.equal(ctx.gameIdentity(unique).groups(unique).size,2)
assert.equal(ctx.report(same,2024,2).ranking.length,4)

const mergeRows=[
 {title:'Demo',platform:'Steam',appId:'11',kind:'library',minutes:100},
 {title:'Game Demo',platform:'GOG',appId:'22',kind:'library',minutes:80},
 {title:'Demo',platform:'Steam',start:a,end:a+120},
 {title:'Game Demo',platform:'GOG',appId:'22',start:a+60,end:a+180},
 {title:'Demo Redux',platform:'Steam',appId:'12',start:a,end:a+60}
]
const versions=[{id:'merged',title:'Demo',members:[{platform:'steam',appId:'11'},{platform:'gog',appId:'22'}]}]
const merged=ctx.gameIdentity(mergeRows,versions)
assert.equal(merged.groups(mergeRows).size,2)
assert.equal(merged.groups(mergeRows).get('group:merged').length,4)
assert.equal(merged.title(merged.groups(mergeRows).get('group:merged')),'Demo')
assert.equal(ctx.platformMinutes(merged.groups(mergeRows).get('group:merged')),100)
assert.equal(ctx.total(merged.groups(mergeRows).get('group:merged').filter(x=>!x.kind)),180)
assert.equal(ctx.gameIdentity(mergeRows,[]).groups(mergeRows).size,3)

// Historical reports use only valid, non-deleted actual session intervals.
const noisy=[...input,{...input[0],deleted:true,start:a,end:a+100000},
 {title:'Imported total',kind:'library',start:a,end:a+100000},
 {title:'Bad clock',start:a,end:a-10},{title:'Invalid',start:NaN,end:a+100000},
 {title:'Infinite',start:a,end:Infinity}]
assert.equal(ctx.total(noisy),5400)
assert.equal(ctx.report(noisy,2024,2).seconds,3600)
assert.equal(ctx.rolling(noisy,7,999,'',today).seconds,5400)
const dstStart=new Date(2024,2,10),dstEnd=new Date(2024,2,11)
const daylight=ctx.report([{title:'DST fixture',start:dstStart/1000,end:dstEnd/1000}],2024,2)
assert.equal(daylight.days[9].seconds,(dstEnd-dstStart)/1000)

// Home summary uses the same interval union and local calendar boundaries.
const home=ctx.todaySummary(noisy,today)
assert.equal(home.days.length,7)
assert.equal(home.today,3600)
assert.equal(home.seconds,5400)
assert.equal(home.active,2)
const dstHome=ctx.todaySummary([{start:dstStart/1000,end:dstEnd/1000}],new Date(2024,2,10,12))
assert.equal(dstHome.today,(dstEnd-dstStart)/1000)
assert.equal(dstHome.active,1)
assert.equal(ctx.todaySummary([{kind:'library',start:a,end:a+5400}],today).seconds,0)

const touch=[{start:a-1800,end:a+1800},{start:a,end:a},{start:a-60,end:a},{start:a+86400,end:a+86400}]
assert.equal(touch.filter(x=>ctx.sessionTouches(x,a,new Date(2024,2,2)/1000)).length,2)
assert.equal(ctx.sessionTouches({start:dstStart/1000,end:dstEnd/1000},dstStart/1000,dstEnd/1000),true)
assert.equal(ctx.sessionTouches({start:dstEnd/1000,end:dstEnd/1000},dstStart/1000,dstEnd/1000),false)

// Deterministic large and overlapping data; compare merged-interval queries to
// an independent copy of the simple sorted sweep (including DST boundaries).
const reference=(rows,a=0,b=Infinity)=>{
 let boundary=a,sum=0
 for(const x of rows.filter(r=>r&&!r.deleted&&r.kind!=='library'&&Number.isFinite(r.start)&&Number.isFinite(r.end)&&r.start>=0&&r.end>r.start).sort((l,r)=>l.start-r.start)){
  sum+=Math.max(0,Math.min(x.end,b)-Math.max(boundary,x.start));boundary=Math.max(boundary,x.end)
 }
 return sum
}
const history=Array.from({length:1400},(_,i)=>{
 const start=new Date(2024,0,1)/1000+(i*2718281)%(366*86400)
 return {id:'history-'+i,title:'Fixture '+i%29,platform:i%2?'Steam':'Epic',start,end:start+(i%11)*2200,deleted:i%19===0}
})
history.push({start:a-86400*4,end:a+86400*4,title:'Long',platform:'Steam'},{start:a,end:a,title:'Zero',platform:'Epic'})
const original=JSON.stringify(history)
const union=ctx.mergedPlayIntervals(history)
for(let i=1;i<union.length;i++)assert(union[i-1][1]<union[i][0])
for(let i=0;i<85;i++){
 const from=new Date(2024,0,1+i*4)/1000,to=new Date(2024,0,1+i*4+5)/1000
 assert.equal(ctx.intervalSeconds(union,from,to),reference(history,from,to))
 assert.equal(ctx.total(history,from,to),reference(history,from,to))
}
const annual=ctx.report(history,2024,null)
for(let i=0;i<annual.days.length;i++){
 const start=annual.days[i].day,stop=new Date(start);stop.setDate(stop.getDate()+1)
 assert.equal(annual.days[i].seconds,reference(history,start/1000,stop/1000))
}
for(const count of [7,30,90])for(const index of [-1,0,2]){
 const r=ctx.rolling(history,count,index,'Steam',new Date(2024,10,10,12))
 assert.equal(r.seconds,reference(history.filter(x=>x.platform==='Steam'),r.a,r.b))
 let active=0
 for(let d=new Date(r.a*1000);d/1000<r.b;){
  const start=d/1000;d.setDate(d.getDate()+1)
  if(reference(history.filter(x=>x.platform==='Steam'),start,d/1000))active++
 }
 assert.equal(r.days,active)
}
assert.equal(JSON.stringify(history),original,'stats never modify the input')

const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const ctx={}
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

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

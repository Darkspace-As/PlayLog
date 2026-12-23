// Synthetic CPU-only performance baseline. No real records, network or DOM.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const {performance}=require('node:perf_hooks')
const context=vm.createContext({})
for(const file of ['identity','stats'])vm.runInContext(fs.readFileSync(__dirname+'/../../web/'+file+'.js','utf8'),context)
const rows=Array.from({length:10000},(_,i)=>{
 const start=Date.UTC(2024,0,1)/1000+(i*2718281)%(366*86400)
 return {id:'fixture-'+i,title:'Fixture game '+i%240,platform:i%3?'Steam':'GOG',appId:String(i%240+1),start,end:start+900+(i%13)*600,rev:i+1}
})
const anchor=new Date(2024,11,31,12),year=2024
const elapsed=(label,fn)=>{
 const values=[]
 // One warm-up, five measured runs. No timing assertion on shared hardware.
 const expected=fn()
 for(let i=0;i<5;i++){const start=performance.now(),value=fn();values.push(performance.now()-start);assert.equal(value,expected)}
 return {operation:label,medianMs:Number(values.sort((a,b)=>a-b)[2].toFixed(2)),result:expected}
}
const report=()=>{const r=context.report(rows,year,null);assert.equal(r.days.length,366);assert.equal(r.seconds,r.days.reduce((n,d)=>n+d.seconds,0));return r.seconds}
const rolling=()=>{const r=context.rolling(rows,90,-1,'',anchor);assert.equal(r.seconds,r.bars.reduce((n,b)=>n+b.seconds,0));return r.seconds}
const today=()=>context.todaySummary(rows,anchor).seconds
const filter=()=>context.footprintRows(rows,'Steam','game 41').length
console.log(JSON.stringify({runtime:process.version,timezone:Intl.DateTimeFormat().resolvedOptions().timeZone,rows:rows.length,runs:5,measurements:[elapsed('year report',report),elapsed('90-day report',rolling),elapsed('7-day summary',today),elapsed('search/filter',filter)]},null,2))

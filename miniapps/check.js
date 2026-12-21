'use strict'
const fs=require('node:fs')
const {parse,view}=require('./core.js')
const ids=new Set()
const paths=process.argv.slice(2)
if(!paths.length){
  console.error('用法: node miniapps/check.js miniapps/examples/week.json')
  process.exitCode=1
}
for(const path of paths){
  try{
    if(fs.statSync(path).size>8192)throw Error('清单上限为 8192 字节')
    const app=parse(fs.readFileSync(path,'utf8'))
    if(ids.has(app.id))throw Error('批次中 id 重复')
    ids.add(app.id)
    console.log(app.id,app.name,view(app,{'week.minutes':285,'week.activeDays':4,'library.backlog':12}))
  }catch(e){console.error(path,e.message);process.exitCode=1}
}

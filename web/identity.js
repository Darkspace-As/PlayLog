function normalizedGameValue(x){return String(x??'').trim().normalize('NFKC').toLowerCase()}
function memberKey(m){return JSON.stringify([normalizedGameValue(m.platform),String(m.appId??'').trim()])}
function gameIdentity(rows,links=[]){
 const normalized=normalizedGameValue,join=values=>JSON.stringify(values)
 const titleKey=x=>join([normalized(x.platform),normalized(x.title)])
 const candidates=new Map(),aliases=new Map(),titles=new Map()
 for(const group of links){titles.set('group:'+group.id,group.title);for(const member of group.members)aliases.set(memberKey(member),'group:'+group.id)}
 for(const x of rows){
  if(x.deleted)continue
  const app=String(x.appId??'').trim()
  if(!app)continue
  const key=titleKey(x)
  if(!candidates.has(key))candidates.set(key,new Set())
  candidates.get(key).add(app)
 }
 const appID=x=>{
  const app=String(x.appId??'').trim(),ids=candidates.get(titleKey(x))
  return app||(ids?.size===1?[...ids][0]:'')
 }
 const member=x=>{const appId=appID(x);return appId?{platform:normalized(x.platform),appId}:null}
 const key=x=>{const m=member(x),platform=normalized(x.platform);return m?(aliases.get(memberKey(m))||join([platform,'id',m.appId])):join([platform,'title',normalized(x.title)])}
 const groups=items=>{const groups=new Map();for(const row of items){const id=key(row);if(!groups.has(id))groups.set(id,[]);groups.get(id).push(row)}return groups}
 const title=(items)=>titles.get(key(items[0]||{}))||gameTitle(items)
 return {key,appID,member,groups,title}
}
function gameTitle(rows){return rows.find(x=>x.kind==='library')?.title||rows[0]?.title||''}
function knownPlatformMinutes(rows,index){
 return rows.filter(x=>x.kind==='library').map(x=>{
  const observation=index?steamObservation(x,index):undefined
  return observation?observation.minutes:x.minutes
 }).filter(x=>Number.isInteger(x)&&x>=0)
}
function platformMinutes(rows,index){
 const values=knownPlatformMinutes(rows,index)
 // A merged archive can include multiple accounts. Never sum unverified overlaps.
 return values.length?Math.max(...values):null
}
function currentGameGroups(){return typeof state!=='undefined'?(typeof localStorage!=='undefined'&&!archiveCredential()?state.localGroups?.groups:state.groups?.groups)||[]:[]}

function steamActivityIndex(accounts){
 const index=new Map()
 for(const account of Array.isArray(accounts)?accounts:[]){
  if(!account||!Array.isArray(account.entries))continue
  for(const game of account.entries){
   if(!game||typeof game.appId!=='string')continue
   index.set(JSON.stringify([account.uid,game.appId]),{...game,synced:account.synced,failed:account.failed,automatic:account.automatic})
  }
 }
 return index
}
function steamObservation(row,index){
 return row.platform==='Steam'&&row.kind==='library'?index.get(JSON.stringify([row.account,row.appId])):undefined
}
function steamRecentMinutes(rows,index){
 const values=rows.map(r=>steamObservation(r,index)?.recentMinutes).filter(n=>Number.isInteger(n)&&n>=0)
 return values.length?Math.max(...values):null
}
function lastGameActivity(rows,index){
 return rows.reduce((latest,r)=>Math.max(latest,r.end||0,steamObservation(r,index)?.lastPlayed||0),0)
}

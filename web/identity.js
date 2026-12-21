function gameIdentity(rows){
 const normalized=x=>String(x??'').trim().normalize('NFKC').toLowerCase()
 const join=values=>JSON.stringify(values)
 const titleKey=x=>join([normalized(x.platform),normalized(x.title)])
 const candidates=new Map()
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
 const key=x=>{const id=appID(x),platform=normalized(x.platform);return join(id?[platform,'id',id]:[platform,'title',normalized(x.title)])}
 const groups=items=>{const groups=new Map();for(const row of items){const id=key(row);if(!groups.has(id))groups.set(id,[]);groups.get(id).push(row)}return groups}
 return {key,appID,groups}
}
function gameTitle(rows){return rows.find(x=>x.kind==='library')?.title||rows[0]?.title||''}

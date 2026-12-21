// Executed only in an explicitly opened login sheet, on an approved account page.
if (location.protocol !== 'https:' || !location.pathname.startsWith('/account')) throw Error('origin')
const games = new Map()
const add = (title,id,image) => {
 if (typeof title !== 'string' || !title.trim()) return
 const appId=String(id || title.trim())
 let cover=''
 if(image && platform==='GOG'){
  const url=new URL(image,location.href)
  if(url.protocol==='https:' && url.hostname.endsWith('.gog-statics.com')) cover=url.href
 }
 games.set(appId,{title:title.trim(),appId,cover})
}
async function read(path){
 const response=await fetch(path,{credentials:'same-origin',mode:'same-origin',redirect:'error',cache:'no-store'})
 if(!response.ok)throw Error('login')
 return response.json()
}
if(platform==='GOG' && ['www.gog.com','gog.com'].includes(location.hostname)){
 for(let page=1;page<=200;page++){
  const data=await read('/account/getFilteredProducts?mediaType=1&page='+page)
  if(!Array.isArray(data.products)||!Number.isInteger(Number(data.totalPages)))throw Error('format')
  for(const game of data.products)add(game.title,game.id,game.image)
  if(page>=Number(data.totalPages))break
  if(page===200)throw Error('limit')
 }
}else if(platform==='Epic' && ['accounts.epicgames.com','www.epicgames.com'].includes(location.hostname)){
 let token=''
 const seen=new Set()
 for(let page=0;page<200;page++){
  const query=new URLSearchParams({pageSize:'40',sortBy:'DATE',sortDir:'DESC',nextPageToken:token})
  const data=await read('/account/v2/payment/ajaxGetOrderHistory?'+query)
  if(!Array.isArray(data.orders))throw Error('format')
  for(const order of data.orders){
   if(/cancel|refund|fail|pending/i.test(String(order.orderStatus||order.status)))continue
   for(const item of order.items||[])add(item.description||item.title,item.catalogItemId||item.offerId)
  }
  token=data.nextPageToken
  if(!token)break
  if(seen.has(token)||page===199)throw Error('pagination')
  seen.add(token)
 }
}else throw Error('origin')
return JSON.stringify([...games.values()])

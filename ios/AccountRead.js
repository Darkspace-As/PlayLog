// Executed only in an explicitly opened login sheet, on an approved account page.
const path=location.pathname.replace(/^\/[a-z]{2}(-[A-Za-z]{2})?\//,'/')
const steamPage=platform==='Steam' && location.hostname==='steamcommunity.com' && /^\/(profiles|id)\/[^/]+\/games\/?$/.test(location.pathname)
if (location.protocol !== 'https:' || (!steamPage && !(path==='/account'||path.startsWith('/account/')))) throw Error('origin')
const games = new Map()
const deadline=Date.now()+90000
const MAX_BYTES=4*1024*1024
const add = (title,id,image) => {
 if (typeof title !== 'string' || !title.trim() || title.trim().length>300 || !['string','number'].includes(typeof id) || !/^[A-Za-z0-9_.:-]{1,200}$/.test(String(id))) throw Error('item identity')
 const appId=String(id)
 let cover=''
 if(image && platform==='GOG'){
  try{const url=new URL(image,location.href);if(url.protocol==='https:' && url.hostname.endsWith('.gog-statics.com')&&!url.username&&!url.password) {url.search='';url.hash='';if(url.href.length<=2000)cover=url.href}}catch{}
 }
 const old=games.get(appId)
 if(old&&old.title!==title.trim())throw Error('conflicting identity')
 games.set(appId,{title:title.trim(),appId,cover:cover||old?.cover||''})
 if(games.size>10000)throw Error('limit')
}
async function read(path){
 const remaining=deadline-Date.now()
 if(remaining<=0)throw Error('timeout')
 const controller=new AbortController()
 const timer=setTimeout(()=>controller.abort(),Math.min(12000,remaining))
 try{
  const response=await fetch(path,{credentials:'same-origin',mode:'same-origin',redirect:'error',cache:'no-store',signal:controller.signal})
  if(!response.ok)throw Error('login')
  const length=response.headers?.get('content-length')
  if(length&&Number(length)>MAX_BYTES)throw Error('limit')
  // Read-only account responses; never send upstream cookies or the raw JSON to PlayLog.
  if(typeof response.text==='function'){
   const body=await response.text()
   if(body.length>MAX_BYTES||new TextEncoder().encode(body).length>MAX_BYTES)throw Error('limit')
   return JSON.parse(body)
  }
  return await response.json()
 }finally{clearTimeout(timer)}
}
if(steamPage){
 // Read only game cards rendered on the library page. No cookies or login fields.
 for(const link of document.querySelectorAll('a[href]')){
  let url
  try { url=new URL(link.href) } catch { continue }
  if(url.origin!=='https://store.steampowered.com')continue
  const match=url.pathname.match(/^\/app\/([1-9]\d{0,9})(?:\/|$)/)
  if(!match||games.has(match[1]))continue
  const card=link.closest?.('.gameListRow, .gameListRowItem, [data-appid]')
  const title=(card?.querySelector('.gameListRowItemName, .game_name')?.textContent||link.querySelector('img')?.alt||link.textContent||link.title||'').trim()
  let fallback=''
  try {fallback=decodeURIComponent(url.pathname.split('/')[3]||'').replaceAll('_',' ')}catch{}
  const name=(!title||/^(store page|商店页面|商店|visit store page)$/i.test(title))?fallback:title
  if(name && name.length<=300){
   add(name,match[1])
   games.get(match[1]).cover='https://cdn.cloudflare.steamstatic.com/steam/apps/'+match[1]+'/library_600x900.jpg'
  }
 }
}else if(platform==='GOG' && ['www.gog.com','gog.com'].includes(location.hostname)){
 let total=null
 const seenPages=new Set()
 for(let page=1;page<=200;page++){
  let data
  try {data=await read('/account/getFilteredProducts?mediaType=1&page='+page)}
  catch(error){
   // Preview visible library cards only when the first library request is unavailable.
   if(page!==1 || typeof document==='undefined'||!/^\/account(?:\/games)?\/?$/.test(path))throw error
   for(const card of document.querySelectorAll('.product-tile[data-product-id], .product-row[data-product-id]')){
    const id=card.getAttribute('data-product-id')
    const title=card.querySelector('.product-tile__title, .product-row__title')?.textContent?.trim()
    if(title && /^\d+$/.test(id)) add(title,id)
   }
   if(!games.size)throw error
   break
  }
  if(page===1 && Number(data.totalPages)===0 && data.products?.length===0)break
  const pages=Number(data.totalPages)
  if(!Array.isArray(data.products)||!Number.isInteger(pages)||pages<1||pages>200||(total!==null&&total!==pages))throw Error('format')
  total=pages
  if(page<total&&!data.products.length)throw Error('incomplete page')
  const signature=JSON.stringify(data.products.map(g=>String(g.id)).sort())
  if(seenPages.has(signature))throw Error('repeated page')
  seenPages.add(signature)
  for(const game of data.products)add(game.title,game.id,game.image)
  if(page>=total)break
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
   if(!order||typeof order!=='object')throw Error('format')
   if(/cancel|refund|fail|pending|chargeback|revers/i.test(String(order.orderStatus||order.status)))continue
   if(!Array.isArray(order.items))throw Error('format')
   for(const item of order.items)add(item.description||item.title,item.catalogItemId||item.offerId)
  }
  token=data.nextPageToken
  if(token==null||token==='')break
  if(typeof token!=='string'||token.length>4096||!data.orders.length)throw Error('pagination')
  if(seen.has(token)||page===199)throw Error('pagination')
  seen.add(token)
 }
}else throw Error('origin')
return JSON.stringify([...games.values()])

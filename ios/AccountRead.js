// Executed only in an explicitly opened login sheet, on an approved account page.
const path=location.pathname.replace(/^\/[a-z]{2}(-[A-Za-z]{2})?\//,'/')
const steamPage=platform==='Steam' && location.hostname==='steamcommunity.com' && /^\/(profiles|id)\/[^/]+\/games\/?$/.test(location.pathname)
const consolePage=(platform==='PSN' && location.hostname==='psnprofiles.com' && /^\/[^/]+\/?$/.test(location.pathname)) ||
 (platform==='Xbox' && location.hostname==='www.xbox.com' && path.startsWith('/play/user/')) ||
 (platform==='Switch' && ['ec.nintendo.com','accounts.nintendo.com'].includes(location.hostname))
if(location.protocol!=='https:' || (location.port && location.port!=='443') || (!consolePage && !steamPage && !(path==='/account'||path.startsWith('/account/'))))throw Error('origin')
const games = new Map()
const progress=globalThis.playlogReadState={page:1,count:0}
const deadline=Date.now()+90000
const MAX_BYTES=4*1024*1024
const add = (title,id,image) => {
 if (typeof title !== 'string' || !title.trim() || title.trim().length>300 || !['string','number'].includes(typeof id) || !/^[A-Za-z0-9_.:-]{1,200}$/.test(String(id))) throw Error('item identity')
 const appId=String(id)
 let cover=''
 for(const source of Array.isArray(image)?image:[image]){
  if(typeof source!=='string'||!source||!['GOG','Epic','PSN','Xbox','Switch'].includes(platform))continue
  try{
   const url=new URL(source,location.href),host=url.hostname
   const trusted={GOG:['gog-statics.com'],Epic:['epicgames.com','unrealengine.com'],
     PSN:['psnprofiles.com','playstation.net'],Xbox:['xboxlive.com','xbox.com','microsoft.com'],
     Switch:['nintendo.com','nintendo.net','nintendo.co.jp']}[platform]
   if(url.protocol==='https:' && !url.port && !url.username && !url.password && trusted.some(domain=>host.endsWith('.'+domain))){
    url.search='';url.hash=''
    if(platform==='GOG'&&!/\.(?:png|jpe?g|webp|avif)$/i.test(url.pathname))url.pathname+='.jpg'
    if(url.href.length<=2000){cover=url.href;break}
   }
  }catch{}
 }
 const old=games.get(appId)
 if(old&&old.title!==title.trim())throw Error('conflicting identity')
 games.set(appId,{title:title.trim(),appId,cover:cover||old?.cover||''})
 progress.count=games.size
 if(games.size>10000)throw Error('limit')
}
async function read(path){
 const remaining=deadline-Date.now()
 if(remaining<=0)throw Error('timeout')
 const controller=new AbortController()
 const timer=setTimeout(()=>controller.abort(),Math.min(12000,remaining))
 try{
  const response=await fetch(path,{credentials:'same-origin',mode:'same-origin',redirect:'error',cache:'no-store',signal:controller.signal})
  if(response.status===401)throw Error('playlog-sign-in-required')
  if(!response.ok)throw Error('unavailable')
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
function minutes(text){
 const value=(text||'').normalize('NFKC').trim()
 if(/[<>≤≥]|不足|少于|less than/i.test(value))return
 // A decimal comma is not a thousands separator. Leave ambiguous text unset.
 const hours=value.match(/(?:^|[^\d.,-])(\d[\d.,]*)\s*(?:小时|時間|hours?|hrs?)(?![a-z])/i)
 const mins=value.match(/(?:^|[^\d.,-])(\d{1,8})\s*(?:分钟|分鐘|分|minutes?|mins?)(?![a-z])/i)
 if(!hours)return mins && +mins[1]<=100000000 ? +mins[1] : undefined
 let n=hours[1]
 if(/^\d{1,3}(,\d{3})+(\.\d+)?$/.test(n))n=n.replaceAll(',','')
 else if(/^\d{1,3}(\.\d{3})+(,\d+)?$/.test(n))n=n.replaceAll('.','').replace(',','.')
 else if(/^\d+,\d{1,2}$/.test(n))n=n.replace(',','.')
 if(!/^\d+(\.\d+)?$/.test(n)||+n>=1000000)return
 const extra=mins && mins.index>hours.index && +mins[1]<60 && Number.isInteger(+n) ? +mins[1] : 0
 return Math.round(+n*60)+extra
}
if(consolePage){
 // Only visible game rows. Never collect order numbers, email or payment details.
 const selector=platform==='PSN' ? '#gamesTable tr, .game-row' : platform==='Xbox' ?
    '[data-testid="game-achievements"], a[href*="/achievements/"], [data-title-id]' :
    '[data-nsa-id], [data-software-id], .purchase-history-item, .transaction-item'
 for(const card of document.querySelectorAll(selector)){
  if(card.hidden||card.getAttribute('aria-hidden')==='true')continue
  const anchor=card.querySelector('a[href*="/trophies/"], a[href*="/products/"], a[href*="/store/"]')
  const title=(card.querySelector('.title, .game-title, .product-name, [data-testid="game-title"], h3')?.textContent||anchor?.textContent||card.querySelector('img')?.alt||'').trim()
  const id=card.getAttribute('data-title-id')||card.getAttribute('data-nsa-id')||card.getAttribute('data-software-id')||
    anchor?.href?.match(/\/(?:trophies|products|store)\/([A-Za-z0-9_-]+)/)?.[1]||card.href?.match(/\/achievements\/(\d+)/)?.[1]
  if(!id||!title||title.length>300||!/^[A-Za-z0-9_.:-]{1,200}$/.test(id))continue
  const art=card.querySelector('img')
  add(title,id,[art?.currentSrc,art?.getAttribute?.('data-src'),art?.src])
  const text=card.innerText||card.textContent||''
  const count=text.match(/(\d{1,5})\s*(?:\/|of)\s*(\d{1,5})\s*(?:trophies|achievements|奖杯|成就)/i)
  if(platform!=='Switch' && count && +count[1]<=+count[2])Object.assign(games.get(id),{earned:+count[1],total:+count[2]})
  if(platform==='Switch')games.get(id).minutes=minutes(text)
 }
}else if(steamPage){
 // Read only game cards rendered on the library page. No cookies or login fields.
 const cards=new Map()
 for(const link of document.querySelectorAll('a[href]')){
  let url
  try { url=new URL(link.href) } catch { continue }
  if(url.origin!=='https://store.steampowered.com')continue
  const match=url.pathname.match(/^\/app\/([1-9]\d{0,9})(?:\/|$)/)
  if(!match)continue
  const card=link.closest?.('.gameListRow, .gameListRowItem, [data-appid]')
  const owner=card?.getAttribute?.('data-appid')
  if(owner && owner!==match[1])continue
  const title=(card?.querySelector('.gameListRowItemName, .game_name')?.textContent||link.querySelector('img')?.alt||link.textContent||link.title||'').trim()
  let fallback=''
  try {fallback=decodeURIComponent(url.pathname.split('/')[3]||'').replaceAll('_',' ')}catch{}
  const name=(!title||/^(store page|商店页面|商店|visit store page)$/i.test(title))?fallback:title
  if(name && name.length<=300){
   const time=card?.querySelector('.hours_played, .gameListRowItemHours, [data-testid="playtime"]')?.textContent
   const duration=minutes(time)
   const prior=cards.get(match[1])
   const quality=(card?4:0)+(duration!=null?2:0)+(name===fallback?0:1)
   if(!prior||prior.quality<quality)cards.set(match[1],{name,duration,quality})
   if(cards.size>10000)throw Error('limit')
  }
 }
 // Some layouts have no store link. Require an explicit ID and title on
 // the same visible library card. Do not infer ownership from names.
 for(const card of document.querySelectorAll('.gameListRow[data-appid], .gameListRowItem[data-appid], [data-testid="game-card"][data-appid]')){
  if(card.hidden||card.getAttribute?.('aria-hidden')==='true')continue
  const id=card.getAttribute?.('data-appid')
  if(!id||!/^[1-9]\d{0,9}$/.test(id))continue
  const name=card.querySelector('.gameListRowItemName, .game_name, [data-testid="game-title"]')?.textContent?.trim()
  if(!name||name.length>300)continue
  const duration=minutes(card.querySelector('.hours_played, .gameListRowItemHours, [data-testid="playtime"]')?.textContent)
  const prior=cards.get(id)
  if(!prior)cards.set(id,{name,duration})
  else if(prior.duration==null && duration!=null)prior.duration=duration
  if(cards.size>10000)throw Error('limit')
 }
 for(const [id,card] of cards){
  add(card.name,id)
  games.get(id).minutes=card.duration
  games.get(id).cover='https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/'+id+'/library_600x900.jpg'
 }
}else if(platform==='GOG' && ['www.gog.com','gog.com'].includes(location.hostname)){
 let total=null
 const seenPages=new Set()
 for(let page=1;page<=200;page++){
  progress.page=page
  let data
  try {data=await read('/account/getFilteredProducts?mediaType=1&page='+page)}
  catch(error){
   // Preview visible library cards only when the first library request is unavailable.
   if(error.message==='playlog-sign-in-required'||page!==1 || typeof document==='undefined'||!/^\/account(?:\/games)?\/?$/.test(path))throw error
   for(const card of document.querySelectorAll('.product-tile[data-product-id], .product-row[data-product-id]')){
    const id=card.getAttribute('data-product-id')
    const title=card.querySelector('.product-tile__title, .product-row__title')?.textContent?.trim()
    const art=card.querySelector('img')
    if(title && /^\d+$/.test(id)) add(title,id,[art?.currentSrc,art?.getAttribute?.('data-src'),art?.src])
   }
   if(!games.size)throw error
   break
  }
  if(page===1 && Number(data.totalPages)===0 && data.products?.length===0)break
  const pages=Number(data.totalPages)
  if(!Array.isArray(data.products)||!Number.isInteger(pages)||pages<1||pages>200||(total!==null&&total!==pages))throw Error('format')
  total=pages
  if(total>1&&!data.products.length)throw Error('incomplete page')
  const signature=JSON.stringify(data.products.map(g=>String(g.id)).sort())
  if(seenPages.has(signature))throw Error('repeated page')
  seenPages.add(signature)
  for(const game of data.products){
   if(games.has(String(game.id)))throw Error('overlapping pages')
   add(game.title,game.id,[game.image,game.images?.logo,game.images?.background])
  }
  if(page>=total)break
  if(page===200)throw Error('limit')
 }
}else if(platform==='Epic' && ['accounts.epicgames.com','www.epicgames.com'].includes(location.hostname)){
 let token=''
 const seen=new Set()
 for(let page=0;page<200;page++){
  progress.page=page+1
  const query=new URLSearchParams({pageSize:'40',sortBy:'DATE',sortDir:'DESC',nextPageToken:token})
  const data=await read('/account/v2/payment/ajaxGetOrderHistory?'+query)
  if(!Array.isArray(data.orders))throw Error('format')
  for(const order of data.orders){
   if(!order||typeof order!=='object')throw Error('format')
   if(/cancel|refund|fail|pending|chargeback|revers/i.test(String(order.orderStatus||order.status)))continue
   if(!Array.isArray(order.items))throw Error('format')
   for(const item of order.items){
    const images=Array.isArray(item.keyImages)?item.keyImages:[]
    const preferred=['DieselGameBoxTall','OfferImageTall','DieselGameBox','OfferImageWide','Thumbnail']
    const art=preferred.map(type=>images.find(i=>i?.type===type)?.url)
    add(item.description||item.title,item.catalogItemId||item.offerId,[...art,item.imageUrl,item.image])
   }
  }
  token=data.nextPageToken
  if(page>0&&!data.orders.length)throw Error('pagination')
  if(token==null||token===''){
   if(data.hasMore===true)throw Error('pagination')
   break
  }
  if(typeof token!=='string'||token.length>4096||!data.orders.length)throw Error('pagination')
  if(seen.has(token)||page===199)throw Error('pagination')
  seen.add(token)
 }
}else throw Error('origin')
return JSON.stringify([...games.values()])

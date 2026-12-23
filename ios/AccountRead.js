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
const checkCancelled=()=>{if(progress.cancelled)throw Error('playlog-cancelled')}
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
    if(url.href.length<=2000){cover=url.href;break}
   }
  }catch{}
 }
 const old=games.get(appId)
 if(old&&old.title!==title.trim())throw Error('conflicting identity')
 // Epic history is newest first. Repeated purchases/claims must not erase
 // already observed product classification/link or replace a newer good image.
 if(old)games.set(appId,{...old,cover:old.cover||cover})
 else games.set(appId,{title:title.trim(),appId,cover})
 progress.count=games.size
 if(games.size>10000)throw Error('limit')
}
async function read(path,html=false){
 checkCancelled()
 const remaining=deadline-Date.now()
 if(remaining<=0)throw Error('timeout')
 const controller=new AbortController()
 const timer=setTimeout(()=>controller.abort(),Math.min(12000,remaining))
 try{
  const response=await fetch(path,{credentials:'same-origin',mode:'same-origin',redirect:'error',cache:'no-store',signal:controller.signal})
  if(response.status===401)throw Error('playlog-sign-in-required')
  checkCancelled()
  if(!response.ok)throw Error('unavailable')
  const length=response.headers?.get('content-length')
  if(length&&Number(length)>MAX_BYTES)throw Error('limit')
  // Read-only account responses; never send upstream cookies or the raw JSON to PlayLog.
  if(typeof response.text==='function'){
   const body=await response.text()
   if(body.length>MAX_BYTES||new TextEncoder().encode(body).length>MAX_BYTES)throw Error('limit')
   return html?body:JSON.parse(body)
  }
  if(html)throw Error('format')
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
 function collectConsole(doc){
 for(const card of doc.querySelectorAll(selector)){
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
  const timeText=card.querySelector?.('.playtime, .play-time, [data-testid="playtime"]')?.textContent
  const reported=minutes(timeText)??(platform==='Switch'?minutes(text):undefined)
  if(reported!=null)games.get(id).minutes=reported
 }
 }
 collectConsole(document)
 // Public PSNProfiles can expose explicit next links. Follow only sequential
 // pages of this exact player, never a new origin or a different account.
 if(platform==='PSN'&&typeof DOMParser==='function'&&typeof document.querySelector==='function'){
  let doc=document,previous=Number(new URL(location.href).searchParams.get('page')||'1')
  const origin='https://psnprofiles.com',owner=location.pathname.replace(/\/$/,'')
  for(let step=1;step<100;step++){
   const link=doc.querySelector('a[rel="next"], a.next, .pagination a[aria-label="Next"]')
   if(!link)break
   const raw=link.getAttribute('href')
   if(!raw)throw Error('pagination')
   const next=new URL(raw,origin+owner+'?page='+previous)
   const page=Number(next.searchParams.get('page'))
   if(next.origin!==origin||next.username||next.password||next.pathname.replace(/\/$/,'')!==owner||
     !Number.isInteger(page)||page!==previous+1||page>100||[...next.searchParams.keys()].some(x=>x!=='page'))throw Error('pagination')
   const count=games.size
   doc=new DOMParser().parseFromString(await read(next.pathname+next.search,true),'text/html')
   collectConsole(doc)
   if(games.size===count)throw Error('incomplete page')
   progress.page=page;previous=page
   if(step===99&&doc.querySelector('a[rel="next"], a.next, .pagination a[aria-label="Next"]'))throw Error('limit')
  }
 }
}else if(steamPage){
 // Read only game cards rendered on the library page. No cookies or login fields.
 const cards=new Map()
 const appID=link=>{
  try {
   const url=new URL(link.href,location.href)
   if(!['https://store.steampowered.com','https://steamcommunity.com'].includes(url.origin))return
   return url.pathname.match(/^\/app\/([1-9]\d{0,9})(?:\/|$)/)?.[1]
  }catch{}
 }
 const rowSelector='.gameListRow, .gameListRowItem, [data-appid], [class*="gamelistitem" i], [class*="gameslistitem" i], [class*="gamelistrow" i], [data-testid="game-card"]'
 const imageSelector='img[src*="/apps/"], img[data-src*="/apps/"], img[srcset*="/apps/"], img[data-srcset*="/apps/"]'
 const titleSelector='.gameListRowItemName, .game_name, [data-testid="game-title"], [class*="gamename" i], [class*="gametitle" i]'
 const timeSelector='.hours_played, .gameListRowItemHours, [data-testid="playtime"], [class*="playtime" i]'
 const hidden=card=>card?.hidden||card?.getAttribute?.('aria-hidden')==='true'
 let scrollSample
 function imageID(image){
  if(!image)return
  for(const source of [image.currentSrc,image.getAttribute?.('data-src'),image.src,...((image.getAttribute?.('srcset')||'')+','+(image.getAttribute?.('data-srcset')||'')).split(',').map(value=>value.trim().split(/\s+/)[0])]){
   if(!source)continue
   try{
    const url=new URL(source,location.href)
    if(url.protocol==='https:'&&!url.port&&!url.username&&!url.password&&
      (url.hostname.endsWith('.steamstatic.com')||url.hostname==='steamcdn-a.akamaihd.net')){
     const id=url.pathname.match(/\/apps\/([1-9]\d{0,9})\//)?.[1]
     if(id)return id
    }
   }catch{}
  }
 }
 const totalLabel=/(?:总游玩时间|总游戏时间|总时长|總遊玩時間|總遊戲時間|累计游玩时间|累計遊玩時間|遊玩總時間|total playtime|total time played|hours played|playtime total)\s*[:：]?\s*([^\n]+)/i
 const scoreLabel=/(?:成就|achievements?)\s*[:：]?\s*(\d{1,5})\s*\/\s*(\d{1,5})/i
 function plausibleTitle(value){
  const title=(value||'').trim()
  return title&&title.length<=300&&!/^(?:store page|商店页面|商店|visit store page|成就|achievements|game logo|game cover|capsule|header|library|cover|image)$/i.test(title)&&!totalLabel.test(title)&&!scoreLabel.test(title)?title:''
 }
 // Modern CSS-module names can change without changing the visible card.
 // Infer only a bounded ancestor of a trusted app image, containing that one
 // app and an explicit total-time or achievement marker. Never use a whole list.
 function inferredRow(image,id){
  let card=image.parentElement
  for(let depth=0;card&&depth<6;depth++,card=card.parentElement){
   if(hidden(card)||card===document.body||card===document.documentElement)break
   const ids=new Set([...(card.querySelectorAll?.(imageSelector)||[])].map(imageID).filter(Boolean))
   const links=[...(card.querySelectorAll?.('a[href]')||[])].map(appID).filter(Boolean)
   for(const linked of links)ids.add(linked)
   const owner=card.getAttribute?.('data-appid')
   if((owner&&owner!==id)||ids.size!==1||!ids.has(id))break
   const body=card.innerText||card.textContent||''
   if((totalLabel.test(body)||scoreLabel.test(body))&&body.length<=1200)return card
  }
 }
 function capture(id,card,link,image,inferred=false){
  if(!id||!/^[1-9]\d{0,9}$/.test(id)||hidden(card))return
  const owner=card?.getAttribute?.('data-appid')
  if(owner&&owner!==id)return
  const body=card?.innerText||card?.textContent||''
  const title=[card?.querySelector?.(titleSelector)?.textContent,card?.querySelector?.('h2,h3,h4')?.textContent,
    image?.alt,link?.querySelector?.('img')?.alt,link?.textContent,link?.title,
    ...(inferred?body.split(/\n/).map(value=>value.trim()).filter(Boolean).slice(0,1):[])].map(plausibleTitle).find(Boolean)||''
  let fallback=''
  try{fallback=decodeURIComponent(new URL(link.href).pathname.split('/')[3]||'').replaceAll('_',' ')}catch{}
  const name=title||plausibleTitle(fallback)
  if(!name||name.length>300)return
  const totalTime=body.match(totalLabel)
  const duration=minutes(card?.querySelector(timeSelector)?.textContent)??minutes(totalTime?.[1])
  const score=body.match(scoreLabel)
  const earned=score&&+score[1]<=+score[2]?+score[1]:undefined
  const total=earned!=null?+score[2]:undefined
  const prior=cards.get(id)
  const quality=(card?4:0)+(duration!=null?2:0)+(name===fallback?0:1)
  if(!prior||prior.quality<quality)cards.set(id,{name,duration:duration??prior?.duration,earned:earned??prior?.earned,total:total??prior?.total,quality})
  else{
   if(prior.duration==null&&duration!=null)prior.duration=duration
   if(prior.earned==null&&earned!=null){prior.earned=earned;prior.total=total}
  }
  if(cards.size>10000)throw Error('limit')
 }
 // Older community library pages include an explicit rgGames JSON array.
 // Read only inline, bounded JSON; never evaluate page script or export it.
 function structured(){
  for(const node of Array.from(document.querySelectorAll('script:not([src])')).slice(0,128)){
   const script=node.textContent
   if(typeof script!=='string'||script.length>MAX_BYTES)continue
   const marker=/(?:\b(?:g_)?rgGames\s*=|"rgGames"\s*:)\s*(\[)/g
   let tries=0
   for(const match of script.matchAll(marker)){
    if(++tries>8)break
    const start=match.index+match[0].length-1
    let depth=0,quoted=false,escaped=false,end=-1
    for(let i=start;i<script.length;i++){
     const char=script[i]
     if(quoted){if(escaped)escaped=false;else if(char==='\\')escaped=true;else if(char==='"')quoted=false;continue}
     if(char==='"')quoted=true
     else if(char==='[')depth++
     else if(char===']'&&--depth===0){end=i+1;break}
    }
    if(end<0)continue
    let rows
    try{rows=JSON.parse(script.slice(start,end))}catch{continue}
    if(!Array.isArray(rows)||!rows.length||rows.length>10000)continue
    const validated=new Map()
    for(const row of rows){
     const id=String(row?.appid??'')
     const name=typeof row?.name==='string'?plausibleTitle(row.name):''
     if(!/^[1-9]\d{0,9}$/.test(id)||Number(id)>4294967295||!name||validated.has(id)){validated.clear();break}
     // playtime_forever is explicitly minutes; formatted hours require units.
     const raw=row.playtime_forever
     const duration=Number.isSafeInteger(raw)&&raw>=0&&raw<=100000000?raw:minutes(typeof row.hours_forever==='string'&&/^[0-9]+(?:\.[0-9]+)?$/.test(row.hours_forever)?row.hours_forever+' hrs':'')
     validated.set(id,{name,duration,quality:2})
    }
    if(validated.size===rows.length){
     for(const [id,row] of validated)if(!cards.has(id))cards.set(id,row)
     return
    }
   }
  }
 }
 function collect(){
  checkCancelled()
  for(const link of document.querySelectorAll('a[href]')){
   const id=appID(link)
   if(!id)continue
   const card=link.closest?.(rowSelector)
   // Community app links identify a game only inside a library row.
   if(!card && !link.href.startsWith('https://store.steampowered.com/'))continue
   capture(id,card,link)
  }
  for(const card of document.querySelectorAll(rowSelector)){
   if(hidden(card))continue
   const link=card.querySelector?.('a[href*="/app/"]')
   const image=card.querySelector?.(imageSelector)
   const id=card.getAttribute?.('data-appid')||appID(link||{})||imageID(image)
   capture(id,card,link,image)
   if(id&&cards.has(id))scrollSample=card
  }
  for(const image of document.querySelectorAll(imageSelector)){
   const id=imageID(image)
   if(!id)continue
   if(!scrollSample)scrollSample=image
   const known=image.closest?.(rowSelector)
   const card=known||inferredRow(image,id)
   if(!card)continue
   const link=[...(card.querySelectorAll?.('a[href]')||[])].find(link=>appID(link)===id)
   capture(id,card,link,image,!known)
   if(cards.has(id))scrollSample=card
  }
  progress.count=cards.size
 }
 structured()
 collect()
 // Modern Steam pages virtualize the game list. Collect each visible page,
 // including recycled rows. Stop on observed total, timeout, or no progress.
 const expectedText=document.body?.innerText||''
 const declared=expectedText.match(/(?:所有游戏|全部游戏|所有遊戲|全部遊戲|All Games)\s*[（(]([\d,]+)[）)]/i)
 const expected=declared?Number(declared[1].replaceAll(',','')):null
 if(Number.isInteger(expected)&&expected>0&&expected<=10000)progress.expected=expected
 let scroll=document.scrollingElement
 // Some mobile layouts scroll inside the games panel, not the document.
 const sample=scrollSample||document.querySelector?.(rowSelector)
 if(typeof getComputedStyle==='function'){
  for(let parent=sample?.parentElement;parent;parent=parent.parentElement){
   if(parent.scrollHeight>parent.clientHeight+8 && /auto|scroll/.test(getComputedStyle(parent).overflowY)){
    scroll=parent;break
   }
  }
 }
 if(scroll&&(progress.expected>cards.size || (progress.expected==null&&scroll.scrollHeight>scroll.clientHeight+8))){
  const original=scroll.scrollTop
  let stalled=0,noNew=0
  try{
   for(let page=2;page<=150&&Date.now()+600<deadline&&(progress.expected==null||cards.size<progress.expected);page++){
    const before=cards.size,position=scroll.scrollTop
    scroll.scrollTop=Math.min(scroll.scrollHeight,position+Math.max(250,Math.floor(scroll.clientHeight*0.85)))
    await new Promise(resolve=>setTimeout(resolve,350))
    collect();progress.page=page
    stalled=cards.size===before&&scroll.scrollTop===position?stalled+1:0
    noNew=cards.size===before?noNew+1:0
    if(stalled>=5||noNew>=(cards.size===0?4:10))break
   }
  }finally{scroll.scrollTop=original}
 }
 checkCancelled()
 if(cards.size===0)throw Error('playlog-no-readable-rows')
 for(const [id,card] of cards){
  add(card.name,id)
  Object.assign(games.get(id),{minutes:card.duration,earned:card.earned,total:card.total})
  games.get(id).cover='https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/'+id+'/library_600x900.jpg'
 }
}else if(platform==='GOG' && ['www.gog.com','gog.com'].includes(location.hostname) && /^\/account(?:\/games)?\/?$/.test(path)){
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
    add(item.description||item.title,item.catalogItemId||item.offerId,[...art,item.imageUrl,item.image,...images.map(i=>i?.url)])
    // Only classify explicit product-type fields. A title is not evidence that
    // an order was for a base game, extension or consumable.
    const rawKind=String(item.productType||item.offerType||'').toLowerCase().replace(/[^a-z]/g,'')
    const kind=['game','basegame'].includes(rawKind)?'game':
      ['dlc','addon','expansion'].includes(rawKind)?'dlc':
      ['currency','consumable','subscription','inapp'].includes(rawKind)?'other':undefined
    if(kind){const entry=games.get(String(item.catalogItemId||item.offerId));if(!entry.productKind)entry.productKind=kind}
    // Only provider-returned product URL/slug, never infer an Epic store page
    // from a Steam title or an opaque order id.
    const entry=games.get(String(item.catalogItemId||item.offerId))
    const rawURL=item.productUrl||item.storeUrl
    const slug=item.productSlug
    const raw=typeof rawURL==='string'?rawURL:typeof slug==='string'&&/^[A-Za-z0-9_-]+$/.test(slug)?'https://store.epicgames.com/p/'+slug:undefined
    if(raw){
     try{
      const url=new URL(raw)
      if(url.origin==='https://store.epicgames.com'&&!url.username&&!url.password&&
        /^\/(?:[a-z]{2}(?:-[A-Za-z]{2})?\/)?p\/[A-Za-z0-9_-]+\/?$/.test(url.pathname)){
       if(!entry.epicStoreURL)entry.epicStoreURL=url.origin+url.pathname
      }
     }catch{}
    }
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
checkCancelled()
return JSON.stringify([...games.values()])

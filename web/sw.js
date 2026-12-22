// Offline application shell only. Never cache API responses or private records.
// Install a complete generation; never refresh individual cached files in place.
const CACHE='playlog-shell-v30';
const FILES=['/','/style.css?shell=v30','/theme.js?shell=v30','/app.js?shell=v30','/core.js?shell=v30','/sync.js?shell=v30','/manifest-api.js?shell=v30','/local-tools.js?shell=v30','/miniapps.js?shell=v30','/profile.js?shell=v30','/personal.js?shell=v30','/recaps.js?shell=v30','/pages.js?shell=v30','/stats.js?shell=v30','/icons.js?shell=v30','/identity.js?shell=v30','/discover.js?shell=v30','/manifest.webmanifest?shell=v30','/app-icon.svg?shell=v30'];
self.addEventListener('install',event=>event.waitUntil((async()=>{
 const root=await fetch('/',{cache:'reload',redirect:'error'});
 if(!root.ok||root.redirected||!(await root.clone().text()).includes('data-shell="v30"'))throw Error('PlayLog shell generation mismatch');
 const cache=await caches.open(CACHE);
 await cache.addAll(FILES.slice(1).map(path=>new Request(new URL(path,self.location.origin),{cache:'reload',redirect:'error'})));
 await cache.put('/',root);
})()));
// Let the normal waiting lifecycle protect existing pages; no skipWaiting/claim.
self.addEventListener('activate',event=>event.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith('playlog-shell-')&&k!==CACHE).map(k=>caches.delete(k))))));
self.addEventListener('fetch',event=>{
 const r=event.request,u=new URL(r.url);
 if(r.method!=='GET'||u.origin!==self.location.origin||!FILES.includes(u.pathname+u.search)||r.headers.has('Authorization'))return;
 event.respondWith((async()=>{
  try{const cached=await (await caches.open(CACHE)).match(r);if(cached)return cached}catch{}
  // Eviction or unavailable storage: try live HTTP, without mixing generations.
  try{return await fetch(r)}catch{return Response.error()}
 })());
});

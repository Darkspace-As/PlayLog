// Offline application shell only. Never cache API responses or private records.
// Install a complete generation; never refresh individual cached files in place.
const CACHE='playlog-shell-v29';
const FILES=['/','/style.css?shell=v29','/theme.js?shell=v29','/app.js?shell=v29','/core.js?shell=v29','/sync.js?shell=v29','/manifest-api.js?shell=v29','/local-tools.js?shell=v29','/miniapps.js?shell=v29','/profile.js?shell=v29','/personal.js?shell=v29','/pages.js?shell=v29','/stats.js?shell=v29','/icons.js?shell=v29','/identity.js?shell=v29','/discover.js?shell=v29','/manifest.webmanifest?shell=v29','/app-icon.svg?shell=v29'];
self.addEventListener('install',event=>event.waitUntil((async()=>{
 const root=await fetch('/',{cache:'reload',redirect:'error'});
 if(!root.ok||root.redirected||!(await root.clone().text()).includes('data-shell="v29"'))throw Error('PlayLog shell generation mismatch');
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

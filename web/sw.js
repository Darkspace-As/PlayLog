// Offline application shell only. Never cache API responses or private records.
const CACHE='playlog-shell-v23';
const FILES=['/','/style.css','/theme.js','/app.js','/core.js','/sync.js','/profile.js','/personal.js','/pages.js','/stats.js','/icons.js','/identity.js','/discover.js','/manifest.webmanifest','/app-icon.svg'];
self.addEventListener('install',event=>event.waitUntil(caches.open(CACHE).then(cache=>cache.addAll(FILES))));
self.addEventListener('activate',event=>event.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith('playlog-shell-')&&k!==CACHE).map(k=>caches.delete(k))))));
self.addEventListener('fetch',event=>{
 const r=event.request,u=new URL(r.url);
 if(r.method!=='GET'||u.origin!==self.location.origin||u.search||!FILES.includes(u.pathname)||r.headers.has('Authorization'))return;
 const network=fetch(r);
 // Cache refresh is best effort and must not delay or replace a valid response.
 event.waitUntil(network.then(async response=>{
  if(!response.ok||response.redirected)return;
  try{const copy=response.clone(),cache=await caches.open(CACHE);await cache.put(r,copy)}catch{}
 }).catch(()=>{}));
 event.respondWith(network.catch(async()=>{
  // Only the current shell version may satisfy an offline request.
  try{const cache=await caches.open(CACHE);return await cache.match(r)||Response.error()}
  catch{return Response.error()}
 }));
});

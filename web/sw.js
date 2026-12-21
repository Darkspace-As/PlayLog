// Offline application shell only. Never cache API responses or private records.
const CACHE='playlog-shell-v10';
const FILES=['/','/style.css','/theme.js','/app.js','/stats.js','/icons.js','/identity.js','/discover.js','/manifest.webmanifest','/app-icon.svg'];
self.addEventListener('install',event=>event.waitUntil(caches.open(CACHE).then(cache=>cache.addAll(FILES))));
self.addEventListener('activate',event=>event.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith('playlog-shell-')&&k!==CACHE).map(k=>caches.delete(k))))));
self.addEventListener('fetch',event=>{
 const r=event.request,u=new URL(r.url);
 if(r.method!=='GET'||u.origin!==self.location.origin||u.search||!FILES.includes(u.pathname)||r.headers.has('Authorization'))return;
 event.respondWith(fetch(r).then(async response=>{
  if(response.ok){const cache=await caches.open(CACHE);await cache.put(r,response.clone()).catch(()=>{});}
  return response;
 }).catch(async()=>await caches.match(r)||Response.error()));
});

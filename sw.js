const C='tsafrir-v26';const F=['./','index.html','cats.json','question-recipes.json','questions-extra-v15.json','duel-deck-v5.json','questions-growing-v1.json','supabase/functions/judge/answer-rubric.json','words.txt','config.js','manifest.webmanifest','icon-192.png','icon-512.png','trophy-road.css','trophy-social.css','maps/service.svg','maps/mechina.svg','maps/army.svg','maps/security.svg','maps/office.svg'];
self.addEventListener('install',e=>{e.waitUntil(caches.open(C).then(c=>c.addAll(F)).then(()=>self.skipWaiting()))});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x!==C).map(x=>caches.delete(x)))).then(()=>self.clients.claim()))});
self.addEventListener('fetch',e=>{const u=new URL(e.request.url);if(e.request.method!=='GET'||u.origin!==location.origin)return;
 e.respondWith(fetch(e.request).then(r=>{const cp=r.clone();caches.open(C).then(c=>c.put(e.request,cp));return r}).catch(()=>caches.match(e.request)))});

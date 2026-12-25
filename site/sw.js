const prefix = 'poll-party-' + self.registration.scope;
const current = prefix + '__VERSION__';
self.addEventListener('install', event => {
  event.waitUntil(caches.open(current).then(cache =>
    cache.addAll(['./','faces.webp','studio.webp','presenter.webp','app.js','game.js','manifest.webmanifest','icon-192.png','icon-512.png','icon-180.png']
      .map(path => new Request(path,{cache:'reload'})))));
});
self.addEventListener('message', event => {
  if(event.data === 'activate') event.waitUntil(self.skipWaiting());
});
self.addEventListener('activate', event => {
  event.waitUntil((async()=>{
    await self.clients.claim();
    for(const name of await caches.keys()){
      if(name.startsWith(prefix) && name !== current) await caches.delete(name);
    }
  })());
});
self.addEventListener('fetch', event => {
  const url = new URL(event.request.url);
  if(event.request.method !== 'GET' || !url.href.startsWith(self.registration.scope)) return;
  const key = event.request.mode === 'navigate' ? self.registration.scope : event.request;
  event.respondWith(caches.open(current).then(async cache => (await cache.match(key)) || fetch(event.request)));
});

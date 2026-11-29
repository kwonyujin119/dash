/* 0mile 플랫폼 — 설치용 서비스 워커. 항상 새 파일을 먼저 받고, 인터넷이 끊겼을 때만 저장해 둔 것을 쓴다. */
const C = 'gm0-v1';
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));
self.addEventListener('fetch', e => {
  const r = e.request;
  if (r.method !== 'GET' || new URL(r.url).origin !== location.origin) return;
  e.respondWith(fetch(r).then(x => {
    if (x.ok) { const c = x.clone(); caches.open(C).then(k => k.put(r, c)); }
    return x;
  }).catch(() => caches.match(r, { ignoreSearch: true }).then(m => m || Response.error())));
});

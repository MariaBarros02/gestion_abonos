const prefix = 'gestion-abonos-offline-'
const cacheName = `${prefix}v2`
const offlinePages = { es: '/offline.html', en: '/offline-en.html' }

self.addEventListener('install', (event) => {
  event.waitUntil(caches.open(cacheName).then((cache) => cache.addAll([...Object.values(offlinePages), '/offline.css'])))
})

self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const names = await caches.keys()
    await Promise.all(names.filter((name) => name.startsWith(prefix) && name !== cacheName)
      .map((name) => caches.delete(name)))
    await self.clients.claim()
  })())
})

self.addEventListener('fetch', (event) => {
  const url = new URL(event.request.url)
  if (event.request.method !== 'GET' || url.origin !== self.location.origin) return

  if (url.pathname === '/offline.css') {
    event.respondWith(caches.match('/offline.css', { cacheName }).then((cached) => cached || fetch(event.request)))
  } else if (event.request.mode === 'navigate' && url.pathname === '/') {
    event.respondWith(fetch(event.request).catch(async () => {
      const fallback = url.searchParams.get('lang') === 'en' ? offlinePages.en : offlinePages.es
      return await caches.match(fallback, { cacheName }) || Response.error()
    }))
  }
})

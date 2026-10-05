// v1: cache static assets only (PRD §10). Pages and money data always hit the network.
const CACHE = "kitchen-table-assets-v1"

self.addEventListener("install", () => self.skipWaiting())

self.addEventListener("activate", (event) => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) if (key !== CACHE) await caches.delete(key)
    await self.clients.claim()
  })())
})

self.addEventListener("fetch", (event) => {
  const url = new URL(event.request.url)
  if (event.request.method !== "GET" || url.origin !== self.location.origin) return
  if (!url.pathname.startsWith("/assets/") && !/^\/icon\.(png|svg)$/.test(url.pathname)) return
  event.respondWith((async () => {
    const cache = await caches.open(CACHE)
    const hit = await cache.match(event.request)
    if (hit) return hit
    const response = await fetch(event.request)
    if (response.ok) cache.put(event.request, response.clone())
    return response
  })())
})

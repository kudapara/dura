// Dura service worker.
//
// What it caches, and why:
// - /assets/* (digested, never change) and the app icons: cache first.
// - Public guides (/guides*): network first, with the cached copy when offline,
//   so a guide you opened before still reads on the bus.
// - Everything else (the table, money pages, receipts): never cached. Private
//   household data stays on the server; with no connection the app shows the
//   offline page instead of stale balances.
//
// It also receives receipts shared from other apps (Web Share Target): the
// shared file is parked in a cache, and the scan page picks it up and uploads
// it with the signed-in session.
//
// VERSION: bump it whenever the icons, the offline page or the cached guides
// change. Production runs v3; the rebrand (new icons, offline page, CSS and
// guides) is one bump: v4. Activating deletes every cache not in KEEP, so the
// old icons and offline page are never served again (assets are digested).
const VERSION = "v4"
const ASSETS = `dura-assets-${VERSION}`
const PAGES = `dura-pages-${VERSION}`
const SHARE = "dura-share"
const KEEP = [ ASSETS, PAGES, SHARE ]
const OFFLINE_URL = "/offline.html"
const SHARED_FILE = "/share-receipt/file"

self.addEventListener("install", (event) => {
  event.waitUntil((async () => {
    const cache = await caches.open(PAGES)
    await cache.add(new Request(OFFLINE_URL, { cache: "reload" }))
    await self.skipWaiting()
  })())
})

self.addEventListener("activate", (event) => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) if (!KEEP.includes(key)) await caches.delete(key)
    if (self.registration.navigationPreload) await self.registration.navigationPreload.enable()
    await self.clients.claim()
  })())
})

self.addEventListener("fetch", (event) => {
  const { request } = event
  const url = new URL(request.url)
  if (url.origin !== self.location.origin) return

  if (request.method === "POST" && url.pathname === "/share-receipt") {
    event.respondWith(receiveShare(request))
  } else if (request.method !== "GET") {
    return
  } else if (isStatic(url)) {
    event.respondWith(cacheFirst(request))
  } else if (url.pathname === "/guides" || url.pathname.startsWith("/guides/")) {
    event.respondWith(networkFirst(event))
  } else if (request.mode === "navigate") {
    event.respondWith(networkOrOffline(event))
  }
})

function isStatic(url) {
  return url.pathname.startsWith("/assets/") ||
    /^\/(icon(-maskable)?(-\d+)?\.(png|svg)|shortcut-[a-z-]+\.png|badge-96\.png|apple-touch-icon\.png|favicon-48\.png)$/.test(url.pathname)
}

async function cacheFirst(request) {
  const cache = await caches.open(ASSETS)
  const hit = await cache.match(request)
  if (hit) return hit
  const response = await fetch(request)
  if (response.ok) cache.put(request, response.clone())
  return response
}

async function networkFirst(event) {
  const cache = await caches.open(PAGES)
  try {
    const response = (await event.preloadResponse) || (await fetch(event.request))
    if (response.ok) cache.put(event.request, response.clone())
    return response
  } catch {
    return (await cache.match(event.request)) || (await cache.match(OFFLINE_URL))
  }
}

async function networkOrOffline(event) {
  try {
    return (await event.preloadResponse) || (await fetch(event.request))
  } catch {
    return (await caches.open(PAGES)).match(OFFLINE_URL)
  }
}

// Web Share Target: keep the first shared photo or PDF, then open the scan page.
async function receiveShare(request) {
  const cache = await caches.open(SHARE)
  await cache.delete(SHARED_FILE)
  try {
    const form = await request.formData()
    const file = form.getAll("receipt").find((f) => typeof f === "object" && f.size > 0)
    if (file) {
      await cache.put(SHARED_FILE, new Response(file, {
        headers: { "Content-Type": file.type || "application/octet-stream", "X-File-Name": encodeURIComponent(file.name || "receipt") }
      }))
    }
  } catch {
    // Nothing parked: the scan page asks for the receipt instead.
  }
  return Response.redirect("/receipt_scans/new?shared=1", 303)
}

// Push notifications. Two payloads arrive here:
//
// - Declarative Web Push (Notifications::Push): { web_push: 8030,
//   notification: { title, body, navigate, tag, app_badge } }. Safari 18.4+
//   shows these itself and never wakes this worker; every other browser
//   lands here and we show the same fields.
// - Bill reminders (BillReminders::Deliver): { title, body, url, tag,
//   actions: [{ action, title, url }] }. "Paid" opens the pay sheet for that
//   bill, "Snooze" opens the reminder's signed snooze link.
self.addEventListener("push", (event) => {
  let data = {}
  try { data = event.data ? event.data.json() : {} } catch { data = {} }
  const declared = data.web_push === 8030 && data.notification
  const note = declared ? data.notification : data
  const url = declared ? note.navigate : note.url
  const linked = (note.actions || []).map((action) => ({ action: action.action, title: action.title, url: action.navigate || action.url }))
  const work = [ self.registration.showNotification(note.title || "Dura", {
    body: note.body || "",
    tag: note.tag,
    lang: note.lang,
    icon: "/icon-192.png",
    badge: "/badge-96.png",
    data: { url, actions: linked },
    actions: linked.map((action) => ({ action: action.action, title: action.title }))
  }) ]
  const count = Number(note.app_badge)
  if (declared && "setAppBadge" in self.navigator && Number.isFinite(count)) {
    work.push((count > 0 ? self.navigator.setAppBadge(count) : self.navigator.clearAppBadge()).catch(() => {}))
  }
  event.waitUntil(Promise.all(work))
})

self.addEventListener("notificationclick", (event) => {
  event.notification.close()
  const data = event.notification.data || {}
  const chosen = (data.actions || []).find((action) => action.action === event.action) || { url: data.url }
  const target = chosen.url || data.url
  if (!target) return
  // Whatever host the payload names, only its path is used: the page opens
  // on this app's own origin, never anywhere else.
  const resolved = new URL(target, self.location.origin)
  const url = resolved.pathname + resolved.search + resolved.hash
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true })
    for (const client of windows) {
      if (new URL(client.url).origin === self.location.origin) {
        client.focus()
        if ("navigate" in client) await client.navigate(url)
        return
      }
    }
    await self.clients.openWindow(url)
  })())
})

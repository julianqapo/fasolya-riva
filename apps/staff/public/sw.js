// apps/staff/public/sw.js — the staff app's service worker: the installed app opens without internet and then shows its
// own offline screen, never the browser's error page (CLAUDE.md section 6). Only this address's own files are kept; data
// (Supabase, the shop's server) is never stored here, so nothing a business writes sits in this cache.
// - a page: from the network, and a copy is kept; offline, the copy (or the home page, which finds its way);
// - the built files (/_next/static/, their names change with every build) and the icons: the copy first;
// - /version.json: always from the network, so "New version ready" is never fooled by a copy.
// shortcut: the copies of old builds stay until the browser clears them; delete caches by version if they grow.
const CACHE = "fasolya-staff-1";

self.addEventListener("install", (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(["/", "/manifest.webmanifest", "/icons/restaurant-192.png"])));
  self.skipWaiting();
});
self.addEventListener("activate", (e) => {
  e.waitUntil(caches.keys().then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
    .then(() => self.clients.claim()));
});

const keep = (req, res) => { if (res.ok) { const copy = res.clone(); caches.open(CACHE).then((c) => c.put(req, copy)); } return res; };

self.addEventListener("fetch", (e) => {
  const req = e.request;
  if (req.method !== "GET") return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin || url.pathname === "/version.json") return;
  if (req.mode === "navigate") {
    e.respondWith(fetch(req).then((res) => keep(req, res))
      .catch(() => caches.match(req, { ignoreSearch: true }).then((m) => m || caches.match("/"))));
    return;
  }
  if (url.pathname.startsWith("/_next/static/") || url.pathname.startsWith("/icons/")) {
    e.respondWith(caches.match(req).then((m) => m || fetch(req).then((res) => keep(req, res))));
    return;
  }
  e.respondWith(fetch(req).then((res) => keep(req, res)).catch(() => caches.match(req)));
});

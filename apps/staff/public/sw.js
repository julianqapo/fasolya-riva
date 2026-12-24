// apps/staff/public/sw.js — the staff app's service worker: the installed app opens without internet and then shows its
// own offline screen, never the browser's error page (CLAUDE.md section 6). Only the app's own files are kept, never data.
// - data: left to the browser, so it always comes from the server. The cloud's is on another address; the shop PC's is on this
//   same one, at /<word>/v1/ (sw.test.ts tries every one of its doors). Why: kept copies answered when the shop PC was off.
//   Example: the tablet went on showing the tables of an hour ago, and "The shop PC cannot be reached" never came;
// - a page: from the network, and a copy is kept; offline, the copy (or the home page, which finds its way);
// - the built files (/_next/static/, their names change with every build) and the type's icons (/types/): the copy first;
// - /version.json: always from the network, so "New version ready" is never fooled by a copy.
// - push (CLAUDE.md section 8): a notification from the cloud's push sender is shown with its title and line; tapping it
//   opens its page in the app (an open window of the app is used when there is one).
//   Its small status-bar icon is /badge.png, the logo shape in white on see-through: Android keeps only the shape, so a
//   full-colour icon there showed as a white square (owner, 2026-11-29).
// While developing (/sw.js?dev=1) nothing is kept, so each change shows at once; push works the same.
// shortcut: the copies of old builds stay until the browser clears them; delete caches by version if they grow.
// -2: the copies in -1 held the shop's data too; a device deletes them when this worker starts
const CACHE = "fasolya-staff-2";
const DEV = new URL(self.location.href).searchParams.has("dev");

self.addEventListener("install", (e) => {
  if (!DEV) e.waitUntil(caches.open(CACHE).then((c) => c.addAll(["/", "/manifest.webmanifest"])));
  self.skipWaiting();
});
self.addEventListener("activate", (e) => {
  e.waitUntil(caches.keys().then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
    .then(() => self.clients.claim()));
});

const keep = (req, res) => { if (res.ok) { const copy = res.clone(); caches.open(CACHE).then((c) => c.put(req, copy)); } return res; };

self.addEventListener("fetch", (e) => {
  const req = e.request;
  if (DEV || req.method !== "GET") return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin || url.pathname === "/version.json" || /^\/[a-z]+\/v1\//.test(url.pathname)) return;
  if (req.mode === "navigate") {
    e.respondWith(fetch(req).then((res) => keep(req, res))
      .catch(() => caches.match(req, { ignoreSearch: true }).then((m) => m || caches.match("/"))));
    return;
  }
  if (url.pathname.startsWith("/_next/static/") || url.pathname.startsWith("/types/")) {
    e.respondWith(caches.match(req).then((m) => m || fetch(req).then((res) => keep(req, res))));
    return;
  }
  e.respondWith(fetch(req).then((res) => keep(req, res)).catch(() => caches.match(req)));
});

// a notification from the push sender: { title, body, url, tag } (cloud/functions/push-sender/message.ts). The same tag twice is
// one notification sent again: the second takes the first one's place on the screen, with no new sound.
self.addEventListener("push", (e) => {
  let m = { title: "Fasolya", body: "", url: "/" };
  try { m = { ...m, ...e.data.json() }; } catch { /* an empty push still shows the app's name */ }
  e.waitUntil(self.registration.showNotification(m.title, { body: m.body, icon: "/apple-touch-icon.png", badge: "/badge.png",
    tag: m.tag, data: { url: m.url } }));
});
self.addEventListener("notificationclick", (e) => {
  e.notification.close();
  const url = new URL(e.notification.data?.url ?? "/", self.location.origin).href;
  e.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then((all) => {
    const open = all.find((c) => new URL(c.url).origin === self.location.origin);
    return open ? open.focus().then((c) => c.navigate(url)) : self.clients.openWindow(url);
  }));
});

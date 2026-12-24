// apps/customer/public/sw.js — the customer app's service worker. Push (CLAUDE.md section 8): a notification from the
// cloud's push sender ("Your order is ready", "Order cancelled", "Confirm this debt") is shown with its title and line;
// tapping it opens its page in the app (an open window of the app is used when there is one). Its small status-bar icon
// is /badge.png, the logo's shape in white on see-through (Android keeps only the shape).
// It also keeps a copy of the app's own files, so the installed app opens without internet and shows its offline line
// (OfflineStrap), never the browser's error page (CLAUDE.md section 6). Data (Supabase) is never kept here.
// - a page: from the network, and a copy is kept; offline, the copy (or the home page, which finds its way);
// - the built files (/_next/static/, their names change with every build): the copy first;
// - /version.json: always from the network.
// While developing (/sw.js?dev=1) nothing is kept, so each change shows at once; push works the same.
// shortcut: the copies of old builds stay until the browser clears them; delete caches by version if they grow.
const CACHE = "fasolya-customer-1";
const DEV = new URL(self.location.href).searchParams.has("dev");

self.addEventListener("install", (e) => {
  if (!DEV) e.waitUntil(caches.open(CACHE).then((c) => c.addAll(["/", "/manifest.webmanifest"])).catch(() => undefined));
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
  if (url.origin !== self.location.origin || url.pathname === "/version.json") return;
  if (req.mode === "navigate") {
    e.respondWith(fetch(req).then((res) => keep(req, res))
      .catch(() => caches.match(req, { ignoreSearch: true }).then((m) => m || caches.match("/"))));
    return;
  }
  if (url.pathname.startsWith("/_next/static/")) {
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

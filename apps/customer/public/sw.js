// apps/customer/public/sw.js — the customer app's service worker, for push (CLAUDE.md section 8): a notification from the
// cloud's push sender ("Your order is ready", "Order cancelled", "Confirm this debt") is shown with its title and line;
// tapping it opens its page in the app (an open window of the app is used when there is one). Its small status-bar icon
// is /badge.png, the logo's shape in white on see-through (Android keeps only the shape).
// shortcut: no offline copy of the app yet (the "no connection" screen of CLAUDE.md section 6); add it here like the staff
// app's sw.js when that piece is built.
self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (e) => e.waitUntil(self.clients.claim()));

// a notification from the push sender: { title, body, url } (cloud/functions/push-sender/message.ts)
self.addEventListener("push", (e) => {
  let m = { title: "Fasolya", body: "", url: "/" };
  try { m = { ...m, ...e.data.json() }; } catch { /* an empty push still shows the app's name */ }
  e.waitUntil(self.registration.showNotification(m.title, { body: m.body, icon: "/apple-touch-icon.png", badge: "/badge.png",
    data: { url: m.url } }));
});
self.addEventListener("notificationclick", (e) => {
  e.notification.close();
  const url = new URL(e.notification.data?.url ?? "/", self.location.origin).href;
  e.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then((all) => {
    const open = all.find((c) => new URL(c.url).origin === self.location.origin);
    return open ? open.focus().then((c) => c.navigate(url)) : self.clients.openWindow(url);
  }));
});

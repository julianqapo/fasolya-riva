// apps/admin/public/sw.js — the admin app's service worker: shows the alert sender's push notifications (an admin_alert:
// a critical error, a silent shop PC, a missing backup) and opens the app on a tap. It keeps no copies of anything: the admin
// app is used with internet, and a kept page would show old numbers as if they were now.
// a notification: { title, body, url } (the alert sender, cloud/functions)
self.addEventListener("push", (e) => {
  let m = { title: "Fasolya Admin", body: "", url: "/alerts/" };
  try { m = { ...m, ...e.data.json() }; } catch { /* an empty push still shows the app's name */ }
  e.waitUntil(self.registration.showNotification(m.title, { body: m.body, icon: "/apple-touch-icon.png", badge: "/badge.png", data: { url: m.url } }));
});
self.addEventListener("notificationclick", (e) => {
  e.notification.close();
  const url = new URL(e.notification.data?.url ?? "/alerts/", self.location.origin).href;
  e.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then((all) => {
    const open = all.find((c) => new URL(c.url).origin === self.location.origin);
    return open ? open.focus().then((c) => c.navigate(url)) : self.clients.openWindow(url);
  }));
});

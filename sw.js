/* ريدِي سايتس — service worker: بيستقبل تنبيه الطلب وصاحب المحل الداشبورد مقفول.
   مفيش تخزين ولا قراءة صفحات: بيبين التنبيه وبيفتح الداشبورد لما يتداس. */
self.addEventListener('install', e => { self.skipWaiting(); });
self.addEventListener('activate', e => { e.waitUntil(self.clients.claim()); });
self.addEventListener('push', e => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch (err) { d = { body: (e.data && e.data.text()) || '' }; }
  const title = d.title || 'ريدِي سايتس';
  e.waitUntil(self.registration.showNotification(title, {
    body: d.body || '',
    icon: '/img/icon-192.png',
    badge: '/img/icon-192.png',
    dir: 'rtl',
    lang: 'ar',
    tag: d.tag || 'order',
    renotify: true,
    data: { url: d.url || '/dashboard' }
  }));
});
self.addEventListener('notificationclick', e => {
  e.notification.close();
  const url = (e.notification.data && e.notification.data.url) || '/dashboard';
  e.waitUntil((async () => {
    const all = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const c of all) { if (c.url.indexOf('/dashboard') > -1) { c.focus(); return; } }
    await self.clients.openWindow(url);
  })());
});

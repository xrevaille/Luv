// Service worker Berdua. Naikkan VERSION setiap kali ada file yang diganti.
const VERSION = "berdua-v2";
const CDN = "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/dist/umd/supabase.min.js";
const SHELL = ["./", "index.html", "manifest.webmanifest", "icon.svg", "icon-192.png", "icon-512.png", "icon-maskable-512.png", "apple-touch-icon.png"];

self.addEventListener("install", e => {
  e.waitUntil(caches.open(VERSION).then(async c => {
    await c.addAll(SHELL.map(u => new Request(u, { cache: "reload" })));
    try { await c.put(CDN, await fetch(new Request(CDN, { mode: "no-cors" }))); } catch (_) {}
  }).then(() => self.skipWaiting()));
});

self.addEventListener("activate", e => {
  e.waitUntil(caches.keys()
    .then(ks => Promise.all(ks.filter(k => k !== VERSION).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});

self.addEventListener("fetch", e => {
  const r = e.request;
  if (r.method !== "GET") return;
  const u = new URL(r.url);

  // File app sendiri: ambil dari internet dulu (supaya update langsung terbaca), cadangan dari cache.
  if (u.origin === location.origin) {
    e.respondWith(fetch(r.url, { cache: "no-cache" }).then(res => {
      if (res.ok) { const cp = res.clone(); caches.open(VERSION).then(c => c.put(r, cp)); }
      return res;
    }).catch(() => caches.match(r, { ignoreSearch: true })
      .then(m => m || (r.mode === "navigate" ? caches.match("index.html") : Response.error()))));
    return;
  }

  // Library Supabase dari CDN: pakai cache, perbarui diam-diam di belakang.
  if (r.url === CDN) {
    e.respondWith(caches.open(VERSION).then(c => c.match(r).then(m => {
      const net = fetch(r).then(res => { c.put(r, res.clone()); return res; }).catch(() => null);
      if (m) { e.waitUntil(net); return m; }
      return net.then(x => x || Response.error());
    })));
  }
  // Permintaan ke Supabase (data, login) tidak disentuh: selalu langsung ke server.
});

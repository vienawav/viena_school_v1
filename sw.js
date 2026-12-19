// Service worker de Viena School: permite instalarla y abrirla rápido.
// La app siempre busca primero la versión nueva; si no hay internet, usa la guardada.
const CACHE = "viena-v7";
const SHELL = ["sounds/kick.mp3","sounds/snare.mp3","sounds/hihat.mp3","sounds/crash.mp3","./", "index.html", "config.js", "manifest.webmanifest", "wordmark.jpg", "vs.jpg", "icons/icon-192.png", "icons/icon-512.png"];

self.addEventListener("install", e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).then(() => self.skipWaiting()));
});
self.addEventListener("activate", e => {
  e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener("fetch", e => {
  const url = new URL(e.request.url);
  if (e.request.method !== "GET" || url.origin !== location.origin) return; // Supabase y CDN van directo
  e.respondWith(
    fetch(e.request, { cache: "no-cache" })
      .then(r => { const copy = r.clone(); caches.open(CACHE).then(c => c.put(e.request, copy)); return r; })
      .catch(() => caches.match(e.request).then(r => r || caches.match("index.html")))
  );
});

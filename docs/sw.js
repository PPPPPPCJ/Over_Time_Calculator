const CACHE_NAME = "overtimebar-pwa-v1.6.0";
const CORE_ASSETS = [
  "./",
  "./index.html",
  "./styles.css",
  "./core.js",
  "./importer.js",
  "./app.js",
  "./manifest.webmanifest",
  "./assets/apple-touch-icon-180.png",
  "./assets/icon-192.png",
  "./assets/icon-512.png",
  "./assets/poster-bg.jpg"
];

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => cache.addAll(CORE_ASSETS))
  );
  self.skipWaiting();
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(
        keys
          .filter((key) => key !== CACHE_NAME)
          .map((key) => caches.delete(key))
      )
    )
  );
  self.clients.claim();
});

self.addEventListener("fetch", (event) => {
  const { request } = event;
  if (request.method !== "GET") return;

  const url = new URL(request.url);
  // Always bypass cache for GitHub API sync calls and cross-origin requests
  if (url.origin !== self.location.origin) return;

  // Network-first for HTML/JS/CSS so colleagues automatically get updates when online,
  // with instant cache fallback when offline or in weak-signal cleanroom environments.
  if (
    request.mode === "navigate" ||
    url.pathname.endsWith(".html") ||
    url.pathname.endsWith(".js") ||
    url.pathname.endsWith(".css") ||
    url.pathname.endsWith(".webmanifest")
  ) {
    event.respondWith(
      fetch(request)
        .then((response) => {
          if (response && response.ok) {
            const copy = response.clone();
            caches.open(CACHE_NAME).then((cache) => cache.put(request, copy));
          }
          return response;
        })
        .catch(() => caches.match(request).then((hit) => hit || caches.match("./index.html")))
    );
    return;
  }

  // Cache-first for static icons and poster artwork
  event.respondWith(
    caches.match(request).then((cached) => {
      if (cached) return cached;
      return fetch(request).then((response) => {
        if (response && response.ok) {
          const copy = response.clone();
          caches.open(CACHE_NAME).then((cache) => cache.put(request, copy));
        }
        return response;
      });
    })
  );
});

const CACHE_NAME = "vamonosya-shell-v40";
const APP_SHELL = [
  "./",
  "./index.html",
  "./operadores.html",
  "./operator-loader.js",
  "./styles.css",
  "./supabase-config.js",
  "./script.js",
  "./cooperative.js",
  "./purchase.js?v=40",
  "./manifest.webmanifest",
  "./operadores.webmanifest",
  "./icons/vamonosya.svg",
  "./icons/vamonosya-192.png",
  "./icons/vamonosya-512.png",
  "./assets/destinos/granada.jpg",
  "./assets/destinos/esteli.jpg",
  "./assets/destinos/ometepe.jpg",
  "./assets/destinos/rivas.jpg",
  "./assets/destinos/san-juan-del-sur.jpg"
];

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => cache.addAll(APP_SHELL))
  );
  self.skipWaiting();
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches.keys()
      .then((cacheNames) => Promise.all(
        cacheNames
          .filter((name) => name.startsWith("vamonosya-") && name !== CACHE_NAME)
          .map((name) => caches.delete(name))
      ))
      .then(() => self.clients.claim())
  );
});

self.addEventListener("fetch", (event) => {
  if (event.request.method !== "GET" || new URL(event.request.url).origin !== self.location.origin) {
    return;
  }

  event.respondWith((async () => {
    let response;
    try {
      response = await fetch(event.request);
    } catch (error) {
      const cachedResponse = await caches.match(event.request);
      if (cachedResponse) {
        return cachedResponse;
      }
      throw error;
    }

    if (response.ok) {
      try {
        const cache = await caches.open(CACHE_NAME);
        await cache.put(event.request, response.clone());
      } catch (error) {
        console.error("No se pudo actualizar la caché de VamonosYa:", error);
      }
    }

    return response;
  })());
});

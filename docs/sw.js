const version = "fitness-runs-4";
const files = [
  "./",
  "app.mjs",
  "sync.mjs",
  "data.mjs",
  "style.css",
  "manifest.webmanifest",
  "icon.png",
];
self.addEventListener("install", (e) =>
  e.waitUntil(caches.open(version).then((c) => c.addAll(files))),
);
self.addEventListener("activate", (e) =>
  e.waitUntil(
    (async () => {
      for (const k of await caches.keys())
        if (k.startsWith("fitness-runs-") && k !== version)
          await caches.delete(k);
      await self.clients.claim();
    })(),
  ),
);
self.addEventListener("fetch", (e) => {
  if (
    e.request.method === "GET" &&
    !new URL(e.request.url).pathname.startsWith("/api/") &&
    e.request.url.startsWith(self.registration.scope)
  )
    e.respondWith(
      caches
        .open(version)
        .then(
          async (c) =>
            (await c.match(e.request, { ignoreSearch: true })) ||
            fetch(e.request),
        ),
    );
});

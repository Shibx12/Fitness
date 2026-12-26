// Only a verifier is configured on the server. The encryption key stays on the client.
export default {
  async fetch(request, env) {
    const reply = (body, status, revision) => new Response(body, {
      status,
      headers: {
        "Cache-Control": "no-store",
        "Content-Type": "application/octet-stream",
        "X-Content-Type-Options": "nosniff",
        "X-Revision": String(revision ?? 0),
      },
    });
    if (new URL(request.url).pathname !== "/api/sync") return reply(null,404);
    const auth = request.headers.get("Authorization") || "";
    if (!/^Bearer [a-f0-9]{64}$/.test(auth)) return reply(null,401);
    const digest = await crypto.subtle.digest("SHA-256",new TextEncoder().encode(auth.slice(7)));
    const check = Array.from(new Uint8Array(digest), b=>b.toString(16).padStart(2,"0")).join("");
    if (check !== env.SYNC_VERIFIER) return reply(null,401);
    try {
      if (request.method === "GET") {
        const row = await env.DB.prepare("SELECT rev, payload FROM vault WHERE id=1").first();
        return reply(row.payload ? new Uint8Array(row.payload) : null,200,row.rev);
      }
      if (!["PUT","DELETE"].includes(request.method)) return reply(null,405);
      const revision = request.headers.get("X-Revision");
      if (!revision || !/^\d{1,12}$/.test(revision)) return reply(null,400);
      const blob = request.method === "PUT" ? await request.arrayBuffer() : null;
      if (blob && (blob.byteLength < 30 || blob.byteLength > 1800000)) return reply(null,413);
      const result = await env.DB.prepare("UPDATE vault SET rev=rev+1,payload=? WHERE id=1 AND rev=?")
        .bind(blob,Number(revision)).run();
      return reply(null,result.meta.changes === 1 ? 204 : 409);
    } catch {
      return reply(null,503);
    }
  }
};

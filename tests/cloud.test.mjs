import test from "node:test";
import assert from "node:assert/strict";
import {randomBytes,createHash} from "node:crypto";
import {credentials,seal,unseal} from "../docs/sync.mjs";
import worker from "../cloud/worker.mjs";

const code=()=>randomBytes(32).toString("base64url");
test("encrypted records round-trip and reject changes and unrelated keys",async()=>{
  const {key}=await credentials(code());
  const runs=[{t:1700000000000,km:3,sec:940}];
  const buf=await (await seal(key,runs)).arrayBuffer();
  assert.deepEqual(await unseal(key,buf),runs);
  await assert.rejects(unseal((await credentials(code())).key,buf));
  new Uint8Array(buf)[14]^=1;
  await assert.rejects(unseal(key,buf));
});
test("no unauthenticated database access and stale writes fail",async()=>{
  const {token}=await credentials(code());
  const env={SYNC_VERIFIER:createHash("sha256").update(token).digest("hex")};
  const url="https://example.test/api/sync";
  assert.equal((await worker.fetch(new Request(url),env)).status,401);
  const headers={Authorization:"Bearer "+token,"X-Revision":"0"};
  env.DB={prepare:()=>({bind:()=>({run:async()=>({meta:{changes:0}})})})};
  assert.equal((await worker.fetch(new Request(url,{method:"PUT",headers,body:new Uint8Array(40)}),env)).status,409);
});

test("separate browser and home screen merge shortcut heart rates without losing history", async (t) => {
  const {synchronize} = await import("../docs/sync.mjs");
  const {parseShortcut} = await import("../docs/shortcut.mjs");
  let data, revision = 0;
  t.mock.method(globalThis, "fetch", async (path, {method,body,headers}) => {
    assert.equal(path, "/api/sync");
    if (method === "PUT") {
      assert.equal(headers["X-Revision"], String(revision));
      data = body;
      revision++;
    }
    return new Response(data, {headers: {"X-Revision": String(revision)}});
  });
  const secret = code();
  const old = Array.from({length:90}, (_,i) => ({
    t: Date.parse("2025-10-01") - 86400000*i, km:4, sec:1300, hr:140,
  }));
  const rows = Array.from({length:12}, (_,i) =>
    "R|2025-12-" + (28-i) + "T10:00:00-05:00|1860.365|5,153.153 m|154.75");
  const {runs} = parseShortcut("#fitness1." + "d".repeat(32) + "." +
    Buffer.from("FIT1\n" + rows.join("\n")).toString("base64"));
  await synchronize(secret, old);
  const browser = await synchronize(secret, runs);
  const home = await synchronize(secret, old);
  assert.equal(home.length, 102);
  assert.deepEqual(browser, home);
  assert.equal(home[0].t, Date.parse("2025-12-28T15:00:00Z"));
  assert.equal(Math.round(home[0].hr), 155);
  assert.deepEqual(home.slice(12), old);
  assert.equal(revision, 2);
});

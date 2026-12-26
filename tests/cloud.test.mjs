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

import {merge,parse} from "./data.mjs";
const encode = s => new TextEncoder().encode(s);
export async function credentials(code) {
  if (!/^[A-Za-z0-9_-]{43}$/.test(code)) throw Error("请填入完整的 43 位专属同步密钥");
  const secret = Uint8Array.from(atob(code.replaceAll("-","+").replaceAll("_","/")+"="), c=>c.charCodeAt(0));
  const root = await crypto.subtle.importKey("raw",secret,"HKDF",false,["deriveBits"]);
  const derive = info=>crypto.subtle.deriveBits({
    name:"HKDF",hash:"SHA-256",salt:encode("Fitness/v1"),info:encode(info)
  },root,256);
  const token = Array.from(new Uint8Array(await derive("auth")), b=>b.toString(16).padStart(2,"0")).join("");
  const key = await crypto.subtle.importKey("raw",await derive("records"),"AES-GCM",false,["encrypt","decrypt"]);
  return {token,key};
}
async function transform(bytes,stream) {
  return new Response(new Blob([bytes]).stream().pipeThrough(stream)).arrayBuffer();
}
export async function seal(key,runs) {
  const iv=crypto.getRandomValues(new Uint8Array(12));
  const plain=encode(JSON.stringify({fitness:1,runs}));
  const data=await transform(plain,new CompressionStream("gzip"));
  const encrypted=await crypto.subtle.encrypt({name:"AES-GCM",iv},key,data);
  return new Blob([iv,encrypted]);
}
export async function unseal(key,buf) {
  const compressed=await crypto.subtle.decrypt({name:"AES-GCM",iv:buf.slice(0,12)},key,buf.slice(12));
  return parse(new TextDecoder().decode(await transform(compressed,new DecompressionStream("gzip"))));
}
export async function synchronize(code,local,clear=false) {
  const {token,key}=await credentials(code);
  async function send(method,revision="",body) {
    let r;
    try {
      r=await fetch("/api/sync",{method,body,headers:{Authorization:"Bearer "+token,"X-Revision":revision},
        cache:"no-store",redirect:"error",signal:AbortSignal.timeout(30000)});
    } catch { throw Error("无法连接云端，本机数据仍保留，请联网后重试"); }
    if (!r.ok || !r.headers.has("X-Revision")) throw Error(({
      401:"同步密钥不匹配",409:"另一台设备刚更新，请重新同步",413:"已超过单份云备份上限，请使用本地 JSON"
    })[r.status] || "云端暂不可用，请稍后重试");
    return r;
  }
  const response=await send("GET");
  const revision=response.headers.get("X-Revision");
  if(clear) { await send("DELETE",revision); return; }
  const buf=await response.arrayBuffer();
  let remote=[];
  if(buf.byteLength) {
    try { remote=await unseal(key,buf); }
    catch { throw Error("云端记录校验失败，未覆盖任何记录"); }
  }
  const next=merge(remote,local);
  if(JSON.stringify(next)!==JSON.stringify(remote)){
    const data=await seal(key,next);
    if(data.size>1800000)throw Error("压缩后超过 1.8 MB，请改用本地 JSON 备份");
    await send("PUT",revision,data);
  }
  return next;
}

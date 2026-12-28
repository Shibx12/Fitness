import { parseShortcut } from "./shortcut.mjs";
import {synchronize} from "./sync.mjs";
import { clean, read, parse, merge, zoneSeconds } from "./data.mjs";
const $ = (id) => document.getElementById(id);
const panel = $("panel"),
  board = $("dashboard");
const sum = (a) => a.reduce((x, y) => x + y, 0);
const pad = (n) => String(n).padStart(2, "0");
const pace = (n) =>
  Math.floor(Math.round(n) / 60) + ":" + pad(Math.round(n) % 60);
const date = (t) =>
  new Date(t).toLocaleString("zh-CN", {
    year: "numeric",
    month: "short",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  });
const day = (t) => new Date(t).toDateString();
const shift = (n) => {
  const d = new Date();
  d.setDate(d.getDate() + n);
  return d.setHours(0, 0, 0, 0);
};
const stats = (items) =>
  '<div class="stats">' +
  items
    .map(
      ([a, b]) =>
        "<div><small>" + a + "</small><strong>" + b + "</strong></div>",
    )
    .join("") +
  "</div>";
const mean = (a) => (a?.length ? sum(a.map((p) => p[1])) / a.length : null);
const colors = ["#acacb4", "#55aefa", "#51d694", "#ff832d", "#ff6369"];
const metrics = {
  heart: ["心率", "次/分", "#ff5055"],
  pace: ["配速", "分/公里", "#ff8022"],
  steps: ["步频", "步/分", "#18b780"],
  height: ["海拔", "米", "#4696ff"],
};
let runs = [],
  idx = 0,
  range = 7,
  metric = "heart",
  demo = false,
  db;
function sample() {
  return [0, 2, 4, 6, 10, 15].map((days, i) => {
    const km = [8.32, 5.1, 10, 6.7, 7, 12][i],
      sec = Math.round(km * (322 + 5 * i));
    const line = (n, f) =>
      Array.from({ length: n }, (_, j) => [Math.round((j * sec) / n), f(j)]);
    return {
      t: shift(-days) + 7 * 3600000,
      km,
      sec,
      eff: 0.072 - i * 0.001,
      heart: line(150, (j) =>
        Math.round(
          96 +
            59 * (1 - Math.exp(-j / 16)) +
            6 * Math.sin(j / 7) +
            3 * Math.cos(j * 7),
        ),
      ),
      pace: line(Math.ceil(km), (j) => 320 + 15 * Math.sin(j)),
      steps: line(40, (j) => 172 + 5 * Math.cos(j)),
      height: line(40, (j) => 30 + 12 * Math.sin(j / 5)),
      zones: [0.09, 0.18, 0.32, 0.35, 0.06].map((v, j) => [
        j + 1,
        v * sec,
        j ? 110 + 12 * j : null,
        j === 4 ? null : 122 + 12 * j,
      ]),
    };
  });
}
// Local annotations stay out of the runs array, cloud payload and exports.
const zoneKey = t => "fitness.localZones." + t;
function localTimes(run) {
  if (demo || run.zones?.length) return null;
  try {
    const stored = localStorage.getItem(zoneKey(run.t));
    return stored ? zoneSeconds(JSON.parse(stored), run.sec) : null;
  } catch { return null; }
}
function zoneEntry(run) {
  if (demo || run.zones?.length) return "";
  const saved = localTimes(run);
  return `<details id="zoneEditor"><summary>${saved ? "修改" : "补录"}本次心率区间</summary>
    <p>${date(run.t)} · ${run.km.toFixed(2)} 公里 · ${pace(run.sec)}</p>
    <p>按苹果「健身」本次训练心率详情填写各区间时长（分:秒）。没有停留填 0:00。仅存于此浏览器，不上传，也不含在备份中。</p>
    <form id="zoneForm">${colors.map((_,i) =>
      `<label>区间 ${i+1}<input name="zone" required placeholder="0:00" value="${saved ? pace(saved[i]) : ""}"></label>`).join("")}
    <p id="zoneError" role="alert"></p><button class="primary">仅保存到本机</button></form></details>`;
}
function zones(list) {
  const current = list[idx];
  const subset = range === -1 ? [current] : list.filter((r) => !range || r.t >= shift(1 - range));
  const times = [0, 0, 0, 0, 0], rules = new Set();
  let count = 0, manual = 0;
  for (const r of subset) {
    const local = localTimes(r);
    if (local) {
      manual++;
      count++;
      local.forEach((n,i) => times[i] += n);
    } else if (r.zones?.length) {
      count++;
      rules.add(JSON.stringify(r.zones.map(([i, , a, b]) => [i, a, b])));
      for (const [i, n] of r.zones) times[i - 1] += n;
    }
  }
  const total = sum(times);
  return (
    '<section><h2>心率区间</h2><div class="tabs">' +
    [-1, 7, 30, 0]
      .map(
        (n) =>
          '<button data-days="' +
          n +
          '" class="' +
          (n === range ? "on" : "") +
          '">' +
          (n === -1 ? "本次" : n ? n + " 天" : "全部") +
          "</button>",
      )
      .join("") +
    "</div>" +
    (total
      ? '<div class="bar">' +
        times
          .map(
            (n, i) =>
              '<i style="background:' + colors[i] + ";flex:" + n + '"></i>',
          )
          .join("") +
        '</div><div class="stats zones">' +
        times
          .map(
            (n, i) =>
              "<div><small>区间 " +
              (i + 1) +
              "</small><b>" +
              Math.round((n * 100) / total) +
              "%</b><small>" +
              pace(n) +
              "</small></div>",
          )
          .join("") +
        "</div><p>" +
        count +
        " / " +
        subset.length +
        " 次有区间数据 · 时长为分:秒" +
        (manual ? " · 本机补录 " + manual + " 次" : "") +
        (rules.size > 1 ? " · 各次区间边界不同" : "") +
        "</p>"
      : "<p>暂无区间时长。快捷指令提供的平均心率无法还原各区间时长。可导入含区间的原版 Fitness CSV，或在「本次」补录。</p>") +
    (range === -1 ? zoneEntry(current) : "") +
    "</section>"
  );
}
function chart(id, points, color, format, caption) {
  const y = points.map((p) => p[1]),
    lo = y.reduce((a, b) => Math.min(a, b)),
    hi = y.reduce((a, b) => Math.max(a, b));
  const x0 = points[0][0],
    dx = points.at(-1)[0] - x0 || 1;
  const coords = points.map(([t, v]) => [
    6 + (308 * (t - x0)) / dx,
    hi === lo ? 68 : 122 - (108 * (v - lo)) / (hi - lo),
  ]);
  const xy = coords.map((p) => p.join(",")).join(" ");
  $(id).innerHTML =
    '<svg viewBox="0 0 320 136" role="img" aria-label="趋势图"><defs><linearGradient id="g' +
    id +
    '" x2="0" y2="1"><stop stop-color="' +
    color +
    '" stop-opacity=".23"/><stop offset="1" stop-color="' +
    color +
    '" stop-opacity="0"/></linearGradient></defs><path d="M6 14H314M6 68H314M6 122H314" stroke="currentColor" opacity=".09"/><polygon fill="url(#g' +
    id +
    ')" points="6,134 ' +
    xy +
    " " +
    coords.at(-1)[0] +
    ',134"/><polyline fill="none" stroke="' +
    color +
    '" stroke-width="2.4" stroke-linejoin="round" points="' +
    xy +
    '"/><circle r="4" fill="' +
    color +
    '"/></svg><small></small>';
  const svg = $(id).firstChild;
  function show(i) {
    const dot = svg.lastChild;
    dot.setAttribute("cx", coords[i][0]);
    dot.setAttribute("cy", coords[i][1]);
    $(id).lastChild.textContent =
      caption(points[i][0]) +
      " · " +
      format(y[i]) +
      "　范围 " +
      format(lo) +
      " – " +
      format(hi);
  }
  show(y.length - 1);
  svg.onpointermove = svg.onpointerdown = (e) => {
    const box = svg.getBoundingClientRect(),
      x = ((e.clientX - box.left) * 320) / box.width;
    show(
      coords.reduce(
        (best, p, i) =>
          Math.abs(p[0] - x) < Math.abs(coords[best][0] - x) ? i : best,
        0,
      ),
    );
  };
}
function render() {
  const list = demo ? sample() : runs;
  const monday = shift(-((new Date().getDay() + 6) % 7));
  const days = Array.from({ length: 7 }, (_, i) => {
    let d = new Date(monday);
    d.setDate(d.getDate() + i);
    return d;
  });
  const active = new Set(list.map((r) => day(r.t)));
  const week = list.filter((r) => days.some((d) => day(d) === day(r.t)));
  const mins = Math.round(sum(week.map((r) => r.sec)) / 60);
  const overview = stats([
    ["本周 · 公里", sum(week.map((r) => r.km)).toFixed(2)],
    ["时长 · 时:分", Math.floor(mins / 60) + ":" + pad(mins % 60)],
    ["累计 · 公里", sum(list.map((r) => r.km)).toFixed(1)],
  ]);
  const calendar =
    '<div class="days">' +
    days
      .map(
        (d, i) =>
          "<div><small>周" +
          "一二三四五六日"[i] +
          '</small><b class="' +
          (active.has(day(d)) ? "active" : "") +
          '">' +
          d.getDate() +
          "</b></div>",
      )
      .join("") +
    "</div>";
  board.innerHTML =
    (demo ? '<button id="exit">退出示例 · 以下为模拟数据</button>' : "") +
    "<section>" +
    overview +
    calendar +
    "</section>";
  if (!list.length) {
    board.innerHTML +=
      '<section><h2>记录你的第一跑</h2><p>打开「健康」→ 头像 → 导出所有健康数据，存到「我的 iPhone」。点「导入健康包」选 ZIP。下次重复操作会自动去重。所有分析都在本机完成。</p><button class="primary" id="start">导入或记录跑步</button><p><button id="try">查看示例分析 ›</button></p></section>';
    return;
  }
  const r = list[idx],
    hr = r.hr || mean(r.heart),
    cad = r.cad || mean(r.steps);
  const keys = Object.keys(metrics).filter((k) => r[k]?.length);
  if (!keys.includes(metric)) metric = keys[0];
  const trend = list
    .filter((r) => r.eff)
    .reverse()
    .map((r) => [r.t, r.eff]);
  board.innerHTML +=
    '<section><div class="row"><h2>' +
    (idx ? "历史跑步" : "最近跑步") +
    "</h2><small>共 " +
    list.length +
    ' 次</small></div><select aria-label="选择跑步" id="history">' +
    list
      .map(
        (a, i) =>
          "<option " +
          (idx === i ? "selected" : "") +
          ">" +
          date(a.t) + (a.indoor ? " · 室内" : "") +
          "　" +
          a.km.toFixed(2) +
          " km</option>",
      )
      .join("") +
    "</select>" +
    stats([
      ["距离 · 公里", r.km.toFixed(2)],
      ["时长 · 分:秒", pace(r.sec)],
      ["配速 · 分/km", pace(r.sec / r.km)],
    ]) +
    stats([
      ["心率 · 次/分", hr ? Math.round(hr) : "—"],
      ["步频 · 步/分", cad ? Math.round(cad) : "—"],
      ["效率", r.eff?.toFixed(4) ?? "—"],
    ]) +
    (keys.length
      ? '<div class="tabs">' +
        keys
          .map(
            (k) =>
              '<button data-key="' +
              k +
              '" class="' +
              (metric === k ? "on" : "") +
              '">' +
              metrics[k][0] +
              "</button>",
          )
          .join("") +
        '</div><div id="plot"></div>'
      : "") +
    (!keys.includes("heart") ? "<p>" + (hr ? "仅有平均心率。" : "缺少心率采样。") + "可重新导入含本次跑步心率的最新健康包来补充曲线。</p>" : "") +
    "</section>" +
    zones(list) +
    (trend.length
      ? '<section><h2>跑步效率</h2><p>速度（公里/小时）÷ 心率（次/分） · 原版计算值</p><div id="trend"></div></section>'
      : "");
  if ($("zoneForm")) $("zoneForm").onsubmit = e => {
    e.preventDefault();
    try {
      const values = new FormData(e.currentTarget).getAll("zone");
      zoneSeconds(values, r.sec);
      localStorage.setItem(zoneKey(r.t), JSON.stringify(values));
    } catch (error) {
      $("zoneError").textContent = error.message;
      return;
    }
    render();
    message("区间时长已保存在本机，未上传");
  };
  $("history").onchange = (e) => {
    idx = e.target.selectedIndex;
    render();
  };
  if (keys.length)
    chart(
      "plot",
      r[metric],
      metrics[metric][2],
      metric === "pace" ? pace : Math.round,
      (x) => pace(x) + " · " + metrics[metric][1],
    );
  if (trend.length) chart("trend", trend, "#ff8022", (v) => v.toFixed(4), date);
}
function save(incoming, remove = false, synced = false, skipped = 0) {
  const tx = db.transaction("runs", "readwrite"),
    store = tx.objectStore("runs");
  const req = store.getAll();
  req.onsuccess = () => {
    const old = req.result;
    const removedTime = remove ? runs[idx].t : null;
    if (remove) store.delete(removedTime);
    const next = remove
      ? old.filter((r) => r.t !== removedTime).reverse()
      : merge(old, incoming);
    if (!remove) for (const r of next) store.put(r);
    tx.oncomplete = () => {
      if (remove) localStorage.removeItem(zoneKey(removedTime));
      runs = next;
      demo = false;
      idx = 0;
      panel.close();
      render();
      if (synced) {
        $("status").textContent = runs.length
          ? "加密同步成功 · 共 " + runs.length + " 次"
          : "密钥验证通过。本机和云端暂无跑步记录，请运行快捷指令或导入健康包。";
        return;
      }
      $("status").textContent = remove
        ? "已删除该次跑步"
        : "新增 " +
          (next.length - old.length) +
          " 次 · 本机共 " +
          runs.length +
          " 次";
      if (skipped) $("status").textContent += " · 跳过 " + skipped + " 条不完整记录";
      if (!remove && remembered()) syncCloud(true);
    };
  };
  tx.onabort = () => message("本机保存失败，请检查可用空间");
}
function message(s) {
  if (!panel.open) {
    $("status").textContent = s;
    return;
  }
  $("msg").textContent = s;
  $("msg").scrollIntoView({ block: "nearest" });
}
async function ingest(fn) {
  try {
    if (!db) throw Error("本机存储不可用");
    message("正在读取，请保持页面打开…");
    const records = await fn();
    if (!records.length) throw Error("没有找到包含距离和时长的跑步记录");
    save(records);
  } catch (e) {
    message(
      e instanceof SyntaxError
        ? "格式无法识别，请检查文件或剪贴板"
        : e.name === "NotAllowedError"
          ? "无法读取剪贴板，请允许粘贴或使用文件导入"
          : e.message,
    );
  }
}
const keyName = "fitness.cloud.key";
function remembered() {
  try { return localStorage.getItem(keyName) || ""; }
  catch { return ""; }
}
function updateStorage() {
  $("storage").textContent = remembered() ? "导入后自动加密同步" : "本机保存 · 云同步需手动开启";
}
updateStorage();
let syncing = false;
async function syncCloud(auto=false, clear=false) {
  if (syncing || demo || !db) return message("请退出示例或等待当前操作完成");
  const code = auto ? remembered() : $("code").value.trim();
  const remember = auto || $("remember").checked;
  if (clear && !confirm("清空 Cloudflare 云端副本？本机数据仍保留，其他设备重新同步后可能再次上传。")) return;
  syncing=true;
  message("正在连接云端…");
  for (const id of ["syncNow","erase","forget","choose","close","sync","open","remove"]) $(id).disabled=true;
  try {
    const next=await synchronize(code,runs,clear);
    if (!auto) {
      if (remember && !clear) localStorage.setItem(keyName,code);
      else localStorage.removeItem(keyName);
      updateStorage();
    }
    if (clear) {
      $("code").value="";
      $("remember").checked=false;
      message("云端副本已清空，本机自动同步已关闭");
    } else save(next,false,true);
  } catch (e) { message(e.message); }
  finally {
    syncing=false;
    for (const id of ["syncNow","erase","forget","choose","close","sync","open"]) $(id).disabled=false;
    $("remove").disabled=demo||!runs.length;
  }
}
$("syncNow").onclick=()=>syncCloud();
$("erase").onclick=()=>syncCloud(false,true);
$("forget").onclick=()=>{
  localStorage.removeItem(keyName);
  $("code").value="";
  $("remember").checked=false;
  updateStorage();
  message("已关闭自动同步并忘记本机密钥");
};
panel.onclose=()=>{ $("code").value=""; };
function openPanel() {
  $("code").value=remembered();
  $("remember").checked=!!remembered();
  $("msg").textContent = "";
  const d = new Date();
  $("entry").elements.date.value = new Date(d - d.getTimezoneOffset() * 60000)
    .toISOString()
    .slice(0, 16);
  for (const id of ["backup", "export", "remove"])
    $(id).disabled = demo || !runs.length;
  panel.showModal();
}
$("open").onclick = openPanel;
$("close").onclick = () => panel.close();
$("sync").onclick = $("choose").onclick = () => $("files").click();
$("files").onchange = async (e) => {
  const files = [...e.target.files];
  e.target.value = "";
  if (files.length)
    await ingest(async () => {
      const rows = [];
      for (const f of files) rows.push(...(await read(f, message)));
      return rows;
    });
};
$("paste").onclick = () =>
  ingest(async () => parse(await navigator.clipboard.readText()));
$("entry").onsubmit = (e) => {
  e.preventDefault();
  const f = e.target.elements;
  ingest(() => [
    clean({
      t: Date.parse(f.date.value),
      km: +f.distance.value,
      sec: f.duration.value.split(":").reduce((v, n) => v * 60 + Number(n), 0),
      hr: +f.hr.value,
    }),
  ]);
};
$("remove").onclick = () => {
  if (confirm("删除 " + date(runs[idx].t) + " 的本地记录？")) save([], true);
};
function download(name, text, type) {
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([text], { type }));
  a.download = name;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 60000);
}
$("backup").onclick = () =>
  download(
    "Fitness.json",
    JSON.stringify({ fitness: 1, runs }),
    "application/json",
  );
$("export").onclick = () =>
  download(
    "Fitness.csv",
    "start_date,distance_km,duration_seconds,pace_sec_km,heart_bpm,cadence_spm,efficiency\r\n" +
      runs
        .map((r) =>
          [
            new Date(r.t).toISOString(),
            r.km,
            r.sec,
            r.sec / r.km,
            r.hr || mean(r.heart),
            r.cad || mean(r.steps),
            r.eff,
          ].join(","),
        )
        .join("\r\n"),
    "text/csv",
  );
board.onclick = (e) => {
  const { id, dataset } = e.target;
  if (id === "start") return openPanel();
  if (id === "try" || id === "exit") {
    demo = id === "try";
    idx = 0;
  } else if (dataset.days) range = +dataset.days;
  else if (dataset.key) metric = dataset.key;
  else return;
  render();
};
// Clear the fragment immediately, including when local storage isn't ready.
function takeFragment() {
  const hash = location.hash;
  if (!hash.startsWith("#fitness1.")) return "";
  history.replaceState(null, "", location.pathname + location.search);
  return hash;
}
let pendingShortcut = takeFragment();
let loaded = false;
const pairing = "fitness.shortcut.id";
function receiveShortcut(hash) {
  if (!hash) return;
  if (!loaded) { pendingShortcut = hash; return; }
  if (syncing || panel.open) return message("请完成当前操作，再运行快捷指令。");
  try {
    const {id, runs: incoming, skipped} = parseShortcut(hash);
    if (localStorage.getItem(pairing) !== id) {
      const sample = incoming[0];
      if (!confirm("这是你刚运行的「Fitness 跑步同步」吗？\n将导入 " + incoming.length +
        " 次跑步，最近一次 " + date(sample.t) + "，" + sample.km.toFixed(2) + " 公里。\n" +
        "仅在数据正确时允许。以后此指令将自动导入。" +
        (remembered() ? "已开启加密云同步。" : "当前只保存在此浏览器。")))
        return message("已取消，没有导入。");
      localStorage.setItem(pairing, id);
    }
    save(incoming,false,false,skipped);
  } catch (e) { message(e.message); }
}
window.addEventListener("hashchange", () => receiveShortcut(takeFragment()));
$("unpair").onclick=()=>{
  localStorage.removeItem(pairing);
  message("已解除配对，下次运行将重新确认。");
};
const request = indexedDB.open("fitness-outdoor-v1", 1);
request.onupgradeneeded = () =>
  request.result.createObjectStore("runs", { keyPath: "t" });
request.onerror = () =>
  ($("status").textContent = "本机存储不可用，请使用普通浏览模式");
request.onsuccess = () => {
  db = request.result;
  db.transaction("runs").objectStore("runs").getAll().onsuccess = (e) => {
    runs = e.target.result.reverse();
    render();
    loaded = true;
    receiveShortcut(pendingShortcut);
    pendingShortcut = "";
  };
};
if ("serviceWorker" in navigator)
  navigator.serviceWorker
    .register("./sw.js")
    .then(() => navigator.serviceWorker.ready)
    .then(() => ($("offline").textContent = "可离线打开"))
    .catch(() => ($("offline").textContent = "离线缓存不可用"));
else $("offline").textContent = "仅在线使用";

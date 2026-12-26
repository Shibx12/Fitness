// Only a short, explicitly structured batch from the local shortcut is accepted.
import { clean } from "./data.mjs";

function decimals(value) {
  const s = value.replace(/[\s'’]/g, "");
  if (!/^\d[\d.,]*$/.test(s)) return [];
  const values = new Set();
  for (const decimal of [".", ","]) {
    const [a,b="",extra] = s.split(decimal);
    if (extra !== undefined || !/^\d*$/.test(b)) continue;
    if (!/^\d+$/.test(a) && !/^\d{1,3}([,.]\d{3})+$/.test(a)) continue;
    values.add(Number(a.replace(/[.,]/g, "") + "." + b));
  }
  return [...values].filter(Number.isFinite);
}
const scale = {
  km:1, 公里:1, 千米:1, m:0.001, 米:0.001, mi:1.609344,
  mile:1.609344, miles:1.609344, 英里:1.609344, ft:0.0003048, 英尺:0.0003048
};

export function parseShortcut(hash) {
  const match = /^#fitness1\.([a-f0-9]{32})\.(.+)$/.exec(hash);
  if (!match || hash.length>8192) throw Error("快捷指令链接不完整，请重新运行");
  let rows;
  try {
    const payload = atob(decodeURIComponent(match[2]));
    const text = new TextDecoder("utf-8",{fatal:true}).decode(Uint8Array.from(payload,c=>c.charCodeAt(0)));
    rows = text.trim().split(/\r?\n/);
    if (rows.shift() !== "FIT1" || rows.length>12) throw Error();
  } catch { throw Error("快捷指令数据格式不正确，请重新运行"); }
  if (!rows.length) throw Error("最近 12 次训练中没有可用跑步。请确认 Actions 有权读取训练，等手表同步后重试。");
  const runs=[];
  for (const row of rows) {
    const [tag,date,time,distance,pulse,extra]=row.normalize("NFKC").split("|");
    if (tag!=="R" || extra!==undefined || pulse===undefined ||
        !/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(Z|[+-]\d\d:?\d\d)$/.test(date)) continue;
    const t=Date.parse(date);
    if (!(t>0 && t<Date.now()+86400000)) continue;
    const d=/^\s*([\d.,'’\s]+)([a-zA-Z\u4e00-\u9fff]*)\s*$/.exec(distance);
    if (!d) continue;
    const unit=d[2].toLowerCase();
    const factors=unit?[scale[unit]]:[0.001,1];
    const candidates=new Map();
    for (const sec of decimals(time)) for (const n of decimals(d[1])) for(const factor of factors) {
      const km=n*factor, speed=3600*km/sec;
      if (km>0 && km<1000 && sec>=5 && sec<604800 && speed>=0.3 && speed<=50)
        candidates.set(km+":"+sec,{t,km,sec});
    }
    if (candidates.size!==1) continue;
    const hr=decimals(pulse.replace(/\s*(bpm|次\/分|次\/分钟|count\/min)$/i,"")).find(v=>v>0&&v<300);
    runs.push(clean({...candidates.values().next().value,hr}));
  }
  if (!runs.length) throw Error("没有可识别的跑步时长和距离，请检查 Actions 对训练和距离的读取权限。");
  return {id:match[1],runs,skipped:rows.length-runs.length};
}

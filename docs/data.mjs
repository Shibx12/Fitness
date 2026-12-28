export function timestamp(s) {
  return Date.parse(
    String(s).replace(
      /^(\d{4}-\d\d-\d\d) (\d\d:\d\d:\d\d) ([+-]\d\d)(\d\d)$/,
      "$1T$2$3:$4",
    ),
  );
}
function km(n, u) {
  return +n * ({ m: 0.001, km: 1, mi: 1.609344, miles: 1.609344 }[u] ?? NaN);
}
export function clean(r) {
  if (
    !(
      Number.isSafeInteger(r.t) &&
      r.t > 0 &&
      r.t < 4102444800000 &&
      Number.isFinite(r.km) &&
      r.km > 0 &&
      r.km < 5000 &&
      Number.isFinite(r.sec) &&
      r.sec > 0 &&
      r.sec < 2592000
    )
  )
    throw Error("请检查日期、公里数和时长");
  const out = { t: Math.floor(r.t / 1000) * 1000, km: r.km, sec: r.sec };
  if (r.indoor === true) out.indoor = true;
  for (const k of ["hr", "cad", "eff"])
    if (Number.isFinite(r[k]) && r[k] > 0 && r[k] < 1000) out[k] = r[k];
  for (const k of ["heart", "pace", "steps", "height", "zones"]) {
    if (!r[k]?.length) continue;
    out[k] = r[k]
      .map(([x, y, a, b]) => {
        if (
          !Number.isFinite(x) ||
          x < 0 ||
          x > 1e7 ||
          !Number.isFinite(y) ||
          Math.abs(y) > 1e7
        )
          throw Error("采样值无效");
        if (k !== "zones") return [x, y];
        if (!Number.isInteger(x) || x < 1 || x > 5 || y < 0)
          throw Error("区间无效");
        return [
          x,
          y,
          Number.isFinite(a) ? a : null,
          Number.isFinite(b) ? b : null,
        ];
      })
      .sort((a, b) => a[0] - b[0]);
  }
  return out;
}
function csv(s) {
  const runs = new Map();
  for (const line of s.trim().split(/\r?\n/).slice(1)) {
    const [
      id,
      start,
      ,
      distance,
      duration,
      key,
      i,
      elapsed,
      value,
      min,
      max,
      unit,
      ,
      ,
      avg,
      ,
      date,
    ] = line
      .split(/,(?=(?:[^"]*"[^"]*")*[^"]*$)/)
      .map((x) => x.replace(/^"|"$/g, ""));
    if (key === "workout")
      runs.set(id, { t: timestamp(start), km: +distance, sec: +duration });
    const r = runs.get(id);
    if (!r || !value) continue;
    if (key === "running_efficiency") r.eff = +value;
    if (key === "heart_rate_zone")
      (r.zones ??= []).push([+i, +value, min ? +min : null, max ? +max : null]);
    if (key === "elevation_minute")
      (r.height ??= []).push([(timestamp(date) - r.t) / 1000, +value]);
    const field = { pace: "pace", heart_rate: "heart", cadence: "steps" }[key];
    if (typeof field === "string")
      (r[field] ??= []).push([
        +elapsed,
        +value / (unit === "sec/mi" ? 1.609344 : 1),
      ]);
  }
  return [...runs.values()];
}
export function parse(s) {
  s = s.trim();
  if (/^"?workout_id/.test(s)) return csv(s).map(clean);
  const j = JSON.parse(s);
  if (j.fitness === 1) return j.runs.map(clean);
  const list = j.data?.workouts ?? j.workouts ?? (Array.isArray(j) ? j : [j]);
  return list
    .filter(
      (w) =>
        /^((outdoor |indoor )?run(ning)?|户外跑步|室内跑步|跑步)$/i.test(w.name),
    )
    .map((w) => {
      const t = timestamp(w.start);
      const heart = (w.heartRateData || [])
        .map((p) => [
          (timestamp(p.date) - t) / 1000,
          +(p.Avg ?? p.avg ?? p.qty),
        ])
        .filter(([x, y]) => x >= 0 && y > 0);
      return clean({
        t,
        indoor: !!(w.isIndoor || w.indoor || /^(Indoor |室内)/i.test(w.name)),
        km: km(w.distance?.qty, w.distance?.units),
        sec: +w.duration,
        hr: +(w.avgHeartRate?.qty ?? w.heartRate?.avg?.qty),
        cad: +w.stepCadence?.qty,
        heart,
      });
    });
}
// Read only workout blocks. Ignore unrelated Health records and route coordinates.
export async function apple(stream, intervals = []) {
  const runs = [];
  let buf = "",
    ended = false;
  const attr = (tag, k) =>
    tag?.match(new RegExp("\\b" + k + '="([^"]*)"'))?.[1];
  const reader = stream.pipeThrough(new TextDecoderStream()).getReader();
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    buf += value;
    if (buf.includes("</HealthData>")) ended = true;
    while (true) {
      const i = buf.search(/<Workout\s/);
      if (i < 0) {
        buf = buf.slice(-32);
        break;
      }
      buf = buf.slice(i);
      const end = buf.indexOf(">");
      if (end < 0) break;
      const tag = buf.slice(0, end + 1);
      const stop = tag.endsWith("/>") ? end + 1 : buf.indexOf("</Workout>");
      if (stop < 0) {
        if (buf.length > 16000000) throw Error("单次训练过大，请改用 JSON");
        break;
      }
      const block = buf.slice(0, stop);
      buf = buf.slice(stop);
      if (attr(tag, "workoutActivityType") !== "HKWorkoutActivityTypeRunning") continue;
      const indoor = (block.match(/<MetadataEntry\s[^>]*>/g) || []).some(
        x => attr(x,"key") === "HKIndoorWorkout" && /^(1|true|yes)$/i.test(attr(x,"value"))
      );
      const stats = block.match(/<WorkoutStatistics\s[^>]*>/g) || [];
      const stat = (k) =>
        stats.find((x) => attr(x, "type") === "HKQuantityTypeIdentifier" + k);
      const d = stat("DistanceWalkingRunning");
      const distance = km(attr(d,"sum"),attr(d,"unit")) ||
        km(attr(tag,"totalDistance"),attr(tag,"totalDistanceUnit"));
      const t = timestamp(attr(tag, "startDate"));
      const finish = timestamp(attr(tag, "endDate"));
      const sec =
        +attr(tag, "duration") *
        { min: 60, s: 1, sec: 1, hr: 3600, h: 3600 }[attr(tag, "durationUnit")] || (finish - t) / 1000;
      if (distance > 0 && sec > 0 && t > 0) {
        runs.push(
          clean({
            t, indoor,
            km: distance,
            sec,
            hr: +attr(stat("HeartRate"), "average"),
            cad: (+attr(stat("StepCount"), "sum") * 60) / sec,
          }),
        );
        intervals.push({start:t, end:finish > t ? finish : t + sec * 1000,
          run:runs.at(-1), bins:new Map()});
      }
    }
  }
  if (!ended) throw Error("请选择完整的健康导出 XML");
  return runs;
}
// Apple exports samples before workouts. Reopen the stream rather than
// keeping the entire health history in memory. Retain only in-run bins.
async function addHeart(stream, intervals) {
  intervals.sort((a,b)=>a.start-b.start);
  const reader=stream.pipeThrough(new TextDecoderStream()).getReader();
  let tail="";
  while(true) {
    const {done,value}=await reader.read();
    if(done) break;
    const text=tail+value;
    const cut=text.lastIndexOf(">");
    tail=text.slice(cut+1);
    if(tail.length>16000000) throw Error("健康文件格式异常");
    const tags=/<Record\s[^>]*>/g;
    for (const [tag] of text.slice(0,cut+1).matchAll(tags)) {
      if (!tag.includes('type="HKQuantityTypeIdentifierHeartRate"')) continue;
      const at=timestamp(tag.match(/\bstartDate="([^"]+)"/)?.[1]);
      if (!Number.isFinite(at)) continue;
      let lo=0, hi=intervals.length;
      while(lo<hi) {
        const mid=(lo+hi)>>>1;
        if(intervals[mid].start<=at) lo=mid+1;
        else hi=mid;
      }
      const window=intervals[lo-1];
      if(!window || at>=window.end) continue;
      const bpm=Number(tag.match(/\bvalue="([^"]+)"/)?.[1]);
      if(!(bpm>0 && bpm<300)) continue;
      const second=Math.floor((at-window.start)/10000)*10;
      const bin=window.bins.get(second) || [0,0];
      bin[0]+=bpm;
      bin[1]++;
      window.bins.set(second,bin);
    }
  }
  for(const {run,bins} of intervals) {
    if(bins.size) run.heart=Array.from(bins,([s,[total,n]])=>[s,Math.round(total/n)])
      .sort((a,b)=>a[0]-b[0]);
  }
}

// Locate export.xml in a standard ZIP central directory without unpacking the archive.
async function xmlStream(file) {
  const view = async (a, n) =>
    new DataView(await file.slice(a, a + n).arrayBuffer());
  const tail = await view(Math.max(0, file.size - 65557), 65557);
  let p = tail.byteLength - 22;
  while (p >= 0 && tail.getUint32(p, true) !== 0x06054b50) p--;
  if (p >= 0) {
    const size = tail.getUint32(p + 12, true);
    if (size < 16000000) {
      const dir = await view(tail.getUint32(p + 16, true), size);
      for (let i = 0; i + 46 <= dir.byteLength; ) {
        const u = (n) => dir.getUint16(i + n, true);
        const name = new TextDecoder().decode(
          new Uint8Array(dir.buffer, i + 46, u(28)),
        );
        if (/(^|\/)(export|导出)\.xml$/i.test(name) && [0, 8].includes(u(10))) {
          const offset = dir.getUint32(i + 42, true);
          const local = await view(offset, 30);
          const a =
            offset + 30 + local.getUint16(26, true) + local.getUint16(28, true);
          const stream = file
            .slice(a, a + dir.getUint32(i + 20, true))
            .stream();
          return u(10)
            ? stream.pipeThrough(new DecompressionStream("deflate-raw"))
            : stream;
        }
        i += 46 + u(28) + u(30) + u(32);
      }
    }
  }
  throw Error("请在「文件」中解压，选择 export.xml 或导出.xml");
}
export async function read(file, progress=()=>{}) {
  if (/\.(zip|xml)$/i.test(file.name)) {
    const open=()=>/\.zip$/i.test(file.name) ? xmlStream(file) : file.stream();
    const intervals=[];
    progress("1/2 正在查找室内和户外跑步，请保持页面打开…");
    const runs=await apple(await open(),intervals);
    if(runs.length) {
      progress("2/2 已找到 "+runs.length+" 次跑步，正在提取运动中的心率…");
      await addHeart(await open(),intervals);
    }
    return runs;
  }
  if (file.size > 50000000) throw Error("请分批导出，每个文件小于 50 MB");
  return parse(await file.text());
}
export function merge(old, incoming) {
  const map = new Map(old.map((r) => [r.t, r]));
  for (const r of incoming) {
    const prev = map.get(r.t);
    map.set(r.t, { ...r, ...prev });
  }
  return [...map.values()].sort((a, b) => b.t - a.t);
}

// Accept only observed zone times. Missing sensor time remains unclassified.
export function zoneSeconds(values, duration) {
  if (values.length !== 5) throw Error("请填写五个心率区间");
  const seconds = values.map(value => {
    const time = String(value).trim().replaceAll("：", ":");
    if (!/^(?:\d{1,3}:)?\d{1,4}:[0-5]\d$/.test(time) ||
        (time.split(":").length === 3 && +time.split(":")[1] >= 60))
      throw Error("请输入分:秒或时:分:秒，零时长填 0:00");
    return time.split(":").reduce((n, part) => n * 60 + Number(part), 0);
  });
  const total = seconds.reduce((a,b) => a+b, 0);
  if (!total || total > Math.ceil(duration) + 2)
    throw Error("请核对区间合计与本次训练时长");
  return seconds;
}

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
        /^(outdoor run(ning)?|running|户外跑步|跑步)$/i.test(w.name) &&
        !w.isIndoor &&
        !w.indoor,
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
        km: km(w.distance?.qty, w.distance?.units),
        sec: +w.duration,
        hr: +(w.avgHeartRate?.qty ?? w.heartRate?.avg?.qty),
        cad: +w.stepCadence?.qty,
        heart,
      });
    });
}
// Read only workout blocks. Ignore unrelated Health records and route coordinates.
export async function apple(stream) {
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
      if (
        attr(tag, "workoutActivityType") !== "HKWorkoutActivityTypeRunning" ||
        /key="HKIndoorWorkout"\s+value="(1|true|YES)"/i.test(block)
      )
        continue;
      const stats = block.match(/<WorkoutStatistics\s[^>]*>/g) || [];
      const stat = (k) =>
        stats.find((x) => attr(x, "type") === "HKQuantityTypeIdentifier" + k);
      const d = stat("DistanceWalkingRunning");
      const distance = km(
        attr(d, "sum") ?? attr(tag, "totalDistance"),
        attr(d, "unit") ?? attr(tag, "totalDistanceUnit"),
      );
      const sec =
        +attr(tag, "duration") *
        { min: 60, s: 1, sec: 1, hr: 3600, h: 3600 }[attr(tag, "durationUnit")];
      if (distance > 0 && sec > 0)
        runs.push(
          clean({
            t: timestamp(attr(tag, "startDate")),
            km: distance,
            sec,
            hr: +attr(stat("HeartRate"), "average"),
            cad: (+attr(stat("StepCount"), "sum") * 60) / sec,
          }),
        );
    }
  }
  if (!ended) throw Error("请选择完整的健康导出 XML");
  return runs;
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
export async function read(file) {
  if (/\.zip$/i.test(file.name)) return apple(await xmlStream(file));
  if (/\.xml$/i.test(file.name)) return apple(file.stream());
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

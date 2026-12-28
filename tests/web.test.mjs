import test from "node:test";
import assert from "node:assert/strict";
import { merge, parse, apple, read } from "../docs/data.mjs";
const csv =
  "\uFEFFworkout_id,start_date,end_date,distance_km,duration_seconds,metric\r\na,2026-02-01T01:00:00Z,,5,1500,workout\r\na,,,,,heart_rate,1,10,141\r\na,,,,,heart_rate_zone,2,,93,120,135\r\na,,,,,pace,1,483,483,,,sec/mi\r\na,,,,,running_efficiency,,1200,0.076\r\na,,,,,elevation_minute,,,12,,,,,,,,2026-02-01T01:01:00Z";
test("native export, units and backup", () => {
  const [r] = parse(csv);
  assert.deepEqual(r.heart, [[10, 141]]);
  assert.deepEqual(r.zones, [[2, 93, 120, 135]]);
  assert.deepEqual(r.height, [[60, 12]]);
  assert.equal(Math.round(r.pace[0][1]), 300);
  assert.equal(r.eff, 0.076);
  assert.deepEqual(parse(JSON.stringify({ fitness: 1, runs: [r] })), [r]);
});
test("shortcut and duplicate import", () => {
  const [r] = parse(
    JSON.stringify({
      data: {
        workouts: [
          {
            name: "Running",
            start: "2026-02-01 09:00:00 +0800",
            distance: { qty: 5000, units: "m" },
            duration: 1500,
          },
          { name: "Cycling" },
        ],
      },
    }),
  );
  assert.equal(r.km, 5);
  assert.deepEqual(merge([r], parse(csv)), parse(csv));
});
test("invalid data rejected", () =>
  assert.throws(() => parse('{"fitness":1,"runs":[{"km":-5}]}')));
test("streamed Apple workouts", async () => {
  const w =
    '<Workout workoutActivityType="HKWorkoutActivityTypeRunning" startDate="2026-02-01 09:00:00 +0800" duration="25" durationUnit="min"><WorkoutStatistics type="HKQuantityTypeIdentifierDistanceWalkingRunning" sum="5" unit="km"/></Workout>';
  const xml =
    "<HealthData>" +
    w +
    w.replace(
      "</Workout>",
      '<MetadataEntry key="HKIndoorWorkout" value="1"/></Workout>',
    ) +
    "</HealthData>";
  const stream = new ReadableStream({
    start(c) {
      for (const ch of xml) c.enqueue(new TextEncoder().encode(ch));
      c.close();
    },
  });
  assert.deepEqual(await apple(stream), [
    { t: Date.parse("2026-02-01T01:00:00Z"), km: 5, sec: 1500 },
    { t: Date.parse("2026-02-01T01:00:00Z"), km: 5, sec: 1500, indoor: true },
  ]);
});
test("recent treadmill run and in-workout heart samples including pauses in elapsed time",async()=>{
  const rec=(time,value)=>'<Record type="HKQuantityTypeIdentifierHeartRate" startDate="2026-12-26 09:'+time+' -0500" value="'+value+'" unit="count/min"/>';
  const data='<HealthData>'+rec('00:01',80)+rec('01:01',143)+rec('01:08',147)+rec('02:20',151)+rec('03:00',100)+
    '<Workout workoutActivityType="HKWorkoutActivityTypeRunning" startDate="2026-12-26 09:01:00 -0500" endDate="2026-12-26 09:03:00 -0500" duration="1" durationUnit="min">'+
    '<MetadataEntry value="YES" key="HKIndoorWorkout"/><WorkoutStatistics type="HKQuantityTypeIdentifierDistanceWalkingRunning" sum="210" unit="m"/></Workout></HealthData>';
  const file=new File([data],"export.xml");
  const [r]=await read(file);
  assert.equal(r.indoor,true);
  assert.equal(r.km,0.21);
  assert.deepEqual(r.heart,[[0,145],[80,151]]);
  assert.deepEqual(parse(JSON.stringify({fitness:1,runs:[r]})),[r]);
  const old={t:r.t,km:r.km,sec:r.sec};
  assert.deepEqual(merge([old],[r]),[r]);
  const history=Array.from({length:90},(_,i)=>({...old,t:r.t-(i+1)*86400000}));
  const latest=merge(history,[r]);
  assert.deepEqual(latest,[r,...history]);
  assert.deepEqual(merge(latest,[r]),latest);
});

test("zone entry validates five measured durations without assigning missing time", async () => {
  const {zoneSeconds} = await import("../docs/data.mjs");
  const values = ["0:00","1：02","03:03","1:00:00","0:10"];
  assert.deepEqual(zoneSeconds(values,4000),[0,62,183,3600,10]);
  for (const bad of [[],Array(5).fill("0:00"),Array(5).fill("1:60"),Array(5).fill("1:91:00"),values])
    assert.throws(()=>zoneSeconds(bad,60));
});

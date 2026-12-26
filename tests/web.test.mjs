import test from "node:test";
import assert from "node:assert/strict";
import { merge, parse, apple } from "../docs/data.mjs";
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
  ]);
});

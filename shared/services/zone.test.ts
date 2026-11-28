// shared/services/zone.test.ts — times and days are counted in the business's time zone, whatever the device's is.
import { test } from "node:test";
import assert from "node:assert/strict";
import { dateField, fromFields, startOfDay, timeField, zonedTime } from "./zone.ts";

test("a day starts at midnight in the business's zone, not the device's", () => {
  // 22:00 in Erbil (UTC+3) is 19:00 UTC; Erbil's day began at 21:00 UTC the evening before
  const erbilTen = new Date("2026-11-27T19:00:00Z");
  assert.equal(startOfDay(erbilTen, "Asia/Baghdad").toISOString(), "2026-11-26T21:00:00.000Z");
  // the same moment is still 27 November in Toronto (UTC-5), whose day began at 05:00 UTC
  assert.equal(startOfDay(erbilTen, "America/Toronto").toISOString(), "2026-11-27T05:00:00.000Z");
  assert.equal(startOfDay(erbilTen, "Asia/Baghdad", 1).toISOString(), "2026-11-27T21:00:00.000Z");
});

test("the date and time fields read and write in the business's zone", () => {
  const at = zonedTime(2026, 11, 28, 21, 0, "Asia/Baghdad");
  assert.equal(at.toISOString(), "2026-11-28T18:00:00.000Z");
  assert.equal(dateField(at, "Asia/Baghdad"), "2026-11-28");
  assert.equal(timeField(at, "Asia/Baghdad"), "21:00");
  assert.equal(fromFields("2026-11-28", "21:00", "Asia/Baghdad")?.toISOString(), at.toISOString());
  assert.equal(fromFields("", "21:00", "Asia/Baghdad"), null);
});

test("a day across a daylight-saving change still starts at midnight", () => {
  // Toronto moves its clocks back on 1 November 2026: that day starts at 04:00 UTC, the next at 05:00 UTC
  assert.equal(startOfDay(new Date("2026-11-01T12:00:00Z"), "America/Toronto").toISOString(), "2026-11-01T04:00:00.000Z");
  assert.equal(startOfDay(new Date("2026-11-02T12:00:00Z"), "America/Toronto").toISOString(), "2026-11-02T05:00:00.000Z");
});

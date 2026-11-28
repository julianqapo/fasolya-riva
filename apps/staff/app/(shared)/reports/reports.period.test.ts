// apps/staff/app/(shared)/reports/reports.period.test.ts — the periods start where a person expects, in the business's own
// day: today at midnight, 7 days counting today, this month on the 1st, the year on January 1.
import { test } from "node:test";
import assert from "node:assert/strict";
import { periodStart } from "./reports.period.ts";

test("each period starts at midnight of its first day, in the business's time zone", () => {
  const now = new Date("2026-11-26T12:30:00Z");   // 15:30 in Erbil
  const iso = (p: Parameters<typeof periodStart>[0]) => periodStart(p, now, "Asia/Baghdad").toISOString();
  assert.equal(iso("today"), "2026-11-25T21:00:00.000Z");
  assert.equal(iso("week"), "2026-11-19T21:00:00.000Z");
  assert.equal(iso("month"), "2026-10-31T21:00:00.000Z");
  assert.equal(iso("year"), "2025-12-31T21:00:00.000Z");
});

test("late evening in Erbil is already the next day there, whatever the device's clock says", () => {
  // 23:30 in Erbil on 26 November is 20:30 UTC: still the 26th in Toronto, but Erbil's "today" is the 26th from 21:00 UTC the 25th
  const now = new Date("2026-11-26T20:30:00Z");
  assert.equal(periodStart("today", now, "Asia/Baghdad").toISOString(), "2026-11-25T21:00:00.000Z");
  assert.equal(periodStart("today", new Date("2026-11-26T21:30:00Z"), "Asia/Baghdad").toISOString(), "2026-11-26T21:00:00.000Z");
});

// apps/staff/app/(shared)/reports/reports.period.test.ts — the periods start where a person expects: today at midnight,
// 7 days counting today, this month on the 1st, the year on January 1.
import { test } from "node:test";
import assert from "node:assert/strict";
import { periodStart } from "./reports.period.ts";

test("each period starts at midnight of its first day", () => {
  const now = new Date(2026, 10, 26, 15, 30);
  assert.deepEqual(periodStart("today", now), new Date(2026, 10, 26));
  assert.deepEqual(periodStart("week", now), new Date(2026, 10, 20));
  assert.deepEqual(periodStart("month", now), new Date(2026, 10, 1));
  assert.deepEqual(periodStart("year", now), new Date(2026, 0, 1));
});

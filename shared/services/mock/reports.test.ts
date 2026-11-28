// shared/services/mock/reports.test.ts — the pretend month-end table pages and sorts as list_month_ends does.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockReports } from "./reports.ts";

test("month-ends: newest first, sorted by the column asked, counted", async () => {
  const d = mockReports({ delayMs: 0 });
  const p = await d.months({ sort: "month", descending: true, offset: 0 });
  assert.equal(p.total, 3);
  assert.deepEqual(p.rows.map((m) => m.month), ["2026-10-01", "2026-09-01", "2026-08-01"]);
  assert.deepEqual((await d.months({ sort: "cash", descending: true, offset: 0 })).rows.map((m) => m.balance), [360000, 320000, 280000]);
  assert.equal((await d.months({ sort: "month", descending: true, offset: 50 })).rows.length, 0);
  assert.equal((await d.load(new Date())).suppliersOwed, 3);
});

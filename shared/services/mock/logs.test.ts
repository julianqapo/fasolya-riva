// shared/services/mock/logs.test.ts — the pretend history filters and pages like the real one, and fieldChange reads the
// shapes the database writes.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockLogs } from "./logs.ts";
import { fieldChange } from "../logs.ts";

test("filters by person, the system, table and time; pages by id", async () => {
  const d = mockLogs({ delayMs: 0 });
  const all = { from: null, who: null, table: null, before: null, limit: 100 };
  assert.equal((await d.list(all)).length, 6);
  assert.deepEqual((await d.list({ ...all, who: 2 })).map((r) => r.id), [12, 11]);
  assert.deepEqual((await d.list({ ...all, who: "system" })).map((r) => r.id), [7]);
  assert.deepEqual((await d.list({ ...all, table: "staff" })).map((r) => r.id), [8]);
  assert.deepEqual((await d.list({ ...all, limit: 2, before: 11 })).map((r) => r.id), [10, 9]);
  assert.equal((await d.list({ ...all, from: new Date(Date.now() - 3600_000) })).length, 3);
});

test("a changed field gives its old and new values; a plain value is what was saved", () => {
  assert.deepEqual(fieldChange({ old_value: 1, new_value: 2 }), { old: 1, now: 2, changed: true });
  assert.deepEqual(fieldChange({ new_value: "x" }), { old: null, now: "x", changed: true });
  assert.deepEqual(fieldChange(5), { old: null, now: 5, changed: false });
});

test("the table: one person or everyone, sorted by the column asked, the system last", async () => {
  const d = mockLogs({ delayMs: 0, now: () => new Date(2026, 10, 27, 12).getTime() });
  const all = await d.page({ period: "30_days", who: null, sort: "when", descending: true, offset: 0 });
  assert.equal(all.total, 6);
  assert.deepEqual(all.rows.map((r) => r.id), [12, 11, 10, 9, 8, 7]);
  assert.deepEqual((await d.page({ period: "30_days", who: 2, sort: "when", descending: true, offset: 0 })).rows.map((r) => r.id), [12, 11]);
  const byWho = (await d.page({ period: "30_days", who: null, sort: "who", descending: false, offset: 0 })).rows;
  assert.equal(byWho[byWho.length - 1]!.who.id, null);
  assert.equal((await d.page({ period: "30_days", who: null, sort: "when", descending: true, offset: 50 })).rows.length, 0);
});

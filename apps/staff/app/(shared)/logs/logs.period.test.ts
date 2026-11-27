// apps/staff/app/(shared)/logs/logs.period.test.ts — the Activity log's periods and how raw values read.
import { test } from "node:test";
import assert from "node:assert/strict";
import { fieldWords, periodStart, valueText } from "./logs.period.ts";

test("periods start at midnight; all has no start", () => {
  const now = new Date(2026, 10, 27, 9, 0);
  assert.deepEqual(periodStart("today", now), new Date(2026, 10, 27));
  assert.deepEqual(periodStart("week", now), new Date(2026, 10, 21));
  assert.equal(periodStart("all", now), null);
});

test("values read as words, never a raw row", () => {
  assert.equal(fieldWords("id_currency"), "currency");
  assert.equal(valueText(true, "Yes", "No", "—"), "Yes");
  assert.equal(valueText(null, "Yes", "No", "—"), "—");
  assert.equal(valueText({ en: "Kebab", ar: "كباب" }, "Yes", "No", "—"), "Kebab, كباب");
  assert.equal(valueText({ id: 1, inner: { a: 1 } }, "Yes", "No", "—"), "1");
});

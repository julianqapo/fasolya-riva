// shared/services/inventory.test.ts — one product's line on the Inventory page, worked out from its live batches.
import { test } from "node:test";
import assert from "node:assert/strict";
import { isLow, pageOf, PAGE, summary, type StockItem, type StockQuery } from "./inventory.ts";

const p = { id: 1, name: { en: "Chicken" }, section: null, unit: "kg" as const, isActive: true, left: 18.5 };

test("value is each live batch at its own cost; cost each is that value per unit left; the soonest expiry wins", () => {
  const x = summary(p, [{ quantity: 20, left: 12, expiry: "2026-11-28", costBase: 9000 }, { quantity: 25, left: 6.5, expiry: "2026-11-27", costBase: 8800 }], true);
  assert.deepEqual([x.value, x.costEach, x.expiry, x.batches], [165200, 8930, "2026-11-27", 2]);
  assert.equal(x.share, 18.5 / 45);
});

test("a login that may not see costs gets no cost each and no value; no live batch is an empty bar", () => {
  const x = summary(p, [{ quantity: 10, left: 1, expiry: null, costBase: null }], false);
  assert.deepEqual([x.value, x.costEach], [null, null]);
  assert.equal(summary({ ...p, left: 0 }, [], true).share, 0);
});

test("Low is under a quarter of what the live batches held, and never for a product that is out", () => {
  assert.equal(isLow(summary(p, [{ quantity: 100, left: 20, expiry: null, costBase: 1 }], true)), true);
  assert.equal(isLow(summary(p, [{ quantity: 100, left: 30, expiry: null, costBase: 1 }], true)), false);
  assert.equal(isLow(summary({ ...p, left: 0 }, [], true)), false);
});

// pageOf: the order and the pages list_stock answers (TABLE READ RULE), as the pretend service gives them
const IQD = { id: 1, code: "IQD", symbol: "د.ع", decimals: 0, isBase: true };
const item = (id: number, left: number, value: number | null, en = `Item ${id}`): StockItem =>
  ({ id, name: { en, ar: `صنف ${id}` }, section: null, unit: "kg", isActive: true, left, share: 1, batches: 1, expiry: null, costEach: null, value });
const many = Array.from({ length: 120 }, (_, i) => item(i + 1, i % 3, i % 10 === 0 ? null : (i * 7919) % 1000));
const q: StockQuery = { filter: "all", search: "", sort: "value", descending: true, language: "en", offset: 0 };

test("a page is 50 rows; three pages hold every row once; the footer counts every matching row, not only the page", () => {
  const pages = [0, 50, 100].map((offset) => pageOf(many, { ...q, offset }, IQD, true));
  assert.deepEqual(pages.map((p) => p.rows.length), [PAGE, PAGE, 20]);
  assert.equal(new Set(pages.flatMap((p) => p.rows.map((r) => r.id))).size, 120);
  assert.equal(pages[0].total, 120);
  assert.equal(pages[0].batches, 120);
});

test("sorted across every row, empty values last either way, ties by id; the other way round when descending is off", () => {
  const rows = [0, 50, 100].flatMap((offset) => pageOf(many, { ...q, offset }, IQD, true).rows);
  const values = rows.map((r) => r.value);
  assert.equal(values[0], Math.max(...values.filter((v): v is number => v !== null)));
  assert.ok(values.slice(-12).every((v) => v === null), "empty values come last");
  const up = pageOf(many, { ...q, descending: false }, IQD, true).rows;
  assert.equal(up[0].value, Math.min(...values.filter((v): v is number => v !== null)));
});

test("filter and search: counts per filter with the search applied; the search reads every language", () => {
  const p = pageOf(many, { ...q, filter: "out", search: "صنف 1" }, IQD, true);
  assert.ok(p.rows.every((r) => r.left <= 0));
  assert.equal(p.counts.all, p.counts.in + p.counts.out);
  assert.equal(p.total, p.counts.out);
  assert.equal(pageOf(many, q, IQD, false).value, null, "no value without the cost permission");
});

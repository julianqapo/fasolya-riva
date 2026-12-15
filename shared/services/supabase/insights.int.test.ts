// shared/services/supabase/insights.int.test.ts — the Insights service on real rows (NO DUMMY DATA RULE): on the development
// shop PC database Riva's owner reads each of the five tabs, and every answer is what the database counted (a page is at
// most 50 rows and says how many there are; the second page starts after the first); Riva's waiter, who has no
// advanced_reports, reads none of them (ADVANCED REPORTS RULE, 0346). Skipped without the development database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabaseInsights } from "./insights.ts";
import { errorCode } from "../errors.ts";
import type { InsightsDb } from "../insights.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
let dev: DevServer, owner: InsightsDb, waiter: InsightsDb;
const year = () => new Date(Date.now() - 300 * 24 * 3600 * 1000);

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  owner = supabaseInsights(await dev.owner(1), () => {});
  waiter = supabaseInsights(await dev.waiter("riva"), () => {});
});
after(async () => { if (!skip) await dev.close(); });

test("the owner reads every tab, counted and paged by the database", { skip }, async () => {
  assert.match(await owner.baseCurrency(), /^[A-Z]{3}$/);
  const f = await owner.forecast({ sort: "name", descending: false, language: "en", offset: 0 });
  assert.ok(f.rows.length <= 50 && f.rows.length <= f.total);
  assert.equal(f.counts.good + f.counts.rough + f.counts.none, f.total, "every product is good, rough or none");
  for (const r of f.rows) if (r.confidence === "none") assert.equal(r.week, null, "no forecast: no number");
  if (f.total > 1) {
    const second = await owner.forecast({ sort: "name", descending: false, language: "en", offset: 1 });
    assert.equal(second.rows[0]?.id, f.rows[1]?.id, "the second page starts after the first row");
  }
  const w = await owner.waste(year(), { sort: "cost", descending: true, language: "en", offset: 0 });
  assert.equal(Math.round(w.damagedCost + w.expiredCost), Math.round(w.cost), "damaged and expired make the whole waste");
  const p = await owner.profit(year(), { sort: "profit", descending: true, language: "ar", offset: 0 });
  for (let i = 1; i < p.rows.length; i++) assert.ok(p.rows[i - 1].profit >= p.rows[i].profit, "sorted by profit, largest first");
  const b = await owner.busyHours(year());
  assert.equal(b.cells.reduce((n, c) => n + c.bills, 0), b.bills, "the cells add up to the bills");
  const list = await owner.shoppingList(30);
  assert.equal(Math.round(list.suppliers.reduce((n, x) => n + x.total, 0)), Math.round(list.total), "the list's total is its suppliers'");
  const s = await owner.suppliers("all", { sort: "saving_month", descending: true, language: "en", offset: 0 });
  assert.ok(s.counts.cheaper <= s.counts.all && s.counts.raised <= s.counts.all);
  for (const r of s.rows) if (r.cheapest && r.last) assert.ok(r.saving >= 0 && r.cheapest.price <= Math.max(...r.offers.map((o) => o.price)));
});

test("a login without advanced_reports reads none of them", { skip }, async () => {
  const q = { descending: true, language: "en" as const, offset: 0 };
  assert.equal(await code(waiter.forecast({ ...q, sort: "name" })), "NO_PERMISSION");
  assert.equal(await code(waiter.waste(year(), { ...q, sort: "cost" })), "NO_PERMISSION");
  assert.equal(await code(waiter.profit(year(), { ...q, sort: "profit" })), "NO_PERMISSION");
  assert.equal(await code(waiter.busyHours(year())), "NO_PERMISSION");
  assert.equal(await code(waiter.suppliers("all", { ...q, sort: "name" })), "NO_PERMISSION");
  assert.equal(await code(waiter.shoppingList(7)), "NO_PERMISSION");
});

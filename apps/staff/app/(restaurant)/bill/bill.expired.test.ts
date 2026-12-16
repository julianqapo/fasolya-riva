// apps/staff/app/(restaurant)/bill/bill.expired.test.ts — the Bill's expired-stock warning never goes quiet in silence
// (CLEAR ERRORS; 2026-12-15). The menu reads the batches past their expiry date beside the dishes; when that one read fails,
// the menu still opens, but no dish can show its warning, so the Bill says so with Try again. Why a guard: the read once
// answered "nothing expired" on any failure. Example: product_finish.item_left 4, expiry_date yesterday; the read timed out on
// a slow tablet, the chicken showed no warning, and a sale took the expired batch first.
// The read itself on real rows (no failure, no expiredError) is tested in shared/services/supabase/menu.int.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const service = readFileSync("shared/services/supabase/menu.ts", "utf8");
const sections = readFileSync("apps/staff/app/(restaurant)/bill/bill.sections.tsx", "utf8");

test("a failed read of the expired batches is kept as expiredError, never answered as none expired", () => {
  const read = service.slice(service.indexOf('client.from("product_finish")'), service.indexOf("]);", service.indexOf('client.from("product_finish")')));
  assert.ok(read.length > 0, "the expired batches' read is found");
  assert.doesNotMatch(read, /\.catch\(\(\) => \[\]\)/, "a failure would look like nothing expired");
  assert.match(read, /\.catch\(\(e: unknown\) => \{ expiredError = errorCode\(e\); return \[\]; \}\)/, "the failure's code is kept");
  assert.match(service, /\.\.\.\(expiredError \? \{ expiredError \} : \{\}\)/, "and returned with the menu");
});

test("the Bill says the expiry dates could not be read, with Try again, on every screen", () => {
  const grid = sections.slice(sections.indexOf("export function DishGrid"), sections.indexOf("export function BillColumn"));
  assert.match(grid, /<Reveal show=\{!!m\.expiredError\}>[\s\S]*?t\("expired_unread"\)[\s\S]*?onClick=\{s\.retryMenu\}/);
  for (const v of ["desktop", "tablet", "phone"])
    assert.match(readFileSync(`apps/staff/app/(restaurant)/bill/bill.view.${v}.tsx`, "utf8"), /<DishGrid /, `${v} shows the dishes and the line`);
  for (const l of ["en", "ar", "syr", "ku"])
    assert.ok(JSON.parse(readFileSync(`apps/staff/app/(restaurant)/bill/i18n/${l}.json`, "utf8")).expired_unread, `${l} has the line's words`);
});

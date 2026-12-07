// apps/staff/app/request-key.test.ts — guard for the REQUEST KEY RULE on the screens (sql/RULES.md: REQUEST KEY RULE; added
// 2026-12-07, when five money pages were found to show only the message): a page that sends a request key must act on
// REQUEST_KEY_REUSED itself, by reloading what it shows and giving the next tap a new key. Why: that answer means the first
// try was saved; a page that only shows the message keeps the old list, so staff type the payment again by hand.
// Example: Omar's 25,000 debt payment is saved but its reply is lost; Customers still showed him owing it, so it was taken twice.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";

const keyed = ["apps/staff/app", "apps/customer/app"].flatMap((dir) =>
  readdirSync(dir, { recursive: true, encoding: "utf8" })
    .filter((f) => /\.tsx?$/.test(f) && !f.endsWith(".test.ts"))
    .map((f) => `${dir}/${f}`)
    .filter((f) => readFileSync(f, "utf8").includes("newRequestKey(")));

test("the guard finds the pages that send a request key", () => {
  for (const page of ["bill", "customers", "expenses", "inventory", "suppliers", "corrections", "bookings", "floor", "menu"])
    assert.ok(keyed.some((f) => f.endsWith(`/${page}.logic.ts`)), `${page}.logic.ts sends a key`);
});

test("every page that sends a request key acts on REQUEST_KEY_REUSED, not only shows it", () => {
  for (const f of keyed)
    assert.match(readFileSync(f, "utf8"), /[!=]==\s*"REQUEST_KEY_REUSED"/,
      `${f}: after REQUEST_KEY_REUSED, reload what the page shows and clear its key (as bill.logic.ts does)`);
});

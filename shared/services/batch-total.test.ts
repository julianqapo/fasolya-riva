// shared/services/batch-total.test.ts — a batch saved without its total (a shop PC still on a version before 0087) is shown at
// cost × quantity rounded to 3 decimals, exactly as the database fills it (trg_product_finish_set_cost_base: round(…, 3)), on
// every screen. Why: Suppliers rounded it to a whole number while Inventory kept 3 decimals; 10 bottles at $0.333 showed $3
// on the invoice and $3.33 in stock (owner, 2026-12-09).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = join(import.meta.dirname, "..", "..");
const read = (p: string) => readFileSync(join(root, p), "utf8");

test("the database fills a missing batch total at 3 decimals", () => {
  assert.match(read("sql/triggers/fn_product_finish_set_cost_base.sql"),
    /NEW\.total_cost := COALESCE\(NEW\.total_cost, pg_catalog\.round\(NEW\.quantity \* NEW\.cost, 3\)\)/);
});

test("every screen that works out a missing batch total rounds it to 3 decimals, never to a whole number", () => {
  for (const f of ["shared/services/supabase/suppliers.ts", "shared/services/supabase/inventory.ts"]) {
    const src = read(f);
    // the fallback: a cost times a quantity, used when the saved total is missing
    const fallbacks = [...src.matchAll(/Math\.round\(([^;\n]*cost[^;\n]*)\)/g)].map((m) => m[0]);
    assert.ok(fallbacks.length > 0, `${f}: its fallback was found`);
    for (const fb of fallbacks) assert.match(fb, /\* 1000\) \/ 1000/, `${f}: ${fb}`);
  }
});

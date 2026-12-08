// shared/services/split-line-guard.test.ts — guard (SPLIT-PRINTING RULE, 0249): no app or service reads only the parent rows of
// the order lines. A sale taken from two batches is a parent (the first batch's part) and a child per other batch; a screen
// that drops the children shows "Cola × 3" for 9 colas the bill charges. Read the children too and add them with fullLines()
// (shared/services/supabase/bills.ts), as the Bill, Kitchen and Corrections pages do.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";

const root = join(new URL(".", import.meta.url).pathname, "../..");
const files = (dir: string): string[] => readdirSync(dir).flatMap((f) => {
  const p = join(dir, f);
  if (f === "node_modules" || f === ".next") return [];
  return statSync(p).isDirectory() ? files(p) : /\.tsx?$/.test(f) && !/\.test\.tsx?$/.test(f) ? [p] : [];
});

test("no app or service keeps only the parent order lines and drops their split children", () => {
  const found = ["shared/services", "apps/staff/app", "apps/customer/app"].flatMap((d) => files(join(root, d)))
    .filter((p) => /\.is\(\s*["']parent_order_id["']\s*,\s*null\s*\)/.test(readFileSync(p, "utf8")))
    .map((p) => p.slice(root.length + 1));
  assert.deepEqual(found, [], "read the split children too and add them to their parent with fullLines()");
});

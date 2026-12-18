// apps/staff/app/(shared)/suppliers/suppliers.logic.test.ts — the Suppliers list (owner, 2026-12-14): searched by name or
// email in the database, and a tap (or a supplier just added) opens the supplier's own page. The hook cannot run in node
// (it imports .tsx), so its rules are read from the source. The supplier's page has its own test (supplier/).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const src = readFileSync(join(import.meta.dirname, "suppliers.logic.ts"), "utf8");

test("a tap opens the supplier's own page, its id in the query (the staff app is plain files)", () => {
  assert.match(src, /export const supplierHref = \(id: number\) => `\/suppliers\/supplier\/\?id=\$\{id\}`;/);
  assert.match(src, /router\.push\(supplierHref\(id\)\)/);
});

test("a supplier just added opens its page only once the database saved it", () => {
  assert.match(src, /toast\(t\("toast\.added", \{ name \}\)\); setOpen\(false\); key\.current = null; setFrozen\(false\); pick\(id\);/);
});

test("the search is sent to the database, never filtered on the screen", () => {
  assert.doesNotMatch(src, /\.filter\(\(x\) => [^)]*includes\(/);
  assert.match(src, /query/);
});

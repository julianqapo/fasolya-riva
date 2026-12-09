// apps/staff/app/(shared)/suppliers/suppliers.logic.test.ts — the Suppliers page shows only the answer read for what is on
// screen, reloads the invoices of whoever is on screen after a save, leaves a removed supplier only once it was saved,
// opens a supplier just added wherever it sorts, and reads the products again at every Receive stock (owner, 2026-12-09).
// The hook cannot run in node (it imports .tsx), so its rules are read from the source; forPicked runs for real.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { forPicked } from "../../../../../shared/services/suppliers.ts";

const src = readFileSync(join(import.meta.dirname, "suppliers.logic.ts"), "utf8");
const AL_NOOR = 1, BAGHDAD_MEAT = 2;

test("a late answer for the supplier tapped before is never shown under the new one", () => {
  const alNoor = { id: AL_NOOR, list: [], error: null };
  assert.equal(forPicked(alNoor, BAGHDAD_MEAT), null, "Al-Noor's late invoices under Baghdad Meat: loading instead");
  assert.equal(forPicked(alNoor, null), null);
  assert.equal(forPicked(null, BAGHDAD_MEAT), null);
  assert.equal(forPicked(alNoor, AL_NOOR), alNoor);
});

test("invoices and the open invoice are read only through forPicked, each with its own error", () => {
  assert.match(src, /const myInvoices = forPicked\(invoiceAnswer, current\?\.id \?\? null\);/);
  assert.match(src, /const myDetail = forPicked\(detailAnswer, pickedInvoice\);/);
  assert.doesNotMatch(src, /setInvoices\(|setDetail\(|partError/, "no answer stored without the id it was read for");
  // only the newest request may answer
  assert.match(src, /if \(n === invoicesAsked\.current\)/);
  assert.match(src, /if \(n === detailAsked\.current\)/);
});

test("after a save the invoices of whoever is on screen are read again, not only a tapped supplier's", () => {
  const refresh = src.slice(src.indexOf("const refresh = useCallback"), src.indexOf("const inv = detail"));
  assert.match(refresh, /setInvoicesRound\(/);
  assert.doesNotMatch(refresh, /picked !== null/, "the first supplier shown by itself has picked === null");
  assert.match(src, /\[current\?\.id, invoicesRound, loadInvoices\]/);
});

test("a removed supplier leaves the screen only once the database saved it", () => {
  const save = src.slice(src.indexOf("const saveSupplier"), src.indexOf("const saveInvoice"));
  assert.match(save, /removed \? \(\) => setPicked\(null\) : undefined\);/);
  assert.match(src, /after\?\.\(\); await refresh\(\); return true;/, "after() runs only on success");
});

test("a supplier just added is loaded wherever it sorts, then opened", () => {
  assert.match(src, /await load\(true, id\); pick\(id\);/);
  assert.match(src, /until !== undefined && q\.rows\.length < q\.total && !q\.rows\.some\(\(r\) => r\.id === until\)/);
});

test("Receive stock reads the products again at every opening", () => {
  const open = src.slice(src.indexOf("const open = useCallback"), src.indexOf("const close = useCallback"));
  assert.match(open, /loadProducts\(!!products\);/);
  assert.doesNotMatch(open, /if \(!products\) loadProducts/);
});

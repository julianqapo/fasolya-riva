// apps/staff/app/(shared)/suppliers/suppliers.logic.test.ts — the Suppliers page shows only the answer read for what is on
// screen, reloads the invoices of whoever is on screen after a save, leaves a removed supplier only once it was saved,
// opens a supplier just added wherever it sorts, and reads the products again at every Receive stock (owner, 2026-12-09).
// The hook cannot run in node (it imports .tsx), so its rules are read from the source; forPicked runs for real.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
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

// CLEAR ERRORS: every code a database function of this page raises has words, the page's own or the shared ones. Why:
// EMAIL_TAKEN (another supplier has this email) showed "Something went wrong", so the owner kept trying the same email
// (owner, 2026-12-09). BILL_CLOSED is raised by set_discount and remove_discount only for a bill, never an invoice.
test("every code the Suppliers functions raise has its own words", () => {
  const root = join(import.meta.dirname, "..", "..", "..", "..", "..");
  const service = readFileSync(join(root, "shared/services/supabase/suppliers.ts"), "utf8");
  const fns = [...service.matchAll(/call(?:<[^(]*?>)?\(\s*"([a-z_0-9]+)"/gs)].map((m) => m[1]);
  assert.ok(fns.includes("update_supplier") && fns.includes("record_invoice_payment"), "the functions are found");
  const known = new Set([...src.match(/const KNOWN = \[([^\]]*)\]/)![1].matchAll(/"([A-Z_]+)"/g)].map((m) => m[1]));
  const shared = JSON.parse(readFileSync(join(root, "shared/ui/i18n/en.json"), "utf8"));
  const missing = fns.flatMap((fn) => [...readFileSync(join(root, `sql/rpc/${fn}.sql`), "utf8").matchAll(/fn_raise\('([A-Z_]+)'/g)]
    .map((m) => m[1]).filter((c) => c !== "BILL_CLOSED" && !known.has(c) && !(`error.${c}` in shared)).map((c) => `${fn}: ${c}`));
  assert.deepEqual([...new Set(missing)], []);
});

// REMOVED SUPPLIER RULE (0259): the tables themselves refuse too (SUPPLIER_OWED, SUPPLIER_OWES_US, SUPPLIER_REMOVED), past
// every function, so a guard on a supplier or invoice table must have words on this page as well. INVOICE_LOCKED is left
// out: no function ever changes an invoice's supplier, currency, rate or number, so only a direct write meets it.
test("every code a supplier or invoice table refuses with has its own words", () => {
  const root = join(import.meta.dirname, "..", "..", "..", "..", "..");
  const dir = join(root, "sql/triggers");
  const known = new Set([...src.match(/const KNOWN = \[([^\]]*)\]/)![1].matchAll(/"([A-Z_]+)"/g)].map((m) => m[1]));
  const shared = JSON.parse(readFileSync(join(root, "shared/ui/i18n/en.json"), "utf8"));
  const guards = readdirSync(dir).map((f) => readFileSync(join(dir, f), "utf8"))
    .filter((s) => /ON (public\.)?(invoice|supplier|invoice_transaction|invoice_discount)\b/.test(s));
  const codes = new Set(guards.flatMap((s) => [...s.matchAll(/fn_raise\('([A-Z_]+)'/g)].map((m) => m[1])));
  assert.ok(codes.has("SUPPLIER_OWED") && codes.has("SUPPLIER_REMOVED"), "the guards are found");
  assert.deepEqual([...codes].filter((c) => c !== "INVOICE_LOCKED" && !known.has(c) && !(`error.${c}` in shared)), []);
});

test("a Remove refused for money owed says how much, only when the total points that way", () => {
  const view = readFileSync(join(import.meta.dirname, "suppliers.windows.tsx"), "utf8");
  assert.match(view, /s\.problem === "SUPPLIER_OWED" \? s\.current\.due > 0 : s\.current\.due < 0/);
  assert.match(src, /c === "SUPPLIER_OWED" \|\| c === "SUPPLIER_OWES_US" \|\| c === "SUPPLIER_REMOVED"\) void refresh\(\)/);
  for (const l of ["en", "ar", "syr", "ku"]) {
    const words = JSON.parse(readFileSync(join(import.meta.dirname, "i18n", `${l}.json`), "utf8"));
    for (const k of ["SUPPLIER_OWED_amount", "SUPPLIER_OWES_US_amount"]) assert.match(words[`error.${k}`], /\{amount\}/, `${l} ${k}`);
  }
});

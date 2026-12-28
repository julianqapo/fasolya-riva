// apps/staff/app/(shared)/suppliers/supplier/supplier.logic.test.ts — a supplier's own page (owner, 2026-12-14): the supplier
// and the invoice beside the list are each read with useRecord, the invoices are filtered and sorted by the database, a
// removed supplier leaves the page only once it was saved, every code its functions and tables raise has words, and the due
// day is checked before it is sent. The hook cannot run in node (it imports .tsx), so its rules are read from the source;
// statusOf and daysBetween are plain and run here. That an answer shows only under its own record is the shared rule of
// every page: shared/ui/record.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

const src = readFileSync(join(import.meta.dirname, "supplier.logic.ts"), "utf8");
const root = join(import.meta.dirname, "..", "..", "..", "..", "..", "..");

// statusOf and daysBetween are copied out of the source and run, so the test needs no React (the hook imports .tsx)
const plain = (name: string) => src.slice(src.indexOf(`export const ${name} =`), src.indexOf(";\n", src.indexOf(`export const ${name} =`)) + 1)
  .replace(/^export /, "").replace(/\(inv: Pick<Invoice, "isPaid" \| "dueDate">, today: string \| null\): InvoiceStatus/, "(inv, today)")
  .replace(/\(a: string, b: string\)/, "(a, b)");
// eslint-disable-next-line no-new-func -- the two plain helpers, run as they are written
const { statusOf, daysBetween } = new Function(`${plain("statusOf")}\n${plain("daysBetween")}\nreturn { statusOf, daysBetween };`)() as {
  statusOf: (inv: { isPaid: boolean; dueDate: string | null }, today: string | null) => string; daysBetween: (a: string, b: string) => number };

test("an invoice's state: paid first, overdue only once its day is before today, else not paid (as list_supplier_invoices)", () => {
  assert.equal(statusOf({ isPaid: true, dueDate: "2026-01-01" }, "2026-12-14"), "paid");
  assert.equal(statusOf({ isPaid: false, dueDate: "2026-12-13" }, "2026-12-14"), "overdue");
  assert.equal(statusOf({ isPaid: false, dueDate: "2026-12-14" }, "2026-12-14"), "open", "due today is not late yet");
  assert.equal(statusOf({ isPaid: false, dueDate: null }, "2026-12-14"), "open", "no due day is never overdue");
  assert.equal(statusOf({ isPaid: false, dueDate: "2026-12-13" }, null), "open", "today not known yet: nothing is called late");
  assert.equal(daysBetween("2026-12-01", "2026-12-14"), 13);
  assert.equal(daysBetween("2026-03-28", "2026-03-30"), 2, "a clock change does not move a day");
});

test("the supplier and the open invoice are each read with useRecord; the invoices from the database, filtered and sorted", () => {
  assert.match(src, /const supplierRecord = useRecord\(id, \(k\) => withTimeout\(db\.suppliers\.supplier\(k\)\)\);/);
  assert.match(src, /const detailRecord = useRecord\(shownInvoice, \(k\) => withTimeout\(db\.suppliers\.invoice\(k\)\)\);/);
  assert.match(src, /db\.suppliers\.invoicePage\(\{ idSupplier: id \?\? 0, filter, sort: sort\.by as InvoiceSort,/);
  assert.doesNotMatch(src, /\.sort\(\(/, "the database sorts (TABLE READ RULE), never the screen");
});

test("a switched filter or sort starts from its own first invoice", () => {
  assert.match(src, /const setFilter = useCallback\(\(f: InvoiceFilter\) => \{ setFilterNow\(f\); setPickedInvoice\(null\); \}, \[\]\);/);
  assert.match(src, /const setSort = useCallback\(\(s: Sort\) => \{ setSortNow\(s\); setPickedInvoice\(null\); \}, \[\]\);/);
});

test("a removed supplier leaves the page only once the database saved it", () => {
  const save = src.slice(src.indexOf("const saveSupplier"), src.indexOf("const saveInvoice"));
  assert.match(save, /removed: true \}\)\);\s*toast\(t\("toast\.removed", \{ name \}\)\); setWin\(null\); router\.push\("\/suppliers\/"\);/);
  assert.match(src, /if \(what\) keys\.current\.delete\(what\); setFrozen\(keys\.current\.frozen\(\)\); await refresh\(\); return true;/, "a save forgets only its own key, on success, and unlocks");
});

test("a due day or expiry outside 2000 to 2199 is said before it is sent (invoice_due_date_range, fn_product_finish_expiry_range)", () => {
  assert.match(src, /import \{ goodDay, linesToSend, usePaper \} from "\.\/supplier\.paper\.ts";/);
  assert.match(src, /if \(newDue && !goodDay\(newDue\)\) return setProblem\("DUE_DATE_INVALID"\);/);
  assert.match(src, /if \(day && !goodDay\(day\)\) return setProblem\("DUE_DATE_INVALID"\);/);
  assert.match(src, /const expiry = lineForm\.expiry\.trim\(\) \|\| null;\s*if \(expiry && !goodDay\(expiry\)\) return setProblem\("EXPIRY_INVALID"\);/);
  assert.match(src, /db\.inventory\.correct\(b\.id, q, total, lineForm\.note\.trim\(\) \|\| null, expiry\)/);
  const winSrc = readFileSync(join(import.meta.dirname, "supplier.windows.tsx"), "utf8");
  assert.match(winSrc, /label=\{t\("expiry"\)\}.*value=\{s\.lineForm\.expiry\}/);
  assert.match(winSrc, /fact\(t\("line_expiry"\)/);
});

test("Receive stock reads the products again at every opening", () => {
  const open = src.slice(src.indexOf("const open = useCallback"), src.indexOf("const close = useCallback"));
  assert.match(open, /loadProducts\(!!products\);/);
});

const known = new Set([...src.match(/const KNOWN = \[([^\]]*)\]/s)![1].matchAll(/"([A-Z_]+)"/g)].map((m) => m[1]));
const shared = JSON.parse(readFileSync(join(root, "shared/ui/i18n/en.json"), "utf8"));
const own = JSON.parse(readFileSync(join(import.meta.dirname, "i18n", "en.json"), "utf8"));

// CLEAR ERRORS: every code a database function of this page raises has words, the page's own or the shared ones.
// BILL_CLOSED is raised by set_discount and remove_discount only for a bill, never an invoice. BATCH_NEEDS_INVOICE only for a
// batch made here (STOCK FROM AN INVOICE RULE, 0371): every receive_stock this page sends is 'purchase', on its invoice.
const NOT_HERE = new Set(["BILL_CLOSED", "BATCH_NEEDS_INVOICE"]);
test("every code the Suppliers functions raise has its own words", () => {
  const service = readFileSync(join(root, "shared/services/supabase/suppliers.ts"), "utf8");
  const fns = [...service.matchAll(/call(?:<[^(]*?>)?\(\s*"([a-z_0-9]+)"/gs)].map((m) => m[1]);
  assert.ok(fns.includes("set_invoice_due_date") && fns.includes("list_supplier_invoices"), "the functions are found");
  const missing = fns.flatMap((fn) => [...readFileSync(join(root, `sql/rpc/${fn}.sql`), "utf8").matchAll(/fn_raise\('([A-Z_]+)'/g)]
    .map((m) => m[1]).filter((c) => !NOT_HERE.has(c) && !known.has(c) && !(`error.${c}` in shared)).map((c) => `${fn}: ${c}`));
  assert.deepEqual([...new Set(missing)], []);
  for (const c of known) assert.ok(`error.${c}` in own || `error.${c}` in shared, `${c} has words`);
});

// REMOVED SUPPLIER RULE (0259): the tables themselves refuse too. INVOICE_LOCKED is left out: no function ever changes an
// invoice's supplier, currency, rate or number, so only a direct write meets it.
test("every code a supplier or invoice table refuses with has its own words", () => {
  const dir = join(root, "sql/triggers");
  const guards = readdirSync(dir).map((f) => readFileSync(join(dir, f), "utf8"))
    .filter((s) => /ON (public\.)?(invoice|supplier|invoice_transaction|invoice_discount)\b/.test(s));
  const codes = new Set(guards.flatMap((s) => [...s.matchAll(/fn_raise\('([A-Z_]+)'/g)].map((m) => m[1])));
  assert.ok(codes.has("SUPPLIER_OWED") && codes.has("SUPPLIER_REMOVED"), "the guards are found");
  assert.deepEqual([...codes].filter((c) => c !== "INVOICE_LOCKED" && !known.has(c) && !(`error.${c}` in shared)), []);
});

test("a Remove refused for money owed says how much, only when the total points that way", () => {
  assert.match(src, /problem === "SUPPLIER_OWED" \? current\.due > 0 : problem === "SUPPLIER_OWES_US" \? current\.due < 0 : false/);
  assert.match(src, /const c = errorCode\(e\); setProblem\(c\); void refresh\(\);/);
  for (const l of ["en", "ar", "syr", "ku"]) {
    const words = JSON.parse(readFileSync(join(import.meta.dirname, "i18n", `${l}.json`), "utf8"));
    for (const k of ["SUPPLIER_OWED_amount", "SUPPLIER_OWES_US_amount"]) assert.match(words[`error.${k}`], /\{amount\}/, `${l} ${k}`);
  }
});

// an invoice's lines are corrected, returned or deleted here (owner, 2026-12-19: "everything related to the invoice from
// there"), so every code those stock functions, their fn_ helpers and the batch tables' own rules answer has words on this
// page too. Example: 3 cans returned from a line that holds 2 answered INSUFFICIENT_STOCK, which this page had no words for
test("every code an invoice line's stock functions and the batch tables answer has its own words", () => {
  const readSql = (f: string) => readFileSync(join(root, f), "utf8").replace(/^--.*$/gm, "");
  const raised = (fn: string, seen = new Set<string>()): string[] => {
    const file = [`sql/rpc/${fn}.sql`, `sql/triggers/${fn}.sql`].find((f) => { try { readFileSync(join(root, f)); return true; } catch { return false; } });
    if (seen.has(fn) || !file) return [];
    seen.add(fn);
    const s = readSql(file);
    return [...[...s.matchAll(/fn_raise\('([A-Z_]+)'/g)].map((m) => m[1]), ...[...s.matchAll(/public\.(fn_[a-z_]+)\(/g)].flatMap((m) => raised(m[1], seen))];
  };
  const dir = join(root, "sql/triggers");
  const rules = readdirSync(dir).filter((f) => {
    const s = readSql(`sql/triggers/${f}`);
    return ["product_finish", "product_finish_movement"].some((t) => new RegExp(`CREATE TRIGGER\\s[^;]*?\\bON public\\.${t}\\b`).test(s)
      || (/CREATE TRIGGER/.test(s) && [...s.matchAll(/ARRAY\[([^\]]*)\]/g)].some((a) => a[1].includes(`'${t}'`))));
  }).map((f) => f.replace(/\.sql$/, ""));
  assert.ok(rules.includes("fn_quantity_whole_piece"), "the batch tables' rules are found");
  // what the page calls for a line: correct, return, delete, and cancel a return
  for (const f of ["db.inventory.correct(", "db.inventory.loss(", "db.inventory.removeBatch(", "db.inventory.cancelMovement("]) assert.ok(src.includes(f), f);
  const notHere = new Set(["LOGIN_AGAIN",   // sends the person to the login (onLoginGone)
    "REQUEST_KEY_MISSING",                  // every return and cancel sends a key
    "HYBRID_READ_ONLY",                     // a hybrid business's cloud address is view only: the save buttons are the shared Button, disabled there
    "BATCH_LOCKED",                         // only correct_batch changes a line's quantity or total, and it opens that lock for itself
    "APPEND_ONLY",                          // nothing here changes or deletes a return: a cancel adds a reversal row
    "BILL_CLOSED",                          // a line here is never on a bill
    "BATCH_NEEDS_INVOICE"]);                // only a new batch with no invoice meets it; a line here is on its invoice (0371)
  const codes = new Set([...["correct_batch", "record_return_to_supplier", "delete_unused_batch", "cancel_movement"].flatMap((f) => raised(f)),
    ...rules.flatMap((r) => raised(r))]);
  assert.deepEqual([...codes].filter((c) => !notHere.has(c) && !known.has(c) && !(`error.${c}` in shared)), []);
});

// 2026-12-23: Pay, Receive, Due day, Discount and a line's windows saved on "the first invoice" when none was tapped, and
// the first one changed when the list was read again (after a failed save, or the network back) under the open window
test("a window of the invoice keeps that invoice picked, so a list read again never moves it to another one", () => {
  assert.match(src, /export const pinsInvoice = \(kind: string\) => kind !== "supplier" && kind !== "invoice";/,
    "every window but the supplier's own and a new invoice belongs to the invoice on screen");
  assert.match(src, /if \(pinsInvoice\(w\.kind\) && shownInvoice !== null\) setPickedInvoice\(shownInvoice\);/, "open() pins it");
  assert.match(src, /const shownInvoice = pickedInvoice \?\? shown\[0\]\?\.id \?\? null;/, "a picked invoice never depends on the list's rows");
});

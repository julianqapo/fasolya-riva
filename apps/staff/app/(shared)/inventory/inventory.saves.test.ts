// apps/staff/app/(shared)/inventory/inventory.saves.test.ts — what the Inventory page does around a save (2026-12-11, the
// review of its logic): every error the stock functions and the batch tables' rules can answer has its own words (CLEAR
// ERRORS), a window stays open while it saves, Close cancels a frozen try and a save that works unlocks the fields (FREEZE
// RULE), after "already saved" the window shows what is left now and forgets the number typed, no batch is made, corrected
// or deleted here (STOCK FROM AN INVOICE RULE), and a read again never drops the rows a scroll joined meanwhile. Reads the source, as
// inventory.keys.test.ts does: the hook needs React and the database; keepJoined itself is tried in table-pages.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { EVERY_PAGE } from "../../../../../shared/services/errors.ts";

const root = join(import.meta.dirname, "../../../../..");
const read = (f: string) => readFileSync(join(root, f), "utf8");
const logic = read("apps/staff/app/(shared)/inventory/inventory.logic.ts");
// what this page's errorKey knows: its own list and the codes any staff save can answer (EVERY_PAGE)
const known = [...JSON.parse(`[${/const KNOWN = \[([\s\S]*?)\];/.exec(logic)![1]}]`) as string[], ...EVERY_PAGE];

// the codes a function (sql/rpc) or table rule (sql/triggers) and every fn_ helper it calls can raise, followed down the calls
function raised(fn: string, seen = new Set<string>()): Set<string> {
  const codes = new Set<string>();
  const file = [`sql/rpc/${fn}.sql`, `sql/triggers/${fn}.sql`].find((f) => existsSync(join(root, f)));
  if (seen.has(fn) || !file) return codes;
  seen.add(fn);
  const src = read(file).replace(/^--.*$/gm, "");
  for (const m of src.matchAll(/fn_raise\('([A-Z_]+)'/g)) codes.add(m[1]);
  for (const m of src.matchAll(/public\.(fn_[a-z_]+)\(/g)) for (const c of raised(m[1], seen)) codes.add(c);
  return codes;
}

// the table rules (trigger functions, sql/triggers) attached to a table: CREATE TRIGGER … ON public.<table>, or one CREATE
// TRIGGER written for every table in a DO block's ARRAY['a', 'b'] (fn_quantity_whole_piece, fn_mirror_guard)
const rulesOn = (table: string) => readdirSync(join(root, "sql/triggers")).filter((f) => f.endsWith(".sql")).filter((f) => {
  const src = read(`sql/triggers/${f}`).replace(/^--.*$/gm, "");
  return [...src.matchAll(/CREATE TRIGGER\s[^;]*?\bON public\.([a-z_]+)\b/g)].some((m) => m[1] === table)
    || (/CREATE TRIGGER/.test(src) && [...src.matchAll(/ARRAY\[([^\]]*)\]/g)].some((a) => a[1].includes(`'${table}'`)));
}).map((f) => f.replace(/\.sql$/, ""));

// the functions the Inventory service calls (shared/services/supabase/inventory.ts): every quoted name in it that is a
// database function (sql/rpc), tables left out
const fns = new Set([...read("shared/services/supabase/inventory.ts").matchAll(/"([a-z_]+)"/g)].map((m) => m[1])
  .filter((f) => existsSync(join(root, `sql/rpc/${f}.sql`))));

test("every code the stock functions answer has its own words, never 'Something went wrong'", () => {
  for (const f of ["record_damage", "correct_batch", "delete_unused_batch", "cancel_movement", "list_stock", "read_costs"])
    assert.ok(fns.has(f), `the guard finds ${f}`);
  // LOGIN_AGAIN sends the person to the login (onLoginGone); REQUEST_KEY_MISSING cannot happen, every save sends a key
  const handledElsewhere = new Set(["LOGIN_AGAIN", "REQUEST_KEY_MISSING"]);
  for (const f of fns) for (const code of raised(f))
    if (!handledElsewhere.has(code)) assert.ok(known.includes(code), `${f} can answer ${code}: add it to KNOWN in inventory.logic.ts`);
});

// 2026-12-18: the functions' own codes were not enough. Every save of the Inventory service writes a batch (product_finish:
// Correct and Delete, used by the Supplier page) or a stock out (product_finish_movement: Stock out, Cancel), and those tables
// refuse rows by their own rules.
// Example: Pepsi cans (product.unit 'piece'), 1.5 taken out (product_finish_movement.quantity); the table's rule answered
// QUANTITY_WHOLE (fn_quantity_whole_piece, 0365) and the window said "Something went wrong"
test("every code the batch tables' own rules answer has its words too", () => {
  const rules = new Set(["product_finish", "product_finish_movement"].flatMap(rulesOn));
  for (const r of ["fn_quantity_whole_piece", "fn_product_finish_apply_movement", "fn_removed_supplier_stock_frozen"])
    assert.ok(rules.has(r), `the guard finds the rule ${r}`);
  const handledElsewhere = new Set(["LOGIN_AGAIN"]);
  // rules no Inventory save can meet, each with why
  const notHere = new Set([
    "HYBRID_READ_ONLY",   // a hybrid business's cloud address is view only: every save button here is the shared Button, disabled there (shared/ui/view-only.ts)
    "BATCH_LOCKED",       // only correct_batch changes a batch's quantity or total from here, and it opens that lock for itself (app.correct_batch)
    "APPEND_ONLY",        // nothing here changes or deletes a stock out row: a cancel adds a reversal row (cancel_movement)
    "BATCH_NEEDS_INVOICE", // only a new batch meets it, and nothing here makes one (STOCK FROM AN INVOICE RULE, 0371)
  ]);
  for (const r of rules) for (const code of raised(r))
    if (!handledElsewhere.has(code) && !notHere.has(code))
      assert.ok(known.includes(code), `the table rule ${r} can answer ${code}: add it to KNOWN in inventory.logic.ts`);
});

// FREEZE RULE (owner, 2026-12-16): Close forgets a frozen try and unlocks the fields, so the next window starts fresh; it
// still waits while a save runs, so its answer is never lost
test("a window cannot close while it saves, and Close cancels a frozen try", () => {
  assert.match(logic, /const close = useCallback\(\(\) => \{ if \(!busyRef\.current\) \{ keys\.current\.cancel\(\); setFrozen\(false\); setWin\(null\); \} \}, \[\]\);/);
});

// 2026-12-18: a save that works unlocks the fields. Why: a stock out timed out (frozen), Try again saved it and closed the
// window, but the page stayed frozen, so the next stock out on bread opened with every field greyed out
test("a save that works unlocks the fields", () => {
  const run = logic.slice(logic.indexOf("const run = useCallback("), logic.indexOf("} catch (e) {", logic.indexOf("const run = useCallback(")));
  assert.match(run, /if \(what\) keys\.current\.delete\(what\); setFrozen\(keys\.current\.frozen\(\)\);/);
});

test("the window shows the batch as the page has it now, and 'already saved' forgets the number typed", () => {
  assert.match(logic, /const winBatch = win && "batch" in win \? detail\?\.batches\.find\(\(b\) => b\.id === win\.batch\.id\) \?\? win\.batch : null;/);
  assert.match(read("apps/staff/app/(shared)/inventory/inventory.windows.tsx"), /const batch = useLast\(s\.winBatch\);/);
  assert.match(logic, /if \(c === "REQUEST_KEY_REUSED" && what\) \{ keys\.current\.delete\(what\); setForm\(\(f\) => \(\{ \.\.\.f, quantity: "" \}\)\); \}/);
});

// STOCK FROM AN INVOICE RULE (owner, 2026-12-19, 0371): every batch comes on a supplier's invoice, so Inventory makes none and
// corrects or deletes none; that is done on the invoice, on the Supplier page. Why: Inventory's Made batch put 10 kg "made here"
// on Basmati rice (product.is_prepared false, product_finish.id_invoice NULL), stock no invoice ever bought
test("Inventory makes no batch and corrects or deletes none: each is fixed on its invoice", () => {
  for (const call of ["produce", "correct", "removeBatch"]) assert.doesNotMatch(logic, new RegExp(`db\\.inventory\\.${call}\\(`), `no ${call} here`);
  assert.doesNotMatch(read("shared/services/supabase/inventory.ts"), /receive_stock|p_source/, "the service makes no batch here");
  const shown = ["sections", "windows"].map((f) => read(`apps/staff/app/(shared)/inventory/inventory.${f}.tsx`)).join("\n");
  for (const id of ["produce", "batch-correct", "batch-remove", "remove-confirm", "produce-save"]) assert.ok(!shown.includes(`data-help="${id}"`), id);
});

test("a quiet read again keeps the rows a scroll joined while it ran", () => {
  assert.match(logic, /setData\(\(d\) => \(quiet \? keepJoined\(page, d\?\.rows \?\? \[\], had\) : page\)\)/);
});

test("a product's batches and stock outs come 50 at a time: 50 more at the end of each, never past how many there are", () => {
  // the read again holds 50 more of that part; a product picked again starts at 50 (wantFor), and a failure says why
  assert.match(logic, /db\.inventory\.product\(id, wantFor\(id\)\)/);
  assert.match(logic, /if \(was\[part\] >= \(part === "batches" \? detail\.batchTotal : detail\.movementTotal\)\) return;/);
  assert.match(logic, /const failure = await reloadDetail\(\);/);
  const view = read("apps/staff/app/(shared)/inventory/inventory.sections.tsx");
  assert.match(view, /d\.batchTotal > DETAIL_PAGE && <PageEnd t=\{t\} language=\{language\} paging=\{s\.detailPaging\.batches\} \/>/);
  assert.match(view, /d\.movementTotal > DETAIL_PAGE && <PageEnd t=\{t\} language=\{language\} paging=\{s\.detailPaging\.outs\} \/>/);
  // the service never reads them all at once again
  assert.doesNotMatch(read("shared/services/supabase/inventory.ts").slice(read("shared/services/supabase/inventory.ts").indexOf("async product(")),
    /^[\s\S]*?allPages[\s\S]*?async setLowLimit\(/, "product() reads 50 at a time, never every row (allPages)");
});

// 2026-12-15: every window keeps the product it was opened for. Why: Made batch (gone since 0371) read the product picked at Save. Example:
// under In stock the cook opens it on Rice; another tablet sells the last rice, the list read again drops Rice and the page
// picks Flour, so Save put the new rice into Flour. The Low limit's save is held to the same.
test("a window keeps the product it was opened for: its name, its unit and the Low limit's save", () => {
  assert.match(logic, /setWin\(\{ \.\.\.w, product: current \}\);/, "the product is kept as the window opens");
  const save = logic.slice(logic.indexOf("const saveLimit"), logic.indexOf("}, [", logic.indexOf("const saveLimit")));
  assert.match(save, /const p = win\.product;/);
  assert.match(save, /db\.inventory\.setLowLimit\(p\.id, n\)/);
  assert.doesNotMatch(save, /\bcurrent\./, "never whoever is picked at Save");
  const windows = read("apps/staff/app/(shared)/inventory/inventory.windows.tsx");
  assert.doesNotMatch(windows, /s\.current\b/, "the heading and the unit are the window's own product too");
});

// FREEZE RULE only when no answer came (owner, 2026-12-18): a refusal leaves the fields open and the next tap gets a new key
// (RequestKeys.failed). Example: product_finish.item_left 2, 3 typed: "Not enough left" while the number stayed locked
// and Save sent 3 again; the only way out was Close.
test("a refusal leaves the fields open; only no answer locks them", () => {
  assert.match(logic, /else if \(what\) keys\.current\.failed\(what, c\); setFrozen\(keys\.current\.frozen\(\)\);/);
});

// sql/RULES.md (record_write_off): batches list live stock first (expired and soonest-expiring first, matching FEFO),
// so opening a product auto-selects the expired/oldest live batch rather than the newest fresh delivery, and the Stock out
// window identifies the exact batch it targets (invoice/source, date, expiry/expired warning, and quantity left).
test("batches load live expired/soonest-expiring first and Stock out shows which batch is targeted", () => {
  const svc = read("shared/services/supabase/inventory.ts");
  const productFn = svc.slice(svc.indexOf("async product("), svc.indexOf("async setLowLimit("));
  assert.match(productFn, /\.gt\("item_left", 0\)\s*\.order\("expiry_date", \{ ascending: true, nullsFirst: false \}\)/,
    "live batches load first, expired and soonest-expiring at the top");
  assert.match(productFn, /\.lte\("item_left", 0\)\s*\.order\("created_at", \{ ascending: false \}\)/,
    "depleted batches follow newest first");
  assert.match(logic, /w\.kind === "loss" && w\.batch\.isExpired \? "write_off" : "damaged"/,
    "Stock out defaults to Expired when opened on an already-expired batch");
  const windows = read("apps/staff/app/(shared)/inventory/inventory.windows.tsx");
  const lossModal = windows.slice(windows.indexOf('open={w?.kind === "loss"}'), windows.indexOf('open={w?.kind === "movement"}'));
  assert.match(lossModal, /batchLabel\(t, batch, language\)/, "Stock out shows the batch label (invoice/supplier or made here)");
  assert.match(lossModal, /shortDay\(batch\.createdAt, language\)/, "Stock out shows when the batch was received");
  assert.match(lossModal, /t\("expired_on"/, "Stock out highlights an expired batch");
  assert.match(lossModal, /t\("expires"/, "Stock out shows expiry date when present");
});

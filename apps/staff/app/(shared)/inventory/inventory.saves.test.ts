// apps/staff/app/(shared)/inventory/inventory.saves.test.ts — what the Inventory page does around a save (2026-12-11, the
// review of its logic): every error the stock functions can answer has its own words (CLEAR ERRORS), a window stays open
// while it saves, after "already saved" the window shows what is left now and forgets the number typed, Delete's lost
// reply is a delete, and a read again never drops the rows a scroll joined meanwhile. Reads the source, as
// inventory.keys.test.ts does: the hook needs React and the database; keepJoined itself is tried in table-pages.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";

const root = join(import.meta.dirname, "../../../../..");
const read = (f: string) => readFileSync(join(root, f), "utf8");
const logic = read("apps/staff/app/(shared)/inventory/inventory.logic.ts");
const known = JSON.parse(`[${/const KNOWN = \[([\s\S]*?)\];/.exec(logic)![1]}]`) as string[];

// the codes a function and every fn_ helper it calls can raise (sql/rpc), followed down the calls
function raised(fn: string, seen = new Set<string>()): Set<string> {
  const codes = new Set<string>();
  if (seen.has(fn) || !existsSync(join(root, `sql/rpc/${fn}.sql`))) return codes;
  seen.add(fn);
  const src = read(`sql/rpc/${fn}.sql`).replace(/^--.*$/gm, "");
  for (const m of src.matchAll(/fn_raise\('([A-Z_]+)'/g)) codes.add(m[1]);
  for (const m of src.matchAll(/public\.(fn_[a-z_]+)\(/g)) for (const c of raised(m[1], seen)) codes.add(c);
  return codes;
}

test("every code the stock functions answer has its own words, never 'Something went wrong'", () => {
  // the functions the Inventory service calls (shared/services/supabase/inventory.ts)
  const service = read("shared/services/supabase/inventory.ts");
  // every quoted name in it that is a database function (sql/rpc), tables left out
  const fns = new Set([...service.matchAll(/"([a-z_]+)"/g)].map((m) => m[1]).filter((f) => existsSync(join(root, `sql/rpc/${f}.sql`))));
  for (const f of ["record_damage", "correct_batch", "delete_unused_batch", "cancel_movement", "receive_stock", "list_stock", "read_costs"])
    assert.ok(fns.has(f), `the guard finds ${f}`);
  // LOGIN_AGAIN sends the person to the login (onLoginGone); REQUEST_KEY_MISSING cannot happen, every save sends a key.
  // BUSINESS_CLOSED and SYNC_LOCKDOWN come from every staff function (fn_block_on_lockdown) and no staff page has words for
  // them yet: a fix for every page at once, in shared words, not this page's (found 2026-12-11)
  const handledElsewhere = new Set(["LOGIN_AGAIN", "REQUEST_KEY_MISSING", "BUSINESS_CLOSED", "SYNC_LOCKDOWN"]);
  for (const f of fns) for (const code of raised(f))
    if (!handledElsewhere.has(code)) assert.ok(known.includes(code), `${f} can answer ${code}: add it to KNOWN in inventory.logic.ts`);
});

test("a window cannot close while it saves", () => {
  assert.match(logic, /const close = useCallback\(\(\) => \{ if \(!busy\) \{ keys\.current\.cancel\(\); setFrozen\(false\); setWin\(null\); \} \}, \[busy\]\);/);   // FREEZE RULE: Close cancels a frozen try
});

test("the window shows the batch as the page has it now, and 'already saved' forgets the number typed", () => {
  assert.match(logic, /const winBatch = win && "batch" in win \? detail\?\.batches\.find\(\(b\) => b\.id === win\.batch\.id\) \?\? win\.batch : null;/);
  assert.match(read("apps/staff/app/(shared)/inventory/inventory.windows.tsx"), /const batch = s\.winBatch;/);
  assert.match(logic, /if \(c === "REQUEST_KEY_REUSED" && what\) \{ keys\.current\.delete\(what\); setForm\(\(f\) => \(\{ \.\.\.f, quantity: "" \}\)\); \}/);
});

test("Delete whose batch is already gone says it is deleted", () => {
  assert.match(logic, /db\.inventory\.removeBatch\(b\.id\)\.catch\(\(e: unknown\) => \{ if \(errorCode\(e\) !== "NOT_FOUND"\) throw e; \}\), t\("toast\.removed"\)\)/);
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
    /^[\s\S]*?allPages[\s\S]*?async produce\(/, "product() reads 50 at a time, never every row (allPages)");
});

// 2026-12-15: every window keeps the product it was opened for. Why: Made batch alone read the product picked at Save. Example:
// under In stock the cook opens it on Rice; another tablet sells the last rice, the list read again drops Rice and the page
// picks Flour, so Save put the new rice into Flour.
test("a window keeps the product it was opened for: its name, its unit and Made batch's save", () => {
  assert.match(logic, /setWin\(\{ \.\.\.w, product: current \}\);/, "the product is kept as the window opens");
  const save = logic.slice(logic.indexOf("const saveProduce"), logic.indexOf("}, [", logic.indexOf("const saveProduce")));
  assert.match(save, /const p = win\.product;/);
  assert.match(save, /db\.inventory\.produce\(keyFor\(what\), p\.id,/);
  assert.doesNotMatch(save, /\bcurrent\./, "never whoever is picked at Save");
  const windows = read("apps/staff/app/(shared)/inventory/inventory.windows.tsx");
  assert.doesNotMatch(windows, /s\.current\b/, "the heading and the unit are the window's own product too");
});

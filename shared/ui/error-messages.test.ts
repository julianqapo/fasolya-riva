// shared/ui/error-messages.test.ts — CLEAR ERRORS (CLAUDE.md section 9): every error code the app can receive has a
// message of its own, in every language. Reads the code itself:
//   - the codes the services, cloud functions and the shop PC's server can answer: new DbError("X") in shared/services,
//     code: "X" in cloud/functions, appError("X"), code: "X", new CloudError("X") and new OrderError(n, "X") in shop-pc/server;
//   - the codes each page handles: the KNOWN list in its <page>.logic.ts, each shown as t("error.X").
// Fails when a page handles a code without words for it (page or shared i18n, all four languages), or when a code the
// services can answer is handled by no page and has no shared message (it would only ever show "Something went wrong").
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";
import { dirname } from "node:path";
import { LANGUAGES } from "./i18n.ts";
import { EVERY_PAGE } from "../services/errors.ts";

const words = (dir: string, lang: string): Record<string, string> => {
  try { return JSON.parse(readFileSync(`${dir}/i18n/${lang}.json`, "utf8")); } catch { return {}; }
};
const SHARED = Object.fromEntries(Object.keys(LANGUAGES).map((l) => [l, words("shared/ui", l)]));

const serviceCodes = new Set<string>();
for (const f of globSync("shared/services/**/*.ts").filter((f) => !f.endsWith(".test.ts")))
  for (const m of readFileSync(f, "utf8").matchAll(/new DbError\("([A-Z_]+)"/g)) serviceCodes.add(m[1]);
for (const f of globSync("cloud/functions/**/*.ts").filter((f) => !f.endsWith(".test.ts")))
  for (const m of readFileSync(f, "utf8").matchAll(/code: "([A-Z_]+)"/g)) serviceCodes.add(m[1]);
// the shop PC's server answers the staff app too: its own codes (appError("X", …), code: "X", new CloudError("X", …),
// new OrderError(status, "X", …))
for (const f of globSync("shop-pc/server/src/**/*.ts").filter((f) => !f.endsWith(".test.ts")))
  for (const m of readFileSync(f, "utf8").matchAll(/(?:appError\(|code: |new CloudError\(|new OrderError\(\d+, )"([A-Z_]+)"/g)) serviceCodes.add(m[1]);

const pages = globSync("apps/*/app/**/*.logic.ts").map((f) => {
  const known = readFileSync(f, "utf8").match(/const KNOWN = \[([^\]]*)\]/);
  return { file: f, dir: dirname(f), codes: known ? [...known[1].matchAll(/"([A-Z_]+)"/g)].map((m) => m[1]) : [] };
});

test("the codes are found", () => {
  assert.ok(serviceCodes.has("WRONG_CODE") && serviceCodes.has("LOGIN_UNAVAILABLE") && serviceCodes.has("CLOUD_ONLY"));
  assert.ok(pages.some((p) => p.codes.includes("EMAIL_LIMIT")));
});

for (const p of pages.filter((x) => x.codes.length)) {
  test(`${p.dir}: every error it handles has its words in every language`, () => {
    for (const lang of Object.keys(LANGUAGES)) {
      // a customer or admin page also speaks with its app's own words (apps/<app>/app/i18n, added by withFrame or withApp)
      const own = p.dir.match(/^apps\/(customer|admin)\//)?.[1];
      const page = { ...(own ? words(`apps/${own}/app`, lang) : {}), ...words(p.dir, lang) };
      for (const code of p.codes)
        assert.ok(`error.${code}` in page || `error.${code}` in SHARED[lang], `${p.file}: "error.${code}" has no ${lang} text`);
    }
  });
}

// any staff page can be open on the shop PC's address when its database restarts: "Something went wrong" would say nothing
// (DATABASE_AWAY), or only busy (DATABASE_BUSY), when the PC itself has no internet (CLOUD_UNREACHABLE, a business on the cloud) or its emergency door closed
test("every staff page that explains a lost connection explains a shop PC that cannot answer", () => {
  const files = globSync("apps/staff/app/**/*.{ts,tsx}").map((f) => [f, readFileSync(f, "utf8").match(/const KNOWN = \[([^\]]*)\]/)?.[1] ?? ""]);
  assert.ok(files.filter(([, k]) => k.includes('"OFFLINE"')).length >= 15, "the pages are found");
  for (const code of ["DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"])
    assert.deepEqual(files.filter(([, k]) => k.includes('"OFFLINE"') && !k.includes(`"${code}"`)).map(([f]) => f), [], code);
});

// any staff save can be refused by fn_block_on_lockdown, the first step of every write: a closed business (BUSINESS_CLOSED)
// or a shop PC locked for its move to the cloud (SYNC_LOCKDOWN). Every staff page's errorKey knows them (EVERY_PAGE), with
// shared words. Example: business.closed_at set while a kitchen tablet was open; its Save said "Something went wrong"
test("every staff page knows the codes any staff save can answer, with shared words", () => {
  const raised = readFileSync("sql/rpc/fn_block_on_lockdown.sql", "utf8").replace(/--.*$/gm, "");
  for (const code of EVERY_PAGE) assert.match(raised, new RegExp(`fn_raise\\('${code}'`), `fn_block_on_lockdown still answers ${code}`);
  const maps = globSync("apps/staff/app/**/*.logic.ts").filter((f) => readFileSync(f, "utf8").includes("export const errorKey"));
  assert.ok(maps.length >= 20, "the staff pages are found");
  for (const f of maps) assert.match(readFileSync(f, "utf8"), /export const errorKey = \(code: string\) => \(KNOWN\.includes\(code\) \|\| EVERY_PAGE\.includes\(code\)/, `${f}: errorKey knows EVERY_PAGE`);
  for (const lang of Object.keys(LANGUAGES)) for (const code of EVERY_PAGE)
    assert.ok(`error.${code}` in SHARED[lang], `"error.${code}" has no shared ${lang} text`);
});

test("every code the services and cloud functions answer has a message somewhere", () => {
  const handled = new Set(pages.flatMap((p) => p.codes));
  const missing = [...serviceCodes].filter((c) => c !== "UNKNOWN" && !handled.has(c) && !(`error.${c}` in SHARED.en));
  assert.deepEqual(missing, [], `no page handles and no shared message explains: ${missing.join(", ")}`);
});

// the codes a page's database functions raise (fn_raise('X') in sql/rpc) reach that page as they are: one missing from its
// KNOWN list shows "Something went wrong". Before: send_order's COST_MISSING (a dish with no kitchen cost) was on no list, and
// the Bill's Send did nothing at all (2026-12-07). Each page with the functions it calls that put dishes on a bill.
// A name with "trigger:" is a trigger function (sql/triggers) the page's money rows pass through. Since 2026-12-10 the money
// pages too: an empty dollar drawer (INSUFFICIENT_FUNDS) showed "Something went wrong" on the Bill page, and a cash payment
// with change in dollars fixed to card (CHANGE_NEEDS_CASH) did on Corrections.
const RAISES = (fn: string) => [...readFileSync(fn.startsWith("trigger:") ? `sql/triggers/${fn.slice(8)}.sql` : `sql/rpc/${fn}.sql`, "utf8")
  .matchAll(/fn_raise\(\s*'([A-Z_]+)'/g)].map((m) => m[1]);
// the money rows' drawer, tips and change checks: every page that saves or cancels money meets them
const MONEY_TRIGGERS = ["trigger:fn_business_summary_no_negative_balance", "trigger:fn_business_summary_no_negative_tips",
  "trigger:fn_reservation_transaction_change_cash"];
// stock going back on a removed product (REMOVED PRODUCT RULE, 0346): every page that cancels or brings back an item meets it
const STOCK_TRIGGER = "trigger:fn_product_apply_item_left";
for (const [page, fns] of [
  ["apps/staff/app/(restaurant)/bill/bill.logic.ts", ["send_order", "fn_place_order_line", "record_payment", "fn_take_payment", "close_bill",
    "fn_close_debt", "fn_close_debts", "fn_refund_money", "cancel_transaction", "cancel_order_line", STOCK_TRIGGER, ...MONEY_TRIGGERS]],
  ["apps/staff/app/(shared)/corrections/corrections.logic.ts", ["correct_transaction", "refund_bill", "return_items", "fn_money_back",
    "fn_refund_money", STOCK_TRIGGER, ...MONEY_TRIGGERS]],
  ["apps/staff/app/(shared)/inventory/inventory.logic.ts", ["cancel_movement", "correct_batch", STOCK_TRIGGER]],
  ["apps/staff/app/(shared)/menu/menu.logic.ts", ["update_product", "trigger:fn_product_removed_has_no_stock"]],
  ["apps/staff/app/(shared)/online-orders/online-orders.logic.ts", ["approve_online_order_cloud", "fn_place_order_line", "cancel_online_order", STOCK_TRIGGER]],
] as const) {
  test(`${page}: every code ${fns.join(", ")} can raise has its words`, () => {
    const known = pages.find((p) => p.file === page)!.codes;
    const missing = [...new Set(fns.flatMap(RAISES))].filter((c) => !known.includes(c));
    assert.ok(fns.flatMap(RAISES).length > 3, "the codes are found");
    assert.deepEqual(missing, [], `${page} shows "Something went wrong" for: ${missing.join(", ")}`);
  });
}

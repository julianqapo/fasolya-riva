// shared/ui/error-messages.test.ts — CLEAR ERRORS (CLAUDE.md section 9): every error code the app can receive has a
// message of its own, in every language. Reads the code itself:
//   - the codes the services, cloud functions and the shop PC's server can answer: new DbError("X") in shared/services,
//     code: "X" in cloud/functions, appError("X"), code: "X", new CloudError("X") and new OrderError(n, "X") in shop-pc/server;
//   - the codes each page handles: the KNOWN list in its <page>.logic.ts, each shown as t("error.X").
// Fails when a page handles a code without words for it (page or shared i18n, all four languages), or when a code the
// services can answer is handled by no page and has no shared message (it would only ever show "Something went wrong").
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, globSync, readFileSync } from "node:fs";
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

const pages = globSync("apps/*/app/**/*.{ts,tsx}")
  .filter((f) => !f.endsWith(".test.ts") && !f.endsWith(".test.tsx"))
  .map((f) => {
    const known = readFileSync(f, "utf8").match(/const KNOWN = \[([^\]]*)\]/);
    return { file: f, dir: dirname(f), codes: known ? [...known[1].matchAll(/"([A-Z_]+)"/g)].map((m) => m[1]) : [] };
  });

test("the codes are found", () => {
  assert.ok(serviceCodes.has("WRONG_CODE") && serviceCodes.has("LOGIN_UNAVAILABLE") && serviceCodes.has("CLOUD_ONLY"));
  assert.ok(pages.some((p) => p.codes.includes("EMAIL_LIMIT")));
});

for (const p of pages.filter((x) => x.codes.length)) {
  test(`${p.file}: every error it handles has its words in every language`, () => {
    for (const lang of Object.keys(LANGUAGES)) {
      // a customer or admin page also speaks with its app's own words (apps/<app>/app/i18n, added by withFrame or withApp)
      const own = p.dir.match(/^apps\/(customer|admin)(?:\/|$)/)?.[1];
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

// any staff save can be refused by fn_block_on_lockdown (the first step of every write: BUSINESS_CLOSED, SYNC_LOCKDOWN,
// SERVER_REPLACED) or fn_mirror_guard (writing on the cloud copy of a hybrid business: HYBRID_READ_ONLY). Every staff page's
// errorKey knows all four (EVERY_PAGE), with shared words.
test("every staff page knows the codes any staff save can answer, with shared words", () => {
  const raised = (readFileSync("sql/rpc/fn_block_on_lockdown.sql", "utf8") + "\n"
    + readFileSync("sql/triggers/fn_mirror_guard.sql", "utf8")).replace(/--.*$/gm, "");
  for (const code of EVERY_PAGE) assert.match(raised, new RegExp(`fn_raise\\('${code}'`), `fn_block_on_lockdown/fn_mirror_guard still answers ${code}`);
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

// the codes a page's database functions (and every fn_ helper they call) raise (fn_raise('X') in sql/rpc and sql/triggers)
// reach that page as they are: one missing from its KNOWN list shows "Something went wrong". Before: send_order's COST_MISSING
// (a dish with no kitchen cost) was on no list, and the Bill's Send did nothing at all (2026-12-07). Following helper calls
// recursively also prevents indirect helper codes (e.g. fn_take_payment's BILL_CHANGED or fn_place_order_line's QUANTITY_WHOLE)
// from slipping through.
function raises(fn: string, seen = new Set<string>()): string[] {
  const key = fn.startsWith("trigger:") ? `sql/triggers/${fn.slice(8)}.sql` : `sql/rpc/${fn}.sql`;
  if (seen.has(key)) return [];
  const file = existsSync(key) ? key : [`sql/rpc/${fn}.sql`, `sql/triggers/${fn}.sql`].find((p) => existsSync(p));
  if (!file) throw new Error(`missing SQL file for ${fn}`);
  seen.add(key);
  const src = readFileSync(file, "utf8").replace(/--.*$/gm, "");
  const out = [...src.matchAll(/fn_raise\(\s*'([A-Z_]+)'/g)].map((m) => m[1]);
  for (const m of src.matchAll(/public\.([a-z_]+)\(/g)) {
    if (existsSync(`sql/rpc/${m[1]}.sql`)) out.push(...raises(m[1], seen));
  }
  return out;
}
// the money rows' drawer, tips and change checks: every page that saves or cancels money meets them
const MONEY_TRIGGERS = ["trigger:fn_business_summary_no_negative_balance", "trigger:fn_business_summary_no_negative_tips",
  "trigger:fn_reservation_transaction_change_cash"];
// stock going back on a removed product (REMOVED PRODUCT RULE, 0346): every page that cancels or brings back an item meets it
const STOCK_TRIGGER = "trigger:fn_product_apply_item_left";
const STAFF_ELSEWHERE = new Set(["LOGIN_AGAIN", "REQUEST_KEY_MISSING", ...EVERY_PAGE]);
// Customer & Admin pages call cloud-only RPCs: fn_block_on_lockdown's SERVER_REPLACED and SYNC_LOCKDOWN only run when
// app.origin = 'local' (on a shop PC), never on cloud.
const CLIENT_ELSEWHERE = new Set(["REQUEST_KEY_MISSING", "SERVER_REPLACED", "SYNC_LOCKDOWN"]);

const CHECKS: readonly [string, readonly string[], readonly string[]][] = [
  ["apps/staff/app/(restaurant)/bill/bill.logic.ts", ["send_order", "fn_place_order_line", "record_payment", "fn_take_payment", "close_bill",
    "fn_close_debt", "fn_close_debts", "fn_refund_money", "cancel_transaction", "cancel_order_line", "move_bill", "ask_debt", "remove_debt_request",
    "print_bill_again", STOCK_TRIGGER, ...MONEY_TRIGGERS], []],
  ["apps/staff/app/(shared)/corrections/corrections.logic.ts", ["correct_transaction", "refund_bill", "return_items", "fn_money_back",
    "fn_refund_money", STOCK_TRIGGER, ...MONEY_TRIGGERS], []],
  ["apps/staff/app/(shared)/inventory/inventory.logic.ts", ["cancel_movement", "correct_batch", STOCK_TRIGGER], []],
  ["apps/staff/app/(shared)/menu/menu.logic.ts", ["create_product", "update_product", "create_menu", "add_product_image", "delete_product_image",
    "trigger:fn_product_removed_has_no_stock"], []],
  ["apps/staff/app/(shared)/online-orders/online-orders.logic.ts", ["approve_online_order_cloud", "approve_online_order", "fn_place_order_line",
    "cancel_online_order", STOCK_TRIGGER], []],
  // bookings only takes deposits (cash IN via record_payment -> CHANGE_NEEDS_CASH); refunds happen on Bill, never tips
  ["apps/staff/app/(restaurant)/bookings/bookings.logic.ts", ["create_booking", "update_booking", "cancel_booking", "mark_booking_arrived",
    "open_booking_bill", "trigger:fn_reservation_transaction_change_cash"], []],
  // debt payments and write-offs never touch tips
  ["apps/staff/app/(shared)/customers/customers.logic.ts", ["find_or_create_business_customer", "update_business_customer",
    "record_debt_payment", "write_off_debt", "trigger:fn_business_summary_no_negative_balance", "trigger:fn_reservation_transaction_change_cash"], []],
  // expenses and cash in/out never touch reservation_transaction (change_cash trigger)
  ["apps/staff/app/(shared)/expenses/expenses.logic.ts", ["record_expenditure", "cancel_expenditure", "record_add_take_money",
    "cancel_add_take_money", "create_expenditure_type", "update_expenditure_type", "trigger:fn_business_summary_no_negative_balance",
    "trigger:fn_business_summary_no_negative_tips"], []],
  ["apps/staff/app/(shared)/staff/staff.logic.ts", ["add_staff", "update_staff", "set_staff_permission"], []],
  ["apps/staff/app/(shared)/suppliers/supplier/supplier.logic.ts", ["create_invoice_with_stock", "receive_stock_lines",
    "record_invoice_payment", "cancel_invoice_transaction", "set_invoice_due_date", "update_supplier", "correct_batch",
    "delete_unused_batch", "record_return_to_supplier", "cancel_movement", STOCK_TRIGGER, "trigger:fn_business_summary_no_negative_balance"], []],
  // checkout_order handles REQUEST_KEY_REUSED directly (returns "already")
  ["apps/customer/app/order.logic.ts", ["checkout_order"], ["REQUEST_KEY_REUSED"]],
  ["apps/customer/app/[slug]/(restaurant)/table/table.logic.ts", ["create_gift_wish", "gift_wish", "leave_table", "ask_for_bill", "answer_chat"], []],
  // alerts.logic.ts maps NAME_REQUIRED directly to "alert.ask_name_required" in alertErrorKey
  ["apps/customer/app/alerts.logic.ts", ["answer_debt_request", "answer_debt", "answer_chat"], ["NAME_REQUIRED"]],
  ["apps/customer/app/account/account.logic.ts", ["delete_customer_account", "start_debt_payment", "set_my_customer_email",
    "set_my_customer_language", "unblock_customer"], []],
  ["apps/customer/app/orders/orders.logic.ts", ["cancel_pending_order"], []],
  ["apps/customer/app/[slug]/join/[id]/[token]/[token].logic.ts", ["join_reservation"], []],
  ["apps/admin/app/businesses/businesses.logic.ts", ["admin_add_month", "admin_reverse_month", "admin_business_detail", "admin_list_businesses"], []],
  ["apps/admin/app/settings/settings.logic.ts", ["admin_add_admin", "admin_disable_admin", "admin_delete_admin",
    "admin_add_alert_email", "admin_remove_alert_email", "admin_record_backup"], []],
  ["apps/staff/app/(restaurant)/floor/floor.logic.ts", ["create_place", "update_place", "open_bill", "move_bill", "set_bill_request"], []],
  ["apps/staff/app/(restaurant)/kitchen/kitchen.logic.ts", ["set_line_done"], []],
  ["apps/staff/app/(shared)/printers/printers.logic.ts", ["list_printers", "set_printer", "remove_printer", "set_menu_printer",
    "remove_menu_printer", "set_print_cancelled", "list_print_problems"], []],
  // set_owner_pos_login passes p_is_active = true, p_is_deleted = false to update_staff, so ADMIN_LOCKED is unreachable there
  ["apps/staff/app/(shared)/settings/settings.logic.ts", ["list_currencies", "add_currency", "update_currency", "delete_currency",
    "set_exchange_rate", "set_business_location", "set_search_listing", "set_payment_gateway_enabled", "set_owner_pos_login",
    "request_owner_pos_password", "close_business", "get_local_server_status", "approve_local_server", "reject_local_server",
    "disconnect_local_server", "request_mode_switch", "cancel_move_to_cloud", "go_back_to_cloud",
    "trigger:fn_currency_lock_fields", "trigger:fn_currency_guard_deactivate", "trigger:fn_currency_guard_delete"], ["ADMIN_LOCKED"]],
  ["apps/staff/app/(shared)/suppliers/suppliers.logic.ts", ["create_supplier", "list_suppliers"], []],
  ["apps/staff/app/(shared)/reports/reports.logic.ts", ["report_period_sales", "read_owed", "list_month_ends"], []],
  ["apps/staff/app/(shared)/insights/insights.logic.ts", ["insight_forecast", "insight_waste", "insight_profit", "insight_busy_hours",
    "insight_shopping_list", "insight_suppliers"], []],
  ["apps/staff/app/(shared)/logs/logs.logic.ts", ["list_logs"], []],
  ["apps/staff/app/(shared)/history/history.logic.ts", ["list_bill_history", "list_bill_guests"], []],
  ["apps/customer/app/places/places.logic.ts", ["search_businesses", "add_favourite_business", "remove_favourite_business"], []],
  // read-only admin pages pass p_change = false to fn_admin_login, so ADMIN_CODE_NEEDED is never raised there
  ["apps/admin/app/alerts/alerts.logic.ts", ["admin_list_alerts", "admin_mark_alerts_seen"], ["ADMIN_CODE_NEEDED"]],
  ["apps/admin/app/errors/errors.logic.ts", ["admin_list_errors"], ["ADMIN_CODE_NEEDED"]],
  ["apps/admin/app/shop-pcs/shop-pcs.logic.ts", ["admin_list_shop_pcs"], ["ADMIN_CODE_NEEDED"]],
  ["apps/admin/app/overview/overview.logic.ts", ["admin_business_counts"], ["ADMIN_CODE_NEEDED"]],
];

for (const [page, fns, skip] of CHECKS) {
  test(`${page}: every code ${fns.join(", ")} can raise has its words`, () => {
    const known = pages.find((p) => p.file === page)!.codes;
    const ignore = page.startsWith("apps/staff/") ? STAFF_ELSEWHERE : CLIENT_ELSEWHERE;
    const skipped = new Set(skip);
    const raised = [...new Set(fns.flatMap((fn) => raises(fn)))];
    const missing = raised.filter((c) => !known.includes(c) && !ignore.has(c) && !skipped.has(c));
    assert.ok(raised.length > 0, "the codes are found");
    assert.deepEqual(missing, [], `${page} shows "Something went wrong" for: ${missing.join(", ")}`);
  });
}

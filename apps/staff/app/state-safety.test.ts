// apps/staff/app/state-safety.test.ts — regression guards for Staff stale/stalled UI state, race conditions, and
// modal-close-while-busy safety across Staff logic hooks and overlays.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (p: string) => readFileSync(join(import.meta.dirname, p), "utf8");

test("every Staff modal close handler guards against closing while busy", () => {
  const checks: [string, RegExp][] = [
    ["(restaurant)/bill/bill.logic.ts", /const close = useCallback\(\(\) => \{ if \(busyRef\.current\) return;/],
    ["(restaurant)/bill/bill.logic.ts", /const done = useCallback\(\(\) => \{ if \(busyRef\.current\) return;/],
    ["(restaurant)/bookings/bookings.logic.ts", /const close = useCallback\(\(\) => \{ if \(busyRef\.current\) return;/],
    ["(restaurant)/floor/floor.logic.ts", /closeTable: \(\) => \{ if \(busyRef\.current\) return;/],
    ["(restaurant)/floor/floor.logic.ts", /closeMove: \(\) => \{ if \(!busyRef\.current\) setMove\(null\); \}/],
    ["(shared)/corrections/corrections.logic.ts", /const close = useCallback\(\(\) => \{ if \(busyRef\.current\) return;/],
    ["(shared)/customers/customers.logic.ts", /const close = useCallback\(\(\) => \{ if \(busyRef\.current\) return;/],
    ["(shared)/expenses/expenses.logic.ts", /const close = useCallback\(\(\) => \{ if \(busyRef\.current\) return;/],
    ["(shared)/inventory/inventory.logic.ts", /const close = useCallback\(\(\) => \{ if \(!busyRef\.current\)/],
    ["(shared)/menu/menu.logic.ts", /const closeProduct = useCallback\(\(\) => \{ if \(busyRef\.current\) return;/],
    ["(shared)/menu/menu.photos.ts", /closeAdd: \(\) => \{ if \(!busyRef\.current\)/],
    ["(shared)/online-orders/online-orders.logic.ts", /const closeReject = useCallback\(\(\) => \{ if \(!busyRef\.current\)/],
    ["(shared)/online-orders/online-orders.approved.ts", /closeCancel: \(\) => \{ if \(!busyRef\.current\) \{ keys\.current\.cancel\(\); setFrozen\(false\); setCancelling\(null\); \} \}/],
    ["(shared)/printers/printers.logic.ts", /closeName: \(\) => \{ if \(!busyRef\.current\) setNaming\(null\); \}/],
    ["(shared)/settings/settings.logic.ts", /const close = useCallback\(\(\) => \{ if \(!busyRef\.current\) \{ locateSeq\.current\+\+; setWin\(null\); \} \}, \[\]\);/],
    ["(shared)/staff/staff.logic.ts", /const close = useCallback\(\(\) => \{ if \(!busyRef\.current\) finishClose\(\); \}/],
    ["(shared)/suppliers/suppliers.logic.ts", /const close = useCallback\(\(\) => \{ if \(busyRef\.current\) return;/],
    ["(shared)/suppliers/supplier/supplier.logic.ts", /const close = useCallback\(\(\) => \{ if \(busyRef\.current\) return;/],
  ];
  for (const [file, pattern] of checks) {
    assert.match(read(file), pattern, `${file}: modal close must guard against busy`);
  }
});

test("quiet reloads never swallow errors when no data is on screen yet", () => {
  const files = [
    "(restaurant)/bill/bill.logic.ts",
    "(restaurant)/floor/floor.logic.ts",
    "(restaurant)/bookings/bookings.logic.ts",
    "(restaurant)/kitchen/kitchen.logic.ts",
    "(restaurant)/dashboard/dashboard.logic.ts",
    "(shared)/customers/customers.logic.ts",
    "(shared)/expenses/expenses.logic.ts",
    "(shared)/insights/insights.logic.ts",
    "(shared)/inventory/inventory.logic.ts",
    "(shared)/menu/menu.logic.ts",
    "(shared)/online-orders/online-orders.logic.ts",
    "(shared)/online-orders/online-orders.approved.ts",
    "(shared)/printers/printers.logic.ts",
    "(shared)/reports/reports.logic.ts",
    "(shared)/settings/settings.logic.ts",
    "(shared)/staff/staff.logic.ts",
    "(shared)/suppliers/suppliers.logic.ts",
    "(shared)/suppliers/supplier/supplier.logic.ts",
  ];
  for (const file of files) {
    assert.match(read(file), /!quiet \|\| !has|!quiet \|\| loadedTab\.current !== tab/,
      `${file}: quiet load error must still surface when no data is loaded yet`);
  }
});

test("specific Staff race fixes remain intact", () => {
  // Floor skips redundant reloadDetail when detailFor just changed
  assert.match(read("(restaurant)/floor/floor.logic.ts"), /prevDetailFor\.current !== detailFor/);
  // Bookings holds load in a ref so Realtime subscription does not churn on pagination/sort/day switches
  assert.match(read("(restaurant)/bookings/bookings.logic.ts"), /db\.bookings\.watch\(\(\) => \{ void loadRef\.current\(true\); \}\), \[db\]\)/);
  // Menu photos pins idProduct in adding state
  assert.match(read("(shared)/menu/menu.photos.ts"), /adding\.idProduct/);
  // Settings keeps typed password/secret on failed save and refreshes session on switchPc/closeBusiness
  const settings = read("(shared)/settings/settings.logic.ts");
  assert.match(settings, /if \(await runBiz\(\(\) => db\.settings\.setPosLogin/);
  assert.match(settings, /if \(await runBiz\(\(\) => db\.settings\.savePaymentGateway/);
  assert.match(settings, /if \(await runBiz\(\(\) => db\.shopPc\.switchToShopPc\(\), t\("toast\.pc_switch"\)\)\) void readSession\(\);/);
  assert.match(settings, /if \(await run((?!Biz)[\s\S]*?)db\.settings\.closeBusiness\(\)[\s\S]*?void readSession\(\)/);
  // History QR scan keeps scanned bill picked across load()
  assert.match(read("(shared)/history/history.logic.ts"), /setPicked\(bill\)/);
  // Online orders Approved tab watches approved orders and reloads on return
  assert.match(read("(shared)/online-orders/online-orders.approved.ts"), /db\.onlineOrders\.watchApproved\(\(\) => \{ void loadRef\.current\(true\); \}\)/);
  assert.match(read("(shared)/online-orders/online-orders.logic.ts"), /if \(view === "approved"\) approvedPart\.reload\(\)/);
  // Shop PC move wraps localStorage, resets told on new move, and sits inside SessionProvider (uses useSession)
  assert.match(read("shop-pc-move.tsx"), /localStorage\.removeItem\(EMERGENCY_LINK\)/);
  assert.match(read("providers.tsx"), /<SessionProvider>[\s\S]*<MoveScreen \/>[\s\S]*<\/SessionProvider>/);
  // Shop PC unsent uses usePathname and resets on session change
  assert.match(read("shop-pc-unsent.tsx"), /usePathname\(\)/);
  // Shop PC settings skips cloud-only tables (business_location, business_search_listing) and status() fails locally with CLOUD_ONLY
  const settingsSvc = readFileSync(join(import.meta.dirname, "../../../shared/services/supabase/settings.ts"), "utf8");
  assert.match(settingsSvc, /functions \? optional\(rows<[^>]+>\(client\.from\("business_location"\)/);
  assert.match(settingsSvc, /functions \? optional\(rows<[^>]+>\(client\.from\("business_search_listing"\)/);
  const shopPcSvc = readFileSync(join(import.meta.dirname, "../../../shared/services/supabase/shop-pc.ts"), "utf8");
  assert.match(shopPcSvc, /async status\(\)\s*\{[\s\S]*?if \(shopPc\) throw new DbError\("CLOUD_ONLY"\);/);
});

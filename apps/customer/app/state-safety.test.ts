// apps/customer/app/state-safety.test.ts — unit & regression tests for Customer stale/stalled state, cross-account
// storage cleanup, root push sync, and wake-refresh safety.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { clearOrderStorage } from "./order.storage.ts";

const read = (p: string) => readFileSync(join(import.meta.dirname, p), "utf8");

test("clearOrderStorage wipes per-account baskets, notes, order kind and request keys while leaving unrelated entries", () => {
  const data = new Map<string, string>([
    ["fasolya:basket:riva", '{"1":2}'],
    ["fasolya:notes:riva", '{"1":"no onion"}'],
    ["fasolya:kind:riva", "delivery"],
    ["fasolya:order-key:riva", "uuid-1"],
    ["fasolya:menu-view:riva", "cards"],
    ["other", "keep"],
  ]);
  const store = {
    get length() { return data.size; },
    key: (i: number) => [...data.keys()][i] ?? null,
    removeItem: (k: string) => { data.delete(k); },
  };
  clearOrderStorage(store);
  assert.deepEqual([...data.keys()], ["fasolya:menu-view:riva", "other"]);
});

test("Customer signOut and deleteAccount clear cross-account order storage and root providers sync push", () => {
  assert.match(read("session.tsx"), /signOut: async \(\) => \{ clearOrderStorage\(\);/);
  assert.match(read("account/account.logic.ts"), /await account\.deleteAccount\(\); clearOrderStorage\(\);/);
  assert.match(read("session.tsx"), /if \(!p\) \{ seen\.current = null; return; \}/);
  assert.match(read("providers.tsx"), /<CustomerPushSync \/>/);
});

test("Customer passkey check propagates network errors instead of dropping a valid Face ID signup", () => {
  const svc = readFileSync(join(import.meta.dirname, "../../../shared/services/supabase/customer.ts"), "utf8");
  assert.match(svc, /async hasPasskey\(\) \{ try \{ return \(await listPasskeys\(client\)\)\.length > 0; \} catch \(e\) \{ throw gone\(e\); \} \}/);
  assert.match(read("login/login.logic.ts"), /auth\.hasPasskey\(\)\.then\([\s\S]*?\(err\) => \{ if \(live\) setError/);
});

test("Customer table, account, orders, alerts and scan guards remain intact", () => {
  const table = read("[slug]/(restaurant)/table/table.logic.ts");
  assert.match(table, /table\.watch\(id, \(\) => \{ void loadMessagesRef\.current\(\);/);
  assert.match(table, /closeWin: \(\) => \{ if \(!sending\.current\)/);
  assert.match(table, /\}, \[id, bill, pay, table, language, load\]\);/);
  assert.match(read("[slug]/(restaurant)/table/table.sections.tsx"), /if \(!s\.giftReady\) return s\.error \? <Failure/);
  const account = read("account/account.logic.ts");
  assert.match(account, /const paying = payingId !== null \? debts\.find\(/);
  assert.match(account, /close: \(\) => \{ if \(!sending\.current\)/);
  assert.match(account, /alertsChanged\(\);/);
  assert.match(read("now.logic.ts"), /place\.seat\(\)\.catch\(\(\) => undefined\)/);
  assert.match(read("frame.tsx"), /await detector\.detect\(video\.current\)\.catch\(\(\) => \[\]\);\s*if \(!live\) return;/);
});

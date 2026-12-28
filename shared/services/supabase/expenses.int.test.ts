// shared/services/supabase/expenses.int.test.ts — the Expenses service on real rows (NO DUMMY DATA RULE): Riva's owner puts
// cash in the drawer on the development shop PC database, pays an expense from it, pays one by transfer, hands out tips,
// and cancels what they did, as the owner would at the end of the day; the drawer's real balance answers. Every check is
// against the balance before the step, never a number assumed. Each run adds its own kind of expense and removes it.
// All of it in XEX, a currency only this test uses (not an ISO code; 1 XEX = 1 IQD, so this month's total in the base moves by
// the same amounts), turned on for the run and off again once it holds nothing. Why not the base: the other test files run
// at the same time and take Riva's cash payments into her IQD drawer, so an exact check of it failed (876,800 expected,
// 902,800 found).
// Skipped without the development database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabaseExpenses } from "./expenses.ts";
import { supabaseSettings } from "./settings.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import type { ExpensesDb, ExpenseInput } from "../expenses.ts";
import type { SettingsDb } from "../settings.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
let dev: DevServer, owner: ExpensesDb, waiter: ExpensesDb, adam: ExpensesDb, settings: SettingsDb, xex = 0, kind = 0;
const kindName = `Gas ${Date.now()}`;
const drawer = async () => (await owner.load()).drawer.find((d) => d.currency.id === xex)!;
const allCurrencies = async () => (await settings.page({ sort: "code", descending: false, offset: 0 })).rows;
/** XEX on or off, as the owner sets it in Settings (0250: off only once it holds nothing). */
const turn = async (isActive: boolean) => {
  const c = (await allCurrencies()).find((x) => x.code === "XEX")!;
  if (c.isActive !== isActive) await settings.updateCurrency(c, { code: c.code, symbol: c.symbol, isActive });
  return c.id;
};

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  owner = supabaseExpenses(await dev.owner(1), () => {});
  waiter = supabaseExpenses(await dev.waiter("riva"), () => {});
  adam = supabaseExpenses(await dev.owner(2), () => {});
  settings = supabaseSettings(await dev.owner(1), () => {});
  if (!(await allCurrencies()).some((x) => x.code === "XEX")) await settings.addCurrency("XEX", "¤");
  xex = await turn(true);
  await settings.setRate(xex, 1, "base_per_unit");
  // a run that stopped halfway left its kind: the owner removes it
  for (const t of (await owner.load()).types.filter((x) => /^gas \d+$/i.test(x.name))) await owner.updateType(t, t.name, true);
});
after(async () => { if (!skip) await dev.close(); });

test("kinds of expense: a name 1–200 characters, never one another kind uses; removed, it leaves the list", { skip }, async () => {
  assert.equal(await code(owner.addType(newRequestKey(), " ")), "INVALID_VALUE");
  kind = await owner.addType(newRequestKey(), kindName);
  assert.equal(await code(owner.addType(newRequestKey(), ` ${kindName} `)), "INVALID_VALUE", "a name another kind uses");
  assert.ok((await owner.load()).types.some((t) => t.id === kind));
  assert.equal((await adam.load()).types.some((t) => t.id === kind), false);
});

test("a cash expense comes out of the drawer, never below 0, once per key; by transfer the drawer does not move; a cancel puts it back", { skip }, async () => {
  await owner.moveCash(newRequestKey(), 50000, xex, false, "float for the test");
  const start = (await drawer()).balance;
  const e: ExpenseInput = { idType: kind, amount: 30000, idCurrency: xex, method: "cash", recipient: "Gas seller", note: null };
  const key = newRequestKey();
  await owner.addExpense(key, e);
  await owner.addExpense(key, e);   // a Try again
  assert.equal((await drawer()).balance, start - 30000);
  assert.equal(await code(owner.addExpense(newRequestKey(), { ...e, amount: start - 30000 + 1 })), "INSUFFICIENT_FUNDS");
  assert.equal(await code(owner.addExpense(newRequestKey(), { ...e, recipient: " " })), "INVALID_VALUE");
  await owner.addExpense(newRequestKey(), { ...e, amount: 20000, method: "transfer" });
  assert.equal((await drawer()).balance, start - 30000, "a transfer leaves the drawer");
  const mine = (await owner.page({ sort: "date", descending: true, offset: 0 })).rows.filter((r) => r.idType === kind);
  assert.deepEqual(mine.map((r) => [r.amount, r.method]), [[20000, "transfer"], [30000, "cash"]]);
  const cash = mine[1];
  const month = (await owner.page({ sort: "date", descending: true, offset: 0 })).month;
  const cancelKey = newRequestKey();
  await owner.cancelExpense(cancelKey, cash.id, "typed twice");
  // "Try again" with the same key after a lost reply: the first result, never "Already cancelled", nothing saved again (0248)
  await owner.cancelExpense(cancelKey, cash.id, "typed twice");
  assert.equal(await code(owner.cancelExpense(newRequestKey(), cash.id, "")), "ALREADY_CANCELLED");
  assert.equal((await drawer()).balance, start, "the 30,000 is back once");
  const after = await owner.page({ sort: "date", descending: true, offset: 0 });
  assert.equal(after.rows.find((r) => r.id === cash.id)!.cancelled, true, "a cancelled expense stays, marked");
  assert.equal(after.month, month - 30000, "and leaves this month's total");
  await owner.cancelExpense(newRequestKey(), mine[0].id, "test day ends");
});

test("the drawer: money in and out, tips only handed out and never beyond them; a cancelled move is undone once", { skip }, async () => {
  const { balance, tips } = await drawer();
  assert.equal(await code(owner.moveCash(newRequestKey(), 0, xex, false, null)), "INVALID_VALUE");
  assert.equal(await code(owner.moveCash(newRequestKey(), 5000, xex, true, null)), "INVALID_VALUE", "tips are only handed out");
  assert.equal(await code(owner.moveCash(newRequestKey(), 1000, xex, false, null, "transfer")), "INVALID_VALUE", "non-tip drawer moves are cash only");
  assert.equal(await code(owner.moveCash(newRequestKey(), -(tips + 1), xex, true, null)), "TIPS_EXCEEDED");
  assert.equal(await code(owner.moveCash(newRequestKey(), -(tips + 1), xex, true, null, "transfer")), "TIPS_EXCEEDED");
  assert.equal(await code(owner.moveCash(newRequestKey(), -(balance + 1), xex, false, null)), "INSUFFICIENT_FUNDS");
  assert.equal(await code(waiter.moveCash(newRequestKey(), 1000, xex, false, null)), "NO_PERMISSION");
  await owner.moveCash(newRequestKey(), -10000, xex, false, "to the bank");
  assert.equal((await drawer()).balance, balance - 10000);
  // the owner undoes the day's moves: the bank one and the float put in above; each cancel takes its amount back out
  const now = (await drawer()).balance;
  const undo = (await owner.load()).moves.filter((x) => !x.cancelled && x.currency.id === xex && ["to the bank", "float for the test"].includes(x.note ?? ""));
  for (const m of undo) {
    const cancelKey = newRequestKey();
    await owner.cancelCash(cancelKey, m.id, "test day ends");
    await owner.cancelCash(cancelKey, m.id, "test day ends");   // Try again with the same key: the first result, saved once (0248)
    assert.equal(await code(owner.cancelCash(newRequestKey(), m.id, "")), "ALREADY_CANCELLED");
  }
  assert.equal((await drawer()).balance, now - undo.reduce((n, m) => n + m.amount, 0));
  // XEX off again once it holds nothing, as a real owner leaves a currency they stopped taking (a run that stopped halfway
  // may have left some in it: then it stays on until a run clears it)
  const left = await drawer();
  if (left.balance === 0 && left.tips === 0) await turn(false);
});

test("the table: 50 a page, sorted and counted by the database; the kind is removed at the end", { skip }, async () => {
  const first = await owner.page({ sort: "amount", descending: true, offset: 0 });
  assert.ok(first.rows.length === Math.min(50, first.total));
  assert.ok(first.rows.every((r, i, a) => i === 0 || a[i - 1].amount >= r.amount));
  const next = await owner.page({ sort: "amount", descending: true, offset: 50 });
  assert.equal(next.rows.length, Math.max(0, Math.min(50, first.total - 50)));
  const t = (await owner.load()).types.find((x) => x.id === kind)!;
  await owner.updateType(t, t.name, true);
  assert.equal((await owner.load()).types.some((x) => x.id === kind), false);
});

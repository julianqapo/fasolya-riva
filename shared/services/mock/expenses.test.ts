// shared/services/mock/expenses.test.ts — the pretend expenses and drawer answer like the database functions do.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockExpenses } from "./expenses.ts";
import { errorCode } from "../errors.ts";

const db = () => mockExpenses({ delayMs: 0 });
const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const iqd = async (d: ReturnType<typeof db>) => (await d.load()).drawer.find((x) => x.currency.code === "IQD")!;

test("kinds: a name 1–200 characters, never one another kind uses", async () => {
  const d = db();
  assert.equal(await code(d.addType("k1", " ")), "INVALID_VALUE");
  assert.equal(await code(d.addType("k2", "rent")), "INVALID_VALUE");
  await d.addType("k3", "Gas");
  const gas = (await d.load()).types.find((t) => t.name === "Gas")!;
  await d.updateType(gas, "Gas", true);
  assert.equal((await d.load()).types.some((t) => t.name === "Gas"), false);
});

test("a cash expense comes out of the drawer, never below 0; once per key; a cancel puts it back once", async () => {
  const d = db();
  const e = { idType: 1, amount: 300000, idCurrency: 1, method: "cash" as const, recipient: "Landlord", note: null };
  await d.addExpense("e1", e);
  await d.addExpense("e1", e);
  assert.equal((await iqd(d)).balance, 40000);
  assert.equal(await code(d.addExpense("e2", { ...e, amount: 50000 })), "INSUFFICIENT_FUNDS");
  assert.equal(await code(d.addExpense("e3", { ...e, recipient: " " })), "INVALID_VALUE");
  await d.addExpense("e4", { ...e, amount: 50000, method: "transfer" });   // not cash: the drawer does not move
  assert.equal((await iqd(d)).balance, 40000);
  const rent = (await d.page({ sort: "amount", descending: true, offset: 0 })).rows[0]!;
  assert.equal(rent.amount, 300000);
  await d.cancelExpense(rent.id, "typed twice");
  assert.equal(await code(d.cancelExpense(rent.id, "")), "ALREADY_CANCELLED");
  assert.equal((await iqd(d)).balance, 340000);
});

test("the drawer: put in and take out, tips handed out never beyond the tips", async () => {
  const d = db();
  await d.moveCash("m1", -40000, 1, false, "to the bank");
  assert.equal((await iqd(d)).balance, 300000);
  assert.equal(await code(d.moveCash("m2", 0, 1, false, null)), "INVALID_VALUE");
  assert.equal(await code(d.moveCash("m3", 5000, 1, true, null)), "INVALID_VALUE");   // tips are only handed out
  assert.equal(await code(d.moveCash("m4", -20000, 1, true, null)), "TIPS_EXCEEDED");
  await d.moveCash("m5", -18000, 1, true, "Friday tips");
  assert.equal((await iqd(d)).tips, 0);
  assert.equal(await code(d.moveCash("m6", -400000, 1, false, null)), "INSUFFICIENT_FUNDS");
});

test("the table: sorted by the column asked, 50 a page, counted; a cancelled expense stays and leaves this month", async () => {
  const d = db();
  for (let i = 1; i <= 55; i++) await d.addExpense(`p${i}`, { idType: 3, amount: 100 * i, idCurrency: 1, method: "transfer", recipient: `Shop ${i}`, note: null });
  const first = await d.page({ sort: "date", descending: true, offset: 0 });
  assert.equal(first.total, 57);
  assert.equal(first.rows.length, 50);
  const second = await d.page({ sort: "date", descending: true, offset: 50 });
  assert.equal(new Set([...first.rows, ...second.rows].map((r) => r.id)).size, 57);
  const big = (await d.page({ sort: "amount", descending: true, offset: 0 })).rows;
  assert.ok(big.every((r, i) => i === 0 || big[i - 1]!.amount >= r.amount));
  assert.equal(big[0]!.kind, "Electricity");
  const before = first.month;
  await d.cancelExpense(big[0]!.id, "");
  const after = await d.page({ sort: "amount", descending: true, offset: 0 });
  assert.equal(after.rows[0]!.cancelled, true);
  assert.ok(after.month <= before);
});

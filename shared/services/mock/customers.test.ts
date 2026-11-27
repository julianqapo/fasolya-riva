// shared/services/mock/customers.test.ts — the pretend customers answer like the database functions do.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockCustomers } from "./customers.ts";
import { errorCode } from "../errors.ts";

const db = () => mockCustomers({ delayMs: 0 });
const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);

test("a phone already used finds that customer; a new one is added", async () => {
  const d = db();
  assert.equal(await d.findOrAdd("Ahmed S.", "07501112233"), 1);
  assert.ok((await d.findOrAdd("Sami", null)) > 2);
  assert.equal(await code(d.findOrAdd("  ", null)), "INVALID_VALUE");
});

test("debts are paid per bill, never above what is owed; someone who owes cannot be removed", async () => {
  const d = db();
  const ahmed = (await d.list())[0];
  assert.equal(ahmed.debt, 40500);
  assert.equal(await code(d.update(ahmed, { ...ahmed, removed: true })), "CUSTOMER_HAS_DEBT");
  assert.equal(await code(d.payDebt("k1", 1, 41, 40000, 1, "cash")), "DEBT_OVERPAY");
  await d.payDebt("k2", 1, 41, 32000, 1, "cash");
  await d.payDebt("k2", 1, 41, 32000, 1, "cash");                       // "Try again": once
  assert.equal(await code(d.writeOff("k3", 1, 57, 8500, " ")), "NOTE_REQUIRED");
  await d.writeOff("k4", 1, 57, 8500, "Moved away");
  assert.equal((await d.list()).find((c) => c.id === 1)!.debt, 0);
  assert.deepEqual(await d.debts(1), []);
});

test("a debt paid in dollars counts in dinars at the rate; the currencies name the base one", async () => {
  const d = mockCustomers({ delayMs: 0 });
  const cur = await d.currencies();
  assert.equal(cur.find((c) => c.isBase)?.code, "IQD");
  await d.payDebt("usd", 1, 57, 500, 2, "cash");   // $5.00 = 6,550 IQD
  assert.equal((await d.debts(1)).find((x) => x.idBill === 57)!.owed, 8500 - 6550);
  assert.equal(await code(d.payDebt("usd2", 1, 57, 200, 2, "cash")), "DEBT_OVERPAY");   // $2.00 = 2,620 > 1,950
});

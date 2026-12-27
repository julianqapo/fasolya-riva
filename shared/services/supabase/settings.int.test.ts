// shared/services/supabase/settings.int.test.ts — the Settings service on real rows (NO DUMMY DATA RULE): Riva's owner and
// waiter on the development shop PC database, through the real shop PC server (dev-server.int.ts). Each test does what
// the owner does on the Settings page, in the same order, and checks what the database answers; what it adds it removes
// again the way the owner would, so the next run starts the same. Skipped without the development database.
// The business's location and closing the business are cloud only: the shop PC refuses them (checked last).
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabaseSettings } from "./settings.ts";
import { supabaseExpenses } from "./expenses.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import type { SettingsDb } from "../settings.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const allCurrencies = async (s: SettingsDb) => (await s.page({ sort: "code", descending: false, offset: 0 })).rows;
let dev: DevServer, owner: SettingsDb, waiter: SettingsDb, cash: ReturnType<typeof supabaseExpenses>;

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  owner = supabaseSettings(await dev.owner(1), () => {});
  waiter = supabaseSettings(await dev.waiter("riva"), () => {});
  cash = supabaseExpenses(await dev.owner(1), () => {});
  // a run that stopped halfway left its pound behind: the owner deletes it, as they would on the page
  const left = (await allCurrencies(owner)).find((c) => c.code === "GBP");
  if (left) await owner.deleteCurrency(left);
  // a run stopped in the rate test left 1,320 or 1,300: the owner puts the day's 1,310 back (sql_test/01_two_businesses.sql)
  const usd = (await allCurrencies(owner)).find((c) => c.code === "USD");
  if (usd && usd.rate !== 1310) await owner.setRate(usd.id, 1310, "base_per_unit");
});
after(async () => { if (!skip) await dev.close(); });

test("a currency: added once with a 3-letter code and deleted while nothing uses it; the base stays", { skip }, async () => {
  assert.equal(await code(owner.addCurrency("us", "£")), "INVALID_VALUE");
  assert.equal(await code(owner.addCurrency("USD", "$")), "INVALID_VALUE");   // Riva already has dollars
  assert.equal(await code(waiter.addCurrency("gbp", "£")), "NO_PERMISSION");
  await owner.addCurrency(" gbp ", "£");
  const gbp = (await allCurrencies(owner)).find((c) => c.code === "GBP")!;
  assert.deepEqual({ ...gbp, id: 0 }, { id: 0, code: "GBP", symbol: "£", isBase: false, isActive: true, rate: null });
  await owner.deleteCurrency(gbp);
  assert.equal((await allCurrencies(owner)).some((c) => c.code === "GBP"), false);
  const iqd = (await allCurrencies(owner)).find((c) => c.isBase)!;
  assert.notEqual(await code(owner.deleteCurrency(iqd)), "OK");
  assert.equal(await code(owner.updateCurrency(iqd, { code: iqd.code, symbol: iqd.symbol, isActive: false })), "INVALID_VALUE");
});

test("a rate: typed the way it is read, either way round; a currency with a rate is in use and is turned off, never deleted", { skip }, async () => {
  const usd = (await allCurrencies(owner)).find((c) => c.code === "USD")!;
  try {
    await owner.setRate(usd.id, 1320, "base_per_unit");
    assert.equal((await allCurrencies(owner)).find((c) => c.id === usd.id)!.rate, 1320);
    await owner.setRate(usd.id, 1 / 1300, "units_per_base");   // "1 IQD = 0.000769… USD" is 1,300 IQD per dollar
    assert.equal(Math.round((await allCurrencies(owner)).find((c) => c.id === usd.id)!.rate!), 1300);
    assert.equal(await code(owner.setRate(usd.id, 0, "base_per_unit")), "INVALID_VALUE");
    assert.equal(await code(owner.setRate((await allCurrencies(owner)).find((c) => c.isBase)!.id, 1, "base_per_unit")), "NOT_FOUND");
    assert.equal(await code(waiter.setRate(usd.id, 1500, "base_per_unit")), "NO_PERMISSION");
    assert.equal(await code(owner.deleteCurrency(usd)), "CURRENCY_IN_USE");
  } finally {
    await owner.setRate(usd.id, 1310, "base_per_unit");   // the owner puts the day's rate back
  }
});

// CURRENCY OFF RULE (0250): money left in a currency turned off could not be moved, since cash out, tips and invoice payments
// take only an offered currency. Example: Riva stopped taking dollars with $5 in the drawer and could not take it out.
test("a currency with cash in the drawer is not turned off; the owner is told to move it first", { skip }, async () => {
  const usd = (await allCurrencies(owner)).find((c) => c.code === "USD")!;
  await cash.moveCash(newRequestKey(), 5, usd.id, false, "test float");
  try {
    assert.equal(await code(owner.updateCurrency(usd, { code: usd.code, symbol: usd.symbol, isActive: false })), "CURRENCY_HAS_MONEY");
    assert.equal((await allCurrencies(owner)).find((c) => c.id === usd.id)!.isActive, true, "still taken at the counter");
  } finally {
    await cash.moveCash(newRequestKey(), -5, usd.id, false, "test float back");   // the owner takes the $5 out again
  }
});

// the base is refused with its own reason; before 0194 the "in use" check ran first, and the base always has a rate once a
// second currency exists, so the owner read "this currency is used; stop offering it instead"
test("the base currency is refused with its own reason", { skip }, async () => {
  assert.equal(await code(owner.deleteCurrency((await allCurrencies(owner)).find((c) => c.isBase)!)), "BASE_CURRENCY_DELETE");
});

test("the currency table: the database sorts and counts Riva's currencies only", { skip }, async () => {
  const mine = (await dev.admin.query("SELECT code FROM public.currency WHERE id_business = 1 ORDER BY code")).rows.map((r) => r.code);
  const byCode = await owner.page({ sort: "code", descending: false, offset: 0 });
  assert.equal(byCode.total, mine.length);
  assert.deepEqual(byCode.rows.map((c) => c.code), mine);
  assert.deepEqual((await owner.page({ sort: "code", descending: true, offset: 0 })).rows.map((c) => c.code), [...mine].reverse());
  // no rate (the base) comes last whichever way the rates are sorted
  assert.equal((await owner.page({ sort: "rate", descending: true, offset: 0 })).rows.at(-1)!.isBase, true);
  assert.equal((await owner.page({ sort: "code", descending: false, offset: 50 })).rows.length, 0);
});

test("cloud only: the shop PC refuses the business's location and closing it", { skip }, async () => {
  assert.equal(await code(owner.setLocation({ idCity: 1, street: "Gulan", unit: "", directions: "", latitude: null, longitude: null })), "CLOUD_ONLY");
  assert.equal(await code(owner.closeBusiness()), "CLOUD_ONLY");
});

test("the owner's POS login and the saved notes: a first login needs a password, still shows the owner's email; a note saved twice is kept once", { skip }, async () => {
  if ((await owner.business()).posUsername === null) assert.equal(await code(owner.setPosLogin("riva", null)), "INVALID_VALUE");
  await owner.setPosLogin(" Riva ", "Riva#Owner2026");
  // a new password ends the owner's logins made before it (STAFF TOKEN RULE): they log in again with it, on the shop PC
  const again = supabaseSettings(await dev.login("riva", "riva", "Riva#Owner2026"), () => {});
  assert.equal((await again.business()).posUsername, "riva");
  // logged in with the POS username, the owner still reads the email they log in with (owner, 2026-12-20)
  const email = (await dev.admin.query("SELECT email FROM public.business WHERE id = 1")).rows[0].email as string;
  assert.equal((await again.business()).ownerEmail, email);
  const text = `No onion ${Date.now()}`;
  await again.addNote(text);
  await again.addNote(text);
  const saved = (await waiter.notes()).filter((n) => n.text === text);   // the waiter reads them on the Bill
  assert.equal(saved.length, 1);
  assert.equal(await code(waiter.removeNote(saved[0].id)), "NO_PERMISSION");
  await again.removeNote(saved[0].id);
  assert.equal(await code(again.removeNote(saved[0].id)), "NOT_FOUND");   // removed on another device
});

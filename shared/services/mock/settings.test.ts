// shared/services/mock/settings.test.ts — the pretend currencies answer like the database functions do.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockSettings } from "./settings.ts";
import { errorCode } from "../errors.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);

test("a currency: a 3-letter code once, the base never deleted or turned off, one in use never deleted or re-coded", async () => {
  const d = mockSettings({ delayMs: 0 });
  assert.equal(await code(d.addCurrency("us", "$", 2)), "INVALID_VALUE");
  assert.equal(await code(d.addCurrency("USD", "$", 2)), "INVALID_VALUE");
  await d.addCurrency("eur", "€", 2);
  const [iqd, usd, eur] = await d.currencies();
  assert.equal(eur.code, "EUR");
  assert.equal(await code(d.deleteCurrency(iqd)), "BASE_CURRENCY_DELETE");
  assert.equal(await code(d.deleteCurrency(usd)), "CURRENCY_IN_USE");
  assert.equal(await code(d.updateCurrency(iqd, { code: "IQD", symbol: "د.ع", decimals: 0, isActive: false })), "INVALID_VALUE");
  assert.equal(await code(d.updateCurrency(usd, { code: "USD", symbol: "$", decimals: 3, isActive: true })), "CURRENCY_LOCKED");
  await d.deleteCurrency(eur);
  assert.equal((await d.currencies()).length, 2);
});

test("a rate is typed the way it is read, either way round; closing needs a fresh email login", async () => {
  const d = mockSettings({ delayMs: 0 });
  await d.setRate(2, 1320, "base_per_unit");
  assert.equal((await d.currencies())[1].rate, 1320);
  assert.equal(await code(d.setRate(1, 1, "base_per_unit")), "INVALID_VALUE");
  assert.equal(await code(d.setRate(2, 0, "base_per_unit")), "INVALID_VALUE");
  assert.equal(await code(d.closeBusiness()), "REAUTH_NEEDED");
});

test("the currency table: sorted by the column asked, no rate last", async () => {
  const d = mockSettings({ delayMs: 0 });
  const byCode = await d.page({ sort: "code", descending: false, offset: 0 });
  assert.equal(byCode.total, 2);
  assert.deepEqual(byCode.rows.map((c) => c.code), ["IQD", "USD"]);
  assert.deepEqual((await d.page({ sort: "rate", descending: true, offset: 0 })).rows.map((c) => c.code), ["USD", "IQD"]);
});

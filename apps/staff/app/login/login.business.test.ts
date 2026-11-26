// apps/staff/app/login/login.business.test.ts — the link name shown as right is the one the database accepts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { CURRENCIES, slugOk, suggestSlug } from "./login.business.ts";

test("a link name is suggested from the name", () => {
  assert.equal(suggestSlug("Riva Restaurant"), "riva-restaurant");
  assert.equal(suggestSlug("  Café  Nur!! "), "cafe-nur");
  assert.equal(suggestSlug("مطعم ريڤا"), "");
});
test("the same rule as register_business (SLUG RULE)", () => {
  for (const ok of ["riva", "riva-2", "abc"]) assert.ok(slugOk(ok), ok);
  for (const bad of ["ab", "Riva", "ri va", "-riva", "riva-", "2riva", "login", "x".repeat(41), "ريڤا"]) assert.ok(!slugOk(bad), bad);
});
test("every currency has a 3-letter code, a symbol and 0 to 4 decimals (register_business's check)", () => {
  for (const c of CURRENCIES) assert.ok(/^[A-Z]{3}$/.test(c.code) && c.symbol.trim() && c.decimals >= 0 && c.decimals <= 4, c.code);
});

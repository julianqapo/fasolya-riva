// apps/staff/app/auth-gate.test.ts — a device that is not signed in sees only the login page.
import { test } from "node:test";
import assert from "node:assert/strict";
import { isOpenPage, isUnknownAddress } from "./auth-gate.paths.ts";

test("only the login, the unknown-address and the shop PC's setup page are open", () => {
  for (const open of ["/login", "/login/", "/unknown-address", "/unknown-address/", "/setup", "/setup/"]) assert.ok(isOpenPage(open), open);
  for (const closed of ["/", "/online-orders/", "/design/", "/design/motion/", "/loginx/", "/setupx/", "/settings/", "/no-such-page/"])
    assert.ok(!isOpenPage(closed), closed);
});

// an address that is not a Fasolya app shows "Page not found" (owner, 2026-11-29); every real address keeps its app
const TYPES = ["restaurant"];
test("an address on fasolya.com whose first part is no type is unknown", () => {
  for (const host of ["foo.fasolya.com", "restaurnt.fasolya.com", "www.fasolya.com", "FOO.fasolya.com."])
    assert.ok(isUnknownAddress(host, TYPES), host);
});
test("a type's address, a shop's own address and development addresses are not", () => {
  for (const host of ["restaurant.fasolya.com", "Restaurant.fasolya.com", "riva.local.fasolya.com",
    "restaurant.localhost", "localhost", "fasolya.com", "evilfasolya.com"])
    assert.ok(!isUnknownAddress(host, TYPES), host);
});

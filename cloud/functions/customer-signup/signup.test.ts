// cloud/functions/customer-signup/signup.test.ts — the Face ID sign-up's plain parts (PASSKEY SIGN-UP RULE): the stand-in
// address, written the same in the cloud function, the database and the app, and the database's code read from a refusal.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { dbCode, STAND_IN_DOMAIN, standInEmail } from "./signup.ts";
import { STAND_IN_DOMAIN as APP_DOMAIN, isStandIn } from "../../../shared/services/supabase/passkey.ts";

test("a stand-in address is a random id at Fasolya's own name, nothing else", () => {
  assert.equal(standInEmail("0b9c2a1e-6f1d-4b8e-9a3c-2d7e5f4a1b0c"), "0b9c2a1e-6f1d-4b8e-9a3c-2d7e5f4a1b0c@passkey.fasolya.com");
  for (const bad of ["", "sara", "0B9C2A1E-6F1D-4B8E-9A3C-2D7E5F4A1B0C", "x@y", "0b9c2a1e-6f1d-4b8e-9a3c-2d7e5f4a1b0c@evil.com"])
    assert.throws(() => standInEmail(bad), `refused: ${bad}`);
});

test("the cloud, the database and the app name the same stand-in address", () => {
  assert.equal(APP_DOMAIN, STAND_IN_DOMAIN);
  const sql = readFileSync(new URL("../../../sql/rpc/fn_customer_email.sql", import.meta.url), "utf8");
  assert.ok(sql.includes(`LIKE '%@${STAND_IN_DOMAIN}'`), "fn_customer_email reads the same address");
  const table = readFileSync(new URL("../../../sql/tables/customer.sql", import.meta.url), "utf8");
  assert.ok(table.includes(`NOT LIKE '%@${STAND_IN_DOMAIN}'`), "the customer table refuses the same address");
});

test("the app shows no email for a stand-in, in any letter case, and keeps a real one", () => {
  assert.equal(isStandIn("0b9c@Passkey.Fasolya.COM"), true);
  assert.equal(isStandIn("sara@mail.com"), false);
  assert.equal(isStandIn("sara@passkey.fasolya.com.example"), false);
  assert.equal(isStandIn(undefined), false);
});

test("the database's own code is read from a refusal's detail, never guessed", () => {
  assert.equal(dbCode({ detail: JSON.stringify({ code: "SIGNUP_LIMIT" }) }), "SIGNUP_LIMIT");
  assert.equal(dbCode({ detail: "not json" }), null);
  assert.equal(dbCode({ detail: JSON.stringify({ code: 5 }) }), null);
  assert.equal(dbCode(null), null);
  assert.equal(dbCode(new Error("x")), null);
});

// shop-pc/server/src/errorlog.test.ts — a failed call's log row (errorlog.ts): its code and row from the guard's detail,
// its business and staff from the login, and never a password, token, chat text, phone or address.
import { test } from "node:test";
import assert from "node:assert/strict";
import { errorEntry, redact } from "./errorlog.ts";

const claims = { sub: "s", role: "authenticated", id_business: 1, id_staff: 1000, iat: 0, exp: 1 };

test("a guard's refusal: its own code, table and row, 'info'; business and staff from the login", () => {
  const e = errorEntry("send_order", { p_id_reservation: 9, p_id_business: 2 }, claims,
    { code: "23514", message: "bill 9 not found", detail: '{"code" : "NOT_FOUND", "table" : "reservation", "id" : 9}' });
  assert.deepEqual(e, [1, "api", "NOT_FOUND", "bill 9 not found", '{"function":"send_order","inputs":{"p_id_reservation":9,"p_id_business":2}}',
    "info", "reservation", 9, 1000]);
});

test("anything unexpected is 'critical' with its SQLSTATE", () => {
  const e = errorEntry("close_bill", {}, claims, { code: "22P02", message: "invalid input" });
  assert.equal(e[2], "22P02");
  assert.equal(e[5], "critical");
  assert.equal(e[6], null);
});

test("secrets and private values are left out at any depth", () => {
  assert.deepEqual(redact({ p_username: "sara", p_password: "Secret#1", p_new_password: "x", p_body: "hi",
    p_lines: [{ delivery_phone: "0770", delivery_address: "street", id_product: 1 }], token: "t", p_hash: "h" }),
  { p_username: "sara", p_password: "[left out]", p_new_password: "[left out]", p_body: "[left out]",
    p_lines: [{ delivery_phone: "[left out]", delivery_address: "[left out]", id_product: 1 }], token: "[left out]", p_hash: "[left out]" });
});

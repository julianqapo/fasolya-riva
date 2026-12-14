// cloud/functions/customer-api/api.test.ts — the customer API runs only customer writes, never logs chat text, phones
// or addresses, and logs a guard's refusal as 'info' and anything else as 'critical'.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { WRITES, allowedOrigin, businessOf, codeOf, customerOf, loggableInputs, readCall, severityOf } from "./api.ts";

test("only a named customer write with p_ inputs is run", () => {
  assert.deepEqual(readCall({ fn: "ask_for_bill", args: { p_id_business: 4 } }), { fn: "ask_for_bill", args: { p_id_business: 4 } });
  assert.deepEqual(readCall({ fn: "delete_customer_account" }), { fn: "delete_customer_account", args: {} });
  for (const bad of [null, "x", {}, { fn: "send_order", args: {} }, { fn: "log_system_error", args: {} }, { fn: "get_menu", args: {} },
    { fn: "ask_for_bill", args: [] }, { fn: "ask_for_bill", args: { id_business: 4 } }, { fn: "ask_for_bill", args: { "p_x; drop": 1 } }])
    assert.equal(readCall(bad), null, JSON.stringify(bad));
});

test("every write on the list is a customer function in sql/rpc, and every customer write is on the list", () => {
  const rpc = new Set(readdirSync("sql/rpc").map((f) => f.replace(/\.sql$/, "")));
  for (const fn of WRITES) assert.ok(rpc.has(fn), `${fn} has no sql/rpc file`);
  // a function that checks for a customer login and is not a read must go through the API (WHO LOGS A FAILED ACTION)
  for (const f of readdirSync("sql/rpc")) {
    const name = f.replace(/\.sql$/, "");
    if (name.startsWith("fn_") || /^(get|list|search)_/.test(name)) continue;
    const src = readFileSync(`sql/rpc/${f}`, "utf8");
    // the customer's Pay online is called only by cloud/functions/payment-gateway (ONLINE PAYMENT GATEWAY RULE), which must ask
    // ZainCash in the same request; a refusal there goes back to the customer's window with its code (a debt's too: 0319)
    if (["start_online_payment", "start_debt_payment", "my_online_payment"].includes(name)) continue;
    if (/fn_customer_(login|uid)\(\)/.test(src)) assert.ok(WRITES.has(name), `${name} is a customer write but not on the API's list`);
  }
});

test("chat text, phones, addresses and push keys are never logged", () => {
  assert.deepEqual(loggableInputs({ p_id_business: 3, p_body: "hi", p_phone_number: "0750", p_street: "60 m", p_endpoint: "https://x" }),
    { p_id_business: 3, p_body: "(hidden)", p_phone_number: "(hidden)", p_street: "(hidden)", p_endpoint: "(hidden)" });
});

test("severity, code, business and customer read for the log", () => {
  assert.equal(severityOf("23514"), "info");
  assert.equal(severityOf("42883"), "critical");
  assert.equal(severityOf(undefined), "critical");
  assert.equal(codeOf({ code: "23514", details: '{"code":"BILL_CLOSED"}' }), "BILL_CLOSED");
  assert.equal(codeOf({ code: "42883", details: null }), "42883");
  assert.equal(businessOf({ p_id_business: 7 }), 7);
  assert.equal(businessOf({}), 0);
  assert.equal(businessOf({ p_id_business: "x" }), 0);
  const payload = btoa(JSON.stringify({ sub: "8a3c1c2e-1f2b-4c5d-9e8f-0a1b2c3d4e5f" })).replace(/=+$/, "");
  assert.equal(customerOf(`Bearer h.${payload}.s`), "8a3c1c2e-1f2b-4c5d-9e8f-0a1b2c3d4e5f");
  assert.equal(customerOf(null), null);
  assert.equal(customerOf("Bearer nonsense"), null);
});

test("only Fasolya's own addresses may call it from a browser", () => {
  assert.equal(allowedOrigin("https://go.fasolya.com"), "https://go.fasolya.com");
  assert.equal(allowedOrigin("http://localhost:3200"), "http://localhost:3200");
  assert.equal(allowedOrigin("https://go.fasolya.com.evil.example"), null);
  assert.equal(allowedOrigin(null), null);
});

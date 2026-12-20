// shop-pc/server/src/cloud/errorlog.test.ts — a failed call's log row (errorlog.ts): its code and row from the guard's detail,
// its business and staff from the login, and never a password, token, chat text, phone, email or
// address, under any name a function staff may call gives it.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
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

// before, only delivery_phone was hidden: a refused booking sent the guest's phone to the developer's log on the cloud
test("a phone, email or address is left out under every name; what the developer needs stays", () => {
  const hidden = "[left out]";
  assert.deepEqual(redact({ p_booker_phone: "0770", p_phone_number: "0770", p_delivery_phone: "0770", p_email: "a@b.c", p_new_email: "a@b.c",
    p_street: "60 m", p_unit_number: "4", p_search: "0770" }),
  { p_booker_phone: hidden, p_phone_number: hidden, p_delivery_phone: hidden, p_email: hidden, p_new_email: hidden,
    p_street: hidden, p_unit_number: hidden, p_search: hidden });
  const kept = { p_id_product: 1000, p_quantity: "2.5", p_unit: "kg", p_people_count: 4, p_id_place: 5, p_id_customer_location: 7, p_lines: [{ id_product: 1, note: "no ice" }] };
  assert.deepEqual(redact(kept), kept);
});

/** The text a login may send that the developer's log may hold as typed. Anything a person could be reached by is not here:
 *  it is hidden by its name (errorlog.ts: SECRET). */
const READABLE = new Set(`p_app p_base_code p_base_symbol p_booker_name p_choice p_code p_codes p_columns p_description p_direction
  p_kind p_language p_name p_nickname p_note p_organization_slug p_path p_period p_hardware_id p_reason p_recipient_name
  p_settle_way p_shortcut p_sort p_step p_symbol p_table p_text p_timezone p_type p_username p_characters p_day p_directions p_filter
  p_barcode p_items p_lines p_rejected p_rows p_theme_id p_debts p_provider p_public_key p_status p_version p_show p_severity p_error_code`.split(/\s+/));

test("every text input of every function a login may call is hidden, or on the list of what may be read", () => {
  const unknown = new Set<string>();
  let functions = 0;
  for (const f of readdirSync("sql/rpc")) {
    const src = readFileSync(`sql/rpc/${f}`, "utf8");
    if (!/GRANT EXECUTE[^;]*\bauthenticated\b/.test(src)) continue;
    const inputs = /CREATE FUNCTION [\w.]+\s*\(([\s\S]*?)\)\s*RETURNS/.exec(src)?.[1];
    assert.ok(inputs !== undefined, `${f}: its inputs cannot be read`);
    functions++;
    for (const [, name, type] of inputs!.matchAll(/\b(p_\w+)\s+([\w.]+(?:\[\])?)/g)) {
      if (!/text|char|json|inet/.test(type)) continue;
      if ((redact({ [name]: "x" }) as Record<string, unknown>)[name] === "x" && !READABLE.has(name)) unknown.add(`${f}: ${name}`);
    }
  }
  assert.ok(functions > 100, `only ${functions} functions read`);
  assert.deepEqual([...unknown], [], "hide it in errorlog.ts (a phone, email, address or secret), or add it to READABLE");
});

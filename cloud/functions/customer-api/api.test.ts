// cloud/functions/customer-api/api.test.ts — the customer API runs only customer writes, never logs chat text, phones
// or addresses, and logs a guard's refusal as 'info' and anything else as 'critical'.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { MOST_BYTES, WRITES, allowedOrigin, businessOf, codeOf, customerOf, loggableInputs, loggableMessage, personLogin, readCall, readText, severityOf } from "./api.ts";
import { claimsFor, serverClaimsFor } from "../staff-login/login.ts";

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

test("a failed call takes little room in the log, however much was sent (ERROR FLOOD RULE)", () => {
  const order = { p_id_business: 3, p_lines: [{ id_product: 5, quantity: 2, note: "no onions" }] };
  assert.deepEqual(loggableInputs(order), order, "a normal call is kept as it was, so it can be repeated");
  const long = loggableInputs({ p_id_business: 3, p_lines: Array.from({ length: 1000 }, (_, n) => ({ id_product: n, quantity: 1 })) });
  assert.equal(long.p_id_business, 3);
  assert.match(String(long.p_lines), /^\[\{"id_product":0,.*… \(\d+ characters\)$/, "a long input keeps its beginning and its length");
  const many = loggableInputs(Object.fromEntries(Array.from({ length: 900 }, (_, n) => [`p_x${n}`, "y".repeat(40)])));
  assert.match(String(many["(left out)"]), /^8\d\d inputs$/);
  for (const x of [long, many]) assert.ok(JSON.stringify(x).length < 3000, String(JSON.stringify(x).length));
  assert.equal(loggableInputs({ p_body: "x".repeat(60_000) }).p_body, "(hidden)", "a secret stays hidden, never cut");
  // half an emoji cannot be saved as JSON in the database: the whole row would be lost
  const emoji = String(loggableInputs({ p_name: "😀".repeat(2000) }).p_name) + loggableMessage("😀".repeat(600)) + loggableMessage("x" + "😀".repeat(600));
  assert.equal(/[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]/.test(emoji), false);
  assert.equal(loggableMessage("not enough"), "not enough");
  assert.equal(loggableMessage(null), "");
  assert.ok(loggableMessage("z".repeat(60_000)).length < 540);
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

const bearer = (claims: object) => `Bearer h.${btoa(JSON.stringify(claims)).replace(/=+$/, "")}.s`;

test("only a person's own login is passed on: a POS login or a shop PC's is refused before the database", () => {
  // what the signing function really makes (staff-login/login.ts): a new random id at every login, so the limit of 20
  // logged errors an hour per person never counted them (ERROR FLOOD RULE)
  assert.equal(personLogin(bearer(claimsFor(7, 3, 1_800_000_000, crypto.randomUUID()))), false, "a staff member's POS login");
  assert.equal(personLogin(bearer(serverClaimsFor(7, crypto.randomUUID(), "server", 1_800_000_000, crypto.randomUUID()))), false, "a shop PC's login");
  assert.equal(personLogin(bearer(serverClaimsFor(7, crypto.randomUUID(), "sync", 1_800_000_000, crypto.randomUUID()))), false, "a shop PC's sync login");
  // Supabase Auth's own: a customer, and an owner in the customer app, whose login also carries the business (ONE LOGIN TWO APPS RULE)
  const person = { sub: crypto.randomUUID(), role: "authenticated", session_id: crypto.randomUUID() };
  assert.equal(personLogin(bearer(person)), true, "a customer");
  assert.equal(personLogin(bearer({ ...person, id_business: 7, id_staff: 1 })), true, "an owner using the customer app");
  for (const bad of [null, "", "Bearer nonsense", "Bearer a.b.c", bearer({ session_id: "" }), bearer({ session_id: 5 }), bearer([1]), `Bearer h.${btoa("null")}.s`])
    assert.equal(personLogin(bad), false, String(bad));
  // and the function asks it before the database, so nothing of such a call is run or logged
  const index = readFileSync(new URL("./index.ts", import.meta.url), "utf8");
  assert.ok(index.indexOf("personLogin(authorization)") > 0 && index.indexOf("personLogin(authorization)") < index.indexOf("db.rpc("));
});

test("a request is read only up to 64 KB, also when it names no size", async () => {
  const pieces = (n: number, size: number) => { let sent = 0, cancelled = false;
    const body = new ReadableStream<Uint8Array>({ pull(c) { if (sent++ < n) c.enqueue(new Uint8Array(size).fill(120)); else c.close(); }, cancel() { cancelled = true; } });
    return { body, sent: () => sent, cancelled: () => cancelled }; };
  assert.equal(await readText(null), "");
  assert.equal(await readText(new Response('{"fn":"ask_for_bill"}').body), '{"fn":"ask_for_bill"}');
  assert.equal((await readText(pieces(64, 1024).body))?.length, MOST_BYTES, "exactly the limit is read");
  const long = pieces(100_000, 1024);   // 100 MB sent in pieces
  assert.equal(await readText(long.body), null);
  assert.ok(long.cancelled() && long.sent() < 70, "reading stops at the limit; the rest is never taken");
  // the function reads the request this way and no other
  const index = readFileSync(new URL("./index.ts", import.meta.url), "utf8");
  assert.ok(index.includes("readText(req.body)") && !/req\.(json|text|arrayBuffer|blob|formData)\(/.test(index));
});

// 2026-12-23: customer-signup, staff-login, shop-pc-dns and payment-gateway still read the whole request (two checked only the
// size it claimed). Example: a script posts 300 MB in pieces to customer-signup, which needs no login; the function runs out
// of memory, and Sara's "Use Face ID or fingerprint" fails meanwhile. Every function is checked, so a new one cannot skip it.
test("no cloud function reads a request whole: each reads it with readText, up to its own small limit", () => {
  const functions = new URL("../", import.meta.url);
  const read = (file: string) => readFileSync(new URL(file, functions), "utf8");
  for (const fn of readdirSync(functions, { withFileTypes: true })) {
    if (!fn.isDirectory()) continue;
    for (const f of readdirSync(new URL(`${fn.name}/`, functions))) {
      if (!f.endsWith(".ts") || f.endsWith(".test.ts")) continue;
      const src = read(`${fn.name}/${f}`);
      assert.doesNotMatch(src, /\breq(uest)?\.(json|text|arrayBuffer|blob|formData|bytes)\(/, `${fn.name}/${f} reads its request whole`);
      for (const m of src.matchAll(/\breq(uest)?\.body\b/g))
        assert.equal(src.slice(m.index - 9, m.index), "readText(", `${fn.name}/${f} reads its request's body without readText`);
    }
  }
  for (const [file, most] of [["customer-signup/index.ts", 1024], ["staff-login/index.ts", 4096], ["shop-pc-dns/index.ts", 4096],
    ["payment-gateway/handler.ts", 4096]] as const) {
    const src = read(file), at = src.indexOf(`readText(req.body, ${most})`);
    assert.ok(at > 0, `${file} reads at most ${most} bytes`);
    // before anything is asked of the database or of another server
    for (const later of ["sql`", "sql.begin", "fetch(", "db.begin", "asCaller("]) {
      const i = src.indexOf(later, src.indexOf("Deno.serve") > 0 ? src.indexOf("Deno.serve") : src.indexOf("return async (req)"));
      if (i > 0) assert.ok(at < i, `${file} reads the request before ${later}`);
    }
  }
});

test("only Fasolya's own addresses may call it from a browser", () => {
  assert.equal(allowedOrigin("https://go.fasolya.com"), "https://go.fasolya.com");
  assert.equal(allowedOrigin("http://localhost:3200"), "http://localhost:3200");
  assert.equal(allowedOrigin("https://go.fasolya.com.evil.example"), null);
  assert.equal(allowedOrigin(null), null);
});

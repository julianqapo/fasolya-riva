// cloud/functions/push-sender/message.test.ts — each notification says the right thing in each language, opens the right
// page, and the push service's answers are read right (a gone device is forgotten, a busy service is tried again).
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync } from "node:fs";
import { readFileSync } from "node:fs";
import { inTime, messageFor, outcome, sameKey, settle, type Event } from "./message.ts";

test("every event has its text in every language, with nothing left unfilled", () => {
  const events: [Event, "staff" | "owner" | "customer"][] = [["online_order", "staff"], ["order_done", "staff"], ["order_done", "customer"],
    ["order_cancelled", "customer"], ["debt_question", "customer"], ["debt_denied", "staff"], ["paid_time_ends", "owner"],
    ["debt_request", "customer"]];
  const data = { business: "Riva", bill: 412, order_type: "delivery" as const, lines: 3, reason: "the grill broke", amount: 1500000, currency: "IQD",
    days: 3 };
  for (const [e, a] of events) for (const l of ["en", "ar", "syr", "ku"] as const) {
    const m = messageFor(e, a, data, l);
    assert.ok(m.title && m.body && m.url.startsWith("/"), `${e} ${a} ${l}`);
    assert.ok(!/\{\w+\}|undefined/.test(m.title + m.body), `${e} ${a} ${l}: ${m.title} / ${m.body}`);
  }
});

test("each says what happened, with its numbers", () => {
  assert.deepEqual(messageFor("online_order", "staff", { order_type: "takeaway", lines: 2 }, "en"),
    { title: "New online order", body: "Takeaway · 2 dishes · answer within 30 minutes", url: "/online-orders/" });
  assert.equal(messageFor("order_done", "customer", { business: "Riva", order_type: "delivery" }, "en").title, "Riva");
  assert.equal(messageFor("order_done", "customer", { business: "Riva", order_type: "takeaway" }, "en").body, "Your order is ready.");
  assert.equal(messageFor("debt_question", "customer", { bill: 7, amount: 1.5, currency: "CAD" }, "en").body,
    "Confirm or deny a debt of 1.50 CAD on bill #7.");
  assert.equal(messageFor("debt_request", "customer", { business: "Riva", amount: 10000, currency: "IQD" }, "en").body,
    "Confirm or deny a debt of 10,000 IQD. The bill stays open until you answer.");
  assert.equal(messageFor("paid_time_ends", "owner", { business: "Riva", days: 1 }, "en").title, "Your paid time ends tomorrow");
  assert.equal(messageFor("debt_denied", "staff", { bill: 9 }, "ar").url, "/customers/");
});

// a customer's notification must open a page the customer app really has: "/account/debts/" did not exist, so tapping
// "Confirm this debt" opened "page not found"
test("every customer notification opens a real customer app page", () => {
  const data = { business: "Riva", bill: 7, order_type: "takeaway" as const, reason: "x", amount: 1.5, currency: "CAD" };
  for (const e of ["order_done", "order_cancelled", "debt_question", "debt_request"] as const) {
    const path = messageFor(e, "customer", data, "en").url.split("?")[0].replace(/\/$/, "");
    assert.ok(existsSync(new URL(`../../../apps/customer/app${path}/page.tsx`, import.meta.url)), `${e} opens ${path}, which the customer app does not have`);
  }
  assert.equal(messageFor("debt_question", "customer", data, "en").url, "/account?window=debts");
});

test("the push service's answers: gone is forgotten, busy is tried again", () => {
  assert.equal(outcome(201), "sent");
  assert.equal(outcome(410), "gone");
  assert.equal(outcome(404), "gone");
  assert.equal(outcome(429), "later");
  assert.equal(outcome(503), "later");
  // a refusal that will not pass: not tried again, and never counted as sent (it is logged as PUSH_REFUSED)
  for (const s of [400, 401, 403, 413]) assert.equal(outcome(s), "refused");
});

test("an address that never answers is given up and tried later; an answer in time is kept, and so is a refusal", async () => {
  const never = await inTime(new Promise<{ statusCode: number }>(() => {}), 20).catch((e: { statusCode?: number }) => e);
  assert.equal(outcome(never.statusCode ?? 0), "later");
  assert.deepEqual(await inTime(Promise.resolve({ statusCode: 201 }), 20), { statusCode: 201 });
  await assert.rejects(inTime(Promise.reject(Object.assign(new Error("gone"), { statusCode: 410 })), 20), { statusCode: 410 });
});

test("only the right key wakes the sender", () => {
  assert.equal(sameKey("abc", "abc"), true);
  assert.equal(sameKey("abd", "abc"), false);
  assert.equal(sameKey(null, "abc"), false);
  assert.equal(sameKey("abc", undefined), false);
});

// 2026-12-23: a row waited for another try only when every device answered "later"; with one device sent, the whole row was
// marked sent. Example: Sara's tablet gets "Your order is ready" (201), the push service is busy for her phone (503), and
// the phone never rang.
test("a notification with a device to try later is not marked sent: only the devices that have it are noted", () => {
  const a = (endpoint: string, status: number) => ({ endpoint, o: outcome(status) });
  assert.deepEqual(settle([a("tablet", 201), a("phone", 503)]), { later: true, handled: ["tablet"], gone: [] });
  assert.deepEqual(settle([a("tablet", 201), a("old", 410), a("wrong-key", 403), a("phone", 429)]),
    { later: true, handled: ["tablet", "old", "wrong-key"], gone: ["old"] }, "sent, gone and refused need no second try");
  assert.deepEqual(settle([a("phone", 503), a("tablet", 503)]), { later: true, handled: [], gone: [] }, "every device later: nothing to note");
  assert.deepEqual(settle([a("tablet", 201), a("old", 404)]), { later: false, handled: ["tablet", "old"], gone: ["old"] }, "all answered: marked sent");
  assert.deepEqual(settle([]), { later: false, handled: [], gone: [] }, "no device: marked sent");
  // the sender marks a row sent only when no device waits, and notes the others with push_later
  const index = readFileSync(new URL("./index.ts", import.meta.url), "utf8");
  assert.match(index, /if \(later\) \{ if \(handled\.length\) await sql`SELECT public\.push_later\(\$\{row\.id_business\}, \$\{row\.id\}, \$\{handled\}, \$\{forget\}\)`; \}\s+else await sql`SELECT public\.push_done\(/);
  // 0403: a row that cannot be settled never stops the run (before, one refused push_later ended it and the rest of the
  // batch waited 2 minutes), and no call names more gone devices than the functions take
  assert.match(index, /const forget = gone\.slice\(0, 500\);\s+try \{\s+if \(later\)[\s\S]*?\} catch \(e\) \{ console\.error\("push-sender: could not settle"/);
  assert.equal(index.match(/public\.push_done\(/g)?.length, 1, "push_done is called in that one place");
});

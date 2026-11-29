// shared/services/mock/online-orders.test.ts — the pretend app orders answer like the database does, so the page is
// built against the real rules (approve_online_order_cloud's checks and error codes) and a test can trust them.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockOnlineOrders } from "./online-orders.ts";
import { DbError, errorCode, withTimeout } from "../errors.ts";

const db = () => mockOnlineOrders({ delayMs: 0, newOrderAfterMs: 5 });
const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);

test("approving a whole order puts it on a bill and takes it off the waiting list", async () => {
  const d = db();
  const r = await d.approve("a1", []);
  assert.ok(r.idReservation);
  assert.ok(!(await d.listWaiting()).orders.some((o) => o.orderGroup === "a1"));
  assert.equal(await code(d.approve("a1", [])), "ORDER_NOT_PENDING");   // a second tablet, or "Try again"
});
test("unticked lines need a reason; every line unticked rejects the order with no bill", async () => {
  const d = db();
  assert.equal(await code(d.approve("b2", [{ id: 21, reason: " " }])), "NOTE_REQUIRED");
  assert.equal(await code(d.approve("b2", [{ id: 99, reason: "x" }])), "INVALID_VALUE");
  const r = await d.approve("b2", [{ id: 21, reason: "Out of bread" }, { id: 22, reason: "Out of bread" }]);
  assert.equal(r.idReservation, null);
});
test("a price that changed after the customer ordered is refused; rejecting the line is allowed", async () => {
  const d = db();
  assert.equal(await code(d.approve("c3", [])), "PRICE_CHANGED");
  assert.equal((await d.approve("c3", [{ id: 31, reason: "The price changed, please order again" }])).idReservation, null);
});
test("an order older than 30 minutes is no longer waiting", async () => {
  let t = Date.now();
  const d = mockOnlineOrders({ delayMs: 0, now: () => t });
  t += 31 * 60_000;
  // only the gift is left: it waits until a bill closes, not 30 minutes (GIFT WISH RULE)
  assert.deepEqual((await d.listWaiting()).orders.map((o) => o.orderGroup), ["g4"]);
  assert.equal(await code(d.approve("b2", [])), "ORDER_NOT_PENDING");
});
test("a new order arrives and the page is told", async () => {
  const d = db();
  await new Promise<void>((resolve) => { const stop = d.watch(() => { stop(); resolve(); }); });
  assert.ok((await d.listWaiting()).orders.some((o) => o.orderGroup === "d4"));
});
test("a request that never answers fails with TIMEOUT instead of loading forever", async () => {
  assert.equal(await code(withTimeout(new Promise(() => {}), 10)), "TIMEOUT");
  assert.equal(errorCode(new Error("bug")), "UNKNOWN");
  assert.equal(errorCode(new DbError("NO_PERMISSION")), "NO_PERMISSION");
});

test("approved orders: each moves to its next step only; a paid one is not cancelled; done leaves the list", async () => {
  const d = mockOnlineOrders({ delayMs: 0 });
  const p = await d.approved({ sort: "step", descending: false, offset: 0 });
  assert.deepEqual(p.rows.map((o) => o.step), ["preparing", "done", "shipping"]);
  const prep = p.rows[0]!, ready = p.rows[1]!, onWay = p.rows[2]!;
  assert.equal(await code(d.setStep(prep.id, "shipping")), "STATUS_ALREADY_CHANGED");   // not its next step
  await d.setStep(prep.id, "done");
  assert.equal(await code(d.cancelOrder(ready.id, "kitchen closed", false)), "REFUND_FIRST");
  assert.equal(await code(d.cancelOrder(onWay.id, "kitchen closed", false)), "STATUS_ALREADY_CHANGED");
  await d.setStep(onWay.id, "delivered");
  assert.equal((await d.approved({ sort: "bill", descending: false, offset: 0 })).total, 2);
});

// apps/customer/app/order.fresh.test.ts — the order compared with the menu read again just before it is sent
// (order.fresh.ts; review, 2026-12-23). Before, the menu was read once when the page opened: a dish switched off since
// refused the whole order without naming it, and a changed price was billed while the screen showed the old total. Plain
// rules on ids and prices; the hook cannot run in node (it imports .tsx), so its use of them is read from the source.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { menuChanges } from "./order.fresh.ts";

test("nothing changed: the order goes as it is", () => {
  assert.equal(menuChanges([{ id: 1, price: 5000 }, { id: 2, price: 1500 }], [{ id: 2, price: 1500 }, { id: 1, price: 5000 }, { id: 3, price: 900 }]), null);
  assert.equal(menuChanges([], [{ id: 1, price: 5000 }]), null);
});

test("a dish no longer on the menu is named, and so is one whose price is another", () => {
  assert.deepEqual(menuChanges([{ id: 1, price: 5000 }, { id: 2, price: 1500 }, { id: 3, price: 900 }], [{ id: 1, price: 6000 }, { id: 3, price: 900 }]),
    { gone: [2], repriced: [1] });
  assert.deepEqual(menuChanges([{ id: 1, price: 5000 }, { id: 2, price: 1500 }], [{ id: 1, price: 5000, available: true }, { id: 2, price: 1500, available: false }]),
    { gone: [2], repriced: [] }, "a dish marked unavailable is treated as gone");
  assert.deepEqual(menuChanges([{ id: 1, price: 5000 }], []), { gone: [1], repriced: [] }, "the whole menu was taken off");
});

const src = readFileSync(join(import.meta.dirname, "order.logic.ts"), "utf8");

test("the menu is read again before an order is sent, after a dish is refused, and when the page is looked at again", () => {
  const send = src.slice(src.indexOf("const send = useCallback"), src.indexOf("return {", src.indexOf("const send = useCallback")));
  assert.ok(send.indexOf("await menuMoved()") > 0 && send.indexOf("await menuMoved()") < send.indexOf("svc.checkout("), "checked before checkout");
  assert.match(send, /GONE_CODES\.includes\(code\) && await menuMoved\(\)/, "a refused dish: the menu is read again and the dish named");
  assert.match(src, /useOnReturn\([\s\S]*?void menuAgain\(\);/, "back on the page: the menu is read again");
  assert.match(readFileSync(join(import.meta.dirname, "on-return.ts"), "utf8"), /document\.addEventListener\("visibilitychange",/);
  assert.match(src, /const GONE_CODES = \["PRODUCT_UNAVAILABLE", "COST_MISSING", "PRICE_MISSING"\];/);
});

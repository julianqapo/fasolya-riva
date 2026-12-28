// apps/staff/app/(restaurant)/bill/bill.seat-name.test.ts — closing a bill on an app guest's confirmed debt when their
// account name (or typed full name) already belongs to another customer (CUSTOMER_NAME_TAKEN):
//   - "Their full name" stays open after typing clears problem on the first keystroke (before: typing "O" cleared problem
//     and unmounted the input, and Close silently saved a customer named "O");
//   - a second clash on a typed full name, multiple guests, or a stale/unloaded customer list still selects the exact
//     clashing guest (preferring fn_close_debt's debt_request id on DbError);
//   - closing from Payment or Write-off switches back to Debt so the full-name field is visible, while a walk-in new
//     customer clash on findOrAdd stays on the new-customer form.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { DbError } from "@fasolya/services/errors";
import type { DebtRequest } from "@fasolya/services/bills";
import type { Customer } from "@fasolya/services/customers";
import { findClashingGuest, shouldShowSeatName } from "./bill.seat-name.ts";

const req = (id: number, idJoin: number, name: string, status: DebtRequest["status"] = "confirmed"): DebtRequest => ({
  id, idJoin, nickname: name, amount: 10000, status, name: status === "confirmed" ? name : null,
  phone: status === "confirmed" ? "07701234567" : null, askedAt: "2026-12-27T18:00:00Z", answeredAt: "2026-12-27T18:01:00Z",
});
const cust = (id: number, name: string): Customer => ({ id, name, phone: null, note: null, debt: 0, isActive: true });

test("shouldShowSeatName stays true across typing (and clearing back to empty) once a guest clashed", () => {
  const omar = req(101, 7, "Omar");
  const sara = req(102, 8, "Sara");
  assert.equal(shouldShowSeatName(7, {}, {}, omar), false, "hidden before any clash");
  assert.equal(shouldShowSeatName(7, { 7: true }, {}, omar), true, "shown right after CUSTOMER_NAME_TAKEN");
  // typing "O" clears problem in bill.logic.ts, but seatNameNeeded[7] keeps the input open
  assert.equal(shouldShowSeatName(7, { 7: true }, { 7: "O" }, omar), true, "stays open after first keystroke");
  assert.equal(shouldShowSeatName(7, { 7: true }, { 7: "" }, omar), true, "stays open if backspaced empty to retype");
  // switching to another guest who did not clash hides it; switching back restores it
  assert.equal(shouldShowSeatName(8, { 7: true }, { 7: "Omar Saleh" }, sara), false, "hidden on another non-clashing guest");
  assert.equal(shouldShowSeatName(7, { 7: true }, { 7: "Omar Saleh" }, omar), true, "reappears when returning to the clashing guest");
  // taking the request back, pending/denied requests, or deselecting the seat hides it
  assert.equal(shouldShowSeatName(null, { 7: true }, { 7: "Omar Saleh" }, null), false, "hidden when no seat selected");
  assert.equal(shouldShowSeatName(7, { 7: true }, { 7: "Omar Saleh" }, null), false, "hidden when request taken back");
  assert.equal(shouldShowSeatName(7, { 7: true }, { 7: "Omar Saleh" }, req(101, 7, "Omar", "pending")), false, "hidden when pending");
  assert.equal(shouldShowSeatName(7, { 7: true }, { 7: "Omar Saleh" }, req(101, 7, "Omar", "denied")), false, "hidden when denied");
});

test("findClashingGuest prefers the exact debt_request id reported by fn_close_debt", () => {
  const ali = req(101, 7, "Ali");
  const omar = req(102, 8, "Omar");
  // even when Ali already has a business_customer row named "Ali" (so a name scan would hit Ali first) and customers is stale
  const err = new DbError("CUSTOMER_NAME_TAKEN", "another customer has this name", { table: "debt_request", id: 102 });
  assert.equal(findClashingGuest([ali, omar], {}, [cust(1, "Ali")], 7, err), 8, "exact request id wins over name list");
  // also handles a second clash after staff typed a full name that is also taken
  assert.equal(findClashingGuest([ali, omar], { 8: "Omar Ali" }, null, 7, err), 8, "second clash with unloaded customers");
});

test("findClashingGuest falls back to effective name (typed full name or account name) and stale-list fallback", () => {
  const omar = req(101, 7, "Omar");
  const sara = req(102, 8, "Sara");
  const list = [cust(1, "Omar"), cust(2, "Omar Ali"), cust(3, "Sara")];
  // first clash on account name
  assert.equal(findClashingGuest([omar], {}, list, null), 7);
  // second clash when typed full name "Omar Ali" is ALSO taken (before: !seatNames[idJoin] skipped Omar)
  assert.equal(findClashingGuest([omar], { 7: "Omar Ali" }, list, null), 7, "catches second clash on typed full name");
  // once Omar is fixed to "Omar Saleh", moves on to Sara's clash
  assert.equal(findClashingGuest([omar, sara], { 7: "Omar Saleh" }, list, 7), 8, "skips fixed guest and picks next clashing guest");
  // when customers list is unloaded or stale (another tablet just added Omar), never returns null
  assert.equal(findClashingGuest([omar, sara], {}, null, 8), 8, "stale list prefers current confirmed seat");
  assert.equal(findClashingGuest([omar, sara], { 7: "Omar Saleh" }, [], null), 8, "stale list prefers confirmed guest without typed name");
  assert.equal(findClashingGuest([omar], { 7: "Omar Ali" }, [], null), 7, "stale list still returns the confirmed guest");
  // ignores non-confirmed requests
  assert.equal(findClashingGuest([req(101, 7, "Omar", "pending")], {}, list, 7), null);
});

test("Bill Close window reveals Their full name via seatNeedsName (not problem) and handles tab switch + walk-in separation", () => {
  const windows = readFileSync(join(import.meta.dirname, "bill.windows.tsx"), "utf8");
  const logic = readFileSync(join(import.meta.dirname, "bill.logic.ts"), "utf8");
  assert.doesNotMatch(windows, /show=\{s\.seat !== null && s\.problem === "CUSTOMER_NAME_TAKEN"\}/,
    "the old condition unmounted the input on the first keystroke");
  assert.match(windows, /<Reveal show=\{s\.seatNeedsName\} gap=\{0\}>[\s\S]*close\.seat_name/,
    "Their full name stays revealed via seatNeedsName");
  const close = logic.slice(logic.indexOf("const closeBill = useCallback"), logic.indexOf("}, [bill, unread, still, way"));
  assert.match(close, /let inCloseRpc = false;[\s\S]*inCloseRpc = true;\s*const handed = await withTimeout\(db\.bills\.close\(/,
    "tracks whether CUSTOMER_NAME_TAKEN came from close_bill vs walk-in findOrAdd");
  assert.match(close, /if \(inCloseRpc\) \{[\s\S]*findClashingGuest\([\s\S]*setSeatNameNeeded\([\s\S]*setSeatState\(clashJoin\); setCustomer\(null\); setWay\("debt"\);/,
    "switches to Debt on the clashing guest and marks seatNameNeeded");
  const remove = logic.slice(logic.indexOf("const removeDebt = useCallback"), logic.indexOf("const shownCustomers = useMemo"));
  assert.match(remove, /setSeatNameNeeded\(/, "taking a debt request back clears its seatNameNeeded state");
});

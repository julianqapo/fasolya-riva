// shared/services/mock/bookings.test.ts — the pretend bookings answer like list_bookings and the booking functions.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockBookings } from "./bookings.ts";
import { errorCode } from "../errors.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);

test("a day's bookings, the people still to come; a request key counts once", async () => {
  const d = mockBookings();
  const today = await d.page({ day: "today", sort: "when", descending: false, offset: 0 });
  assert.equal(today.total, 1);
  assert.equal(today.toCome, 6);
  const at = new Date(); at.setHours(23, 0, 0, 0);
  const b = { idPlace: null, at, people: 2, name: "Noor", phone: "", note: "" };
  await d.create("k1", b); await d.create("k1", b);
  assert.equal((await d.page({ day: "today", sort: "when", descending: false, offset: 0 })).total, 2);
  assert.equal(await code(d.create("k2", { ...b, name: "", phone: "" })), "INVALID_VALUE");
});

test("a deposit bill still open stops a cancel; a taken table stops arrival; only a waiting booking changes", async () => {
  const d = mockBookings();
  const aram = (await d.page({ day: "today", sort: "when", descending: false, offset: 0 })).rows[0]!;
  assert.equal(await code(d.cancel(aram.id, "cancelled", "")), "BOOKING_BILL_OPEN");
  assert.equal(await code(d.arrived(aram.id, 1)), "PLACE_TAKEN");
  await d.arrived(aram.id, 2);
  assert.equal(await code(d.arrived(aram.id, 2)), "BOOKING_NOT_PENDING");
  const dara = (await d.page({ day: "tomorrow", sort: "when", descending: false, offset: 0 })).rows[0]!;
  await d.cancel(dara.id, "no_show", "");
  assert.equal((await d.page({ day: "tomorrow", sort: "when", descending: false, offset: 0 })).toCome, 0);
});

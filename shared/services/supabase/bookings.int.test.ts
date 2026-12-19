// shared/services/supabase/bookings.int.test.ts — the Bookings service on real rows (NO DUMMY DATA RULE): Riva's waiter takes
// bookings for tomorrow on the development shop PC database and follows each to its end as a real evening does: one
// arrives and is seated (the table must be free), one opened a deposit bill by mistake and cancels, one never comes. Each
// run makes its own bookings and ends every one of them, and closes the bills it opened. Skipped without the development
// database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabaseBookings } from "./bookings.ts";
import { supabaseBills } from "./bills.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import type { BookingInput, BookingsDb, Booking } from "../bookings.ts";
import type { BillsDb } from "../bills.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const TABLE = 90;   // the test's own table, made once by the owner and kept, like a real table
let dev: DevServer, bookings: BookingsDb, bills: BillsDb, adam: BookingsDb, idPlace = 0;
const at = new Date(Date.now() + 26 * 3600_000);   // tomorrow or the day after in Baghdad: both pages are read
const input = (name: string, people: number): BookingInput => ({ idPlace: null, at, people, name, phone: "", note: "" });
/** The booking and the page that holds it (tomorrow or later, by the hour the test runs in Baghdad). */
const look = async (id: number, db = bookings): Promise<{ booking: Booking; day: "tomorrow" | "later" } | undefined> => {
  for (const day of ["tomorrow", "later"] as const)
    for (let offset = 0; ; offset += 50) {
      const p = await db.page({ day, sort: "when", descending: false, offset });
      const booking = p.rows.find((r) => r.id === id);
      if (booking) return { booking, day };
      if (p.rows.length < 50) break;
    }
  return undefined;
};
const find = async (id: number, db = bookings) => (await look(id, db))?.booking;
const closeOpenBillAt = async (place: number) => {
  for (const b of (await bills.floor()).bills.filter((x) => x.idPlace === place)) await bills.close(newRequestKey(), b.id, { way: "none", refundIdCurrency: (await bills.floor()).base.id });
};

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  const waiter = await dev.waiter("riva");
  bookings = supabaseBookings(waiter, () => {});
  bills = supabaseBills(waiter, () => {});
  adam = supabaseBookings(await dev.owner(2), () => {});
  const owner = supabaseBills(await dev.owner(1), () => {});
  idPlace = (await owner.floor()).places.find((p) => p.number === TABLE)?.id ?? await owner.addPlace(newRequestKey(), TABLE, null);
  await closeOpenBillAt(idPlace);   // a run that stopped halfway left the table taken
});
after(async () => { if (!skip) await dev.close(); });

test("a booking: saved once for one request key, a name or a phone needed, changed while it waits, never seen by Adam", { skip }, async () => {
  assert.equal(await code(bookings.create(newRequestKey(), { ...input("", 2) })), "INVALID_VALUE");
  const key = newRequestKey();
  const id = await bookings.create(key, input("Noor", 2));
  assert.equal(await bookings.create(key, input("Noor", 2)), id, "a Try again saves nothing twice");
  await bookings.update(id, input("Noor", 3));
  assert.equal((await find(id))!.people, 3);
  assert.equal(await find(id, adam), undefined);
  const { places, base } = await bookings.setup();
  assert.ok(places.some((p) => p.id === idPlace) && base.isBase);
  // a deposit bill was opened for them; they arrive, and it moves to the table, which another bill holds until it closes
  const deposit = await bookings.depositBill(id);
  const other = await bills.openBill(newRequestKey(), idPlace, "on_site");
  assert.equal(await code(bookings.arrived(id, idPlace)), "PLACE_TAKEN");
  await bills.close(newRequestKey(), other, { way: "none", refundIdCurrency: (await bills.floor()).base.id });
  await bookings.arrived(id, idPlace);
  const seated = (await find(id))!;
  assert.equal(seated.status, "arrived");
  assert.equal((await bills.floor()).bills.find((b) => b.idPlace === idPlace)?.id, deposit, "their deposit bill is the table's bill");
  assert.equal(await code(bookings.arrived(id, idPlace)), "BOOKING_NOT_PENDING");
  assert.equal(await code(bookings.update(id, input("Noor", 4))), "BOOKING_NOT_PENDING");
  await closeOpenBillAt(idPlace);   // they leave without ordering
});

test("a deposit bill opened by mistake stops the cancel; closing it ends the booking; a no-show leaves the people to come", { skip }, async () => {
  const id = await bookings.create(newRequestKey(), input("Aram", 4));
  const bill = await bookings.depositBill(id);
  assert.equal(await bookings.depositBill(id), bill, "the same bill the second time");
  assert.equal(await code(bookings.cancel(id, "cancelled", "")), "BOOKING_BILL_OPEN");
  await bills.close(newRequestKey(), bill, { way: "none", refundIdCurrency: (await bills.floor()).base.id });
  // BOOKING ENDS WITH ITS BILL RULE (2026-12-10): its bill closed before its time, so the booking is cancelled with it
  assert.equal((await find(id))!.status, "cancelled", "closing the deposit bill ended the booking");
  assert.equal(await code(bookings.cancel(id, "cancelled", "")), "BOOKING_NOT_PENDING");

  const dara = await bookings.create(newRequestKey(), input("Dara", 5));
  const { day } = (await look(dara))!;
  const toCome = async () => (await bookings.page({ day, sort: "when", descending: false, offset: 0 })).toCome;
  const before = await toCome();
  await bookings.cancel(dara, "no_show", "");
  assert.equal(await toCome(), before - 5);
});

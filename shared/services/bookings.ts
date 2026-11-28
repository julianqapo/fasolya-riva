// shared/services/bookings.ts — what the Bookings page needs from the database: a day's bookings with their place and
// deposit bill (booking, read through list_bookings), the places and the base currency, and the functions that change them
// (create_booking, update_booking, cancel_booking, mark_booking_arrived, open_booking_bill; permission take_orders). A
// deposit is a payment on the booking's own bill (BOOKING DEPOSIT RULE): open_booking_bill, then record_payment. The page
// knows only this interface.
import type { Currency, Place } from "./bills.ts";

export type BookingStatus = "pending" | "arrived" | "cancelled" | "no_show";
/** A booking. `deposit`: what was paid on its bill (base currency); `billOpen`: its bill is still open (a booking with an
 *  open bill is cancelled only after that bill is settled: BOOKING_BILL_OPEN). */
export type Booking = { id: number; idPlace: number | null; placeNumber: number | null; at: Date; name: string | null; phone: string | null;
  people: number | null; status: BookingStatus; note: string | null; idBill: number | null; deposit: number; billOpen: boolean };
export type BookingDay = "today" | "tomorrow" | "later";
export type BookingSort = "when" | "name" | "people" | "place";
export type BookingQuery = { day: BookingDay; sort: BookingSort; descending: boolean; offset: number };
/** One page: up to 50 bookings, how many the day has, and the people its waiting bookings bring. */
export type BookingPage = { rows: Booking[]; total: number; toCome: number };
/** What staff type for a booking (MINIMUM INPUT RULE: never a staff id, a status or a price). */
export type BookingInput = { idPlace: number | null; at: Date; people: number; name: string; phone: string; note: string };

/** The page list_bookings answers, from every booking of the day: for the pretend service and its tests. */
export function bookingPage(all: Booking[], q: BookingQuery): BookingPage {
  const key = (b: Booking): string | number | null =>
    ({ when: b.at.getTime(), name: b.name || b.phone || null, people: b.people, place: b.placeNumber })[q.sort];
  const sorted = [...all].sort((a, b) => {
    const ka = key(a), kb = key(b);
    if (ka === null || kb === null) return ka === kb ? a.at.getTime() - b.at.getTime() || a.id - b.id : ka === null ? 1 : -1;
    const c = typeof ka === "number" ? ka - (kb as number) : String(ka).localeCompare(String(kb));
    return c !== 0 ? (q.descending ? -c : c) : a.at.getTime() - b.at.getTime() || a.id - b.id;
  });
  return { rows: sorted.slice(q.offset, q.offset + 50), total: all.length,
    toCome: all.filter((b) => b.status === "pending").reduce((n, b) => n + (b.people ?? 0), 0) };
}

export interface BookingsDb {
  /** One page of a day's bookings, sorted and counted by the database (list_bookings, TABLE READ RULE). */
  page(q: BookingQuery): Promise<BookingPage>;
  /** The places in use, and the base currency (a deposit is paid in it). */
  setup(): Promise<{ places: Place[]; base: Currency }>;
  /** Errors: NO_PERMISSION, INVALID_VALUE (a time, people and a name or phone), NOT_FOUND (a place removed), BOOKING_OVERLAP. */
  create(requestKey: string, b: BookingInput): Promise<number>;
  /** Errors: as create, and BOOKING_NOT_PENDING (it arrived or was cancelled on another device). */
  update(id: number, b: BookingInput): Promise<void>;
  /** Cancelled or a no-show. Errors: BOOKING_NOT_PENDING, BOOKING_BILL_OPEN (settle its deposit bill first). */
  cancel(id: number, status: "cancelled" | "no_show", note: string): Promise<void>;
  /** They arrived: seated at the place picked (null for none); an open deposit bill becomes their bill.
   *  Errors: BOOKING_NOT_PENDING, PLACE_UNAVAILABLE, PLACE_TAKEN. */
  arrived(id: number, idPlace: number | null): Promise<void>;
  /** The booking's deposit bill (opened the first time, the same one after). Errors: BOOKING_NOT_PENDING. */
  depositBill(id: number): Promise<number>;
}

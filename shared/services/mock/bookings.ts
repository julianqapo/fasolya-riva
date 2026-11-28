// shared/services/mock/bookings.ts — pretend bookings, so the Bookings page's logic can be tested with no database
// (CLAUDE.md section 5). It answers like the booking functions: only a waiting booking changes (BOOKING_NOT_PENDING), one
// with an open deposit bill is not cancelled (BOOKING_BILL_OPEN), a taken place is refused on arrival (PLACE_TAKEN), a
// request key counts once.
import { DbError } from "../errors.ts";
import type { Currency, Place } from "../bills.ts";
import { bookingPage, type Booking, type BookingsDb } from "../bookings.ts";

const IQD: Currency = { id: 1, code: "IQD", symbol: "د.ع", decimals: 0, isBase: true };

export function mockBookings({ now = () => Date.now() }: { now?: () => number } = {}): BookingsDb {
  const places: Place[] = [{ id: 1, number: 4, label: null, available: true }, { id: 2, number: 7, label: null, available: true }];
  const taken = new Set([1]);   // table 4 has an open bill
  const at = (days: number, h: number) => { const d = new Date(now()); d.setHours(0, 0, 0, 0); d.setDate(d.getDate() + days); d.setHours(h); return d; };
  let seq = 100;
  const keys = new Map<string, number>();
  const list: Booking[] = [
    { id: ++seq, idPlace: 2, placeNumber: 7, at: at(0, 21), name: "Aram", phone: null, people: 6, status: "pending", note: null, idBill: 900, deposit: 20000, billOpen: true },
    { id: ++seq, idPlace: null, placeNumber: null, at: at(1, 20), name: "Dara", phone: "0750", people: 8, status: "pending", note: null, idBill: null, deposit: 0, billOpen: false },
  ];
  const day = (b: Booking, d: string) => { const n = Math.floor((b.at.getTime() - at(0, 0).getTime()) / 86_400_000); return d === "today" ? n === 0 : d === "tomorrow" ? n === 1 : n >= 2; };
  const pending = (id: number) => { const b = list.find((x) => x.id === id); if (!b) throw new DbError("NOT_FOUND"); if (b.status !== "pending") throw new DbError("BOOKING_NOT_PENDING"); return b; };
  const check = (b: { people: number; name: string; phone: string; idPlace: number | null }) => {
    if (!(b.people > 0) || (!b.name.trim() && !b.phone.trim())) throw new DbError("INVALID_VALUE");
    if (b.idPlace !== null && !places.some((p) => p.id === b.idPlace)) throw new DbError("NOT_FOUND");
  };
  return {
    page: async (q) => bookingPage(list.filter((b) => day(b, q.day)).map((b) => ({ ...b })), q),
    setup: async () => ({ places, base: IQD }),
    create: async (key, b) => {
      if (keys.has(key)) return keys.get(key)!;
      check(b);
      const id = ++seq;
      list.push({ id, idPlace: b.idPlace, placeNumber: places.find((p) => p.id === b.idPlace)?.number ?? null, at: b.at, name: b.name.trim() || null,
        phone: b.phone.trim() || null, people: b.people, status: "pending", note: b.note.trim() || null, idBill: null, deposit: 0, billOpen: false });
      keys.set(key, id); return id;
    },
    update: async (id, b) => { const x = pending(id); check(b); Object.assign(x, { idPlace: b.idPlace, at: b.at, people: b.people, name: b.name.trim() || null }); },
    cancel: async (id, status) => { const x = pending(id); if (x.billOpen) throw new DbError("BOOKING_BILL_OPEN"); x.status = status; },
    arrived: async (id, idPlace) => { const x = pending(id); if (idPlace !== null && taken.has(idPlace)) throw new DbError("PLACE_TAKEN"); x.status = "arrived"; },
    depositBill: async (id) => { const x = pending(id); x.idBill ??= ++seq; x.billOpen = true; return x.idBill; },
  };
}

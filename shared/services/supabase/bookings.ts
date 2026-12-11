// shared/services/supabase/bookings.ts — the Bookings service on the cloud: a day's bookings through list_bookings (sorted
// and paged by the database), the places and base currency (their read policies limit them to the login's business), and
// changes only through the booking functions (RPC ONLY RULE).
import type { SupabaseClient } from "@supabase/supabase-js";
import type { BookingsDb, BookingStatus } from "../bookings.ts";
import { caller } from "./rpc.ts";
import { allPages, PAGE } from "./pages.ts";
import { watchTables } from "./live.ts";

const args = (b: { idPlace: number | null; at: Date; people: number; name: string; phone: string; note: string }) => ({
  p_id_place: b.idPlace, p_booked_for: b.at.toISOString(), p_people_count: b.people, p_booker_name: b.name.trim() || null,
  p_booker_phone: b.phone.trim() || null, p_departure_at: null, p_note: b.note.trim() || null });

export function supabaseBookings(client: SupabaseClient, onLoginGone: (code: string) => void): BookingsDb {
  const { call, rows } = caller(client, onLoginGone);
  return {
    async page(q) {
      const r = await call<{ rows: { id: number; id_place: number | null; place_number: number | null; booked_for: string; booker_name: string | null;
        booker_phone: string | null; people_count: number | null; status: BookingStatus; note: string | null; id_bill: number | null;
        deposit: number | string; bill_open: boolean }[]; total: number; to_come: number | string }>("list_bookings",
        { p_day: q.day, p_sort: q.sort, p_descending: q.descending, p_offset: q.offset });
      return { total: r.total, toCome: Number(r.to_come), rows: r.rows.map((b) => ({ id: b.id, idPlace: b.id_place, placeNumber: b.place_number,
        at: new Date(b.booked_for), name: b.booker_name, phone: b.booker_phone, people: b.people_count, status: b.status, note: b.note,
        idBill: b.id_bill, deposit: Number(b.deposit), billOpen: b.bill_open })) };
    },
    async setup() {
      const [places, cur] = await Promise.all([
        allPages((from) => rows<{ id: number; number: number; characters: string | null; status: string }[]>(client.from("place").select("id, number, characters, status")
          .eq("is_deleted", false).order("number").order("id").range(from, from + PAGE - 1))),
        rows<{ id: number; code: string; symbol: string }[]>(client.from("currency").select("id, code, symbol")
          .eq("is_base", true).limit(1)),
      ]);
      const c = cur[0]!;
      return { places: places.map((p) => ({ id: p.id, number: p.number, label: p.characters, available: p.status === "available" })),
        base: { id: c.id, code: c.code, symbol: c.symbol, isBase: true } };
    },
    async create(requestKey, b) { return (await call<{ id: number }>("create_booking", { p_request_key: requestKey, ...args(b) })).id; },
    async update(id, b) { await call("update_booking", { p_id_booking: id, ...args(b) }); },
    async cancel(id, status, note) { await call("cancel_booking", { p_id_booking: id, p_status: status, p_note: note.trim() || null }); },
    async arrived(id, idPlace) { await call("mark_booking_arrived", { p_id_booking: id, p_id_place: idPlace }); },
    async depositBill(id) { return (await call<{ id: number }>("open_booking_bill", { p_id_booking: id })).id; },
    watch: (onChange) => watchTables(client, "bookings", ["booking"], onChange),
  };
}

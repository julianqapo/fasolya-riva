// shared/services/supabase/history.ts — the Reservation history service on the cloud (and the shop PC, which answers the same
// paths): the bills through list_bill_history (filtered, sorted and paged by the database), who joined them through
// list_bill_guests (on a hybrid shop PC the PC passes it on: shop-pc/server/src/cloud/history.ts).
import type { SupabaseClient } from "@supabase/supabase-js";
import type { OrderType } from "../online-orders.ts";
import type { HistoryDb } from "../history.ts";
import { caller } from "./rpc.ts";

type GuestsRow = { named: number[]; guests: { id_reservation: number; nicknames: (string | null)[] }[] };

export function supabaseHistory(client: SupabaseClient, onLoginGone: (code: string) => void): HistoryDb {
  const { call } = caller(client, onLoginGone);
  return {
    async page(q) {
      const r = await call<{ rows: { id: number; opened_at: string; closed_at: string | null; is_closed: boolean; order_type: OrderType;
        place_number: number | null; place_characters: string | null; final_total: number | string; owed: number | string; debtors: string[] }[];
        total: number }>("list_bill_history", { p_from: q.from, p_to: q.to, p_status: q.status, p_amount_from: q.amountFrom, p_amount_to: q.amountTo,
        p_id_product: q.idProduct, p_name: q.name, p_bills: q.bills, p_sort: q.sort, p_descending: q.descending, p_offset: q.offset,
        p_id_reservation: q.bill });
      return { total: r.total, rows: r.rows.map((b) => ({ id: b.id, openedAt: new Date(b.opened_at), closedAt: b.closed_at ? new Date(b.closed_at) : null,
        isClosed: b.is_closed, orderType: b.order_type, placeNumber: b.place_number, placeCharacters: b.place_characters,
        finalTotal: Number(b.final_total), owed: Number(b.owed), debtors: b.debtors })) };
    },
    async guests(name, ids) {
      const r = await call<GuestsRow>("list_bill_guests",
        { p_name: name, p_ids: ids });
      return { named: r.named, guests: new Map(r.guests.map((g) => [g.id_reservation, g.nicknames])) };
    },
  };
}

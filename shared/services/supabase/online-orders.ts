// shared/services/supabase/online-orders.ts — the Online orders service on the cloud: reads the waiting app orders
// (reservation_order_pending, its RLS lets staff with online_orders and the owner read them, DELIVERY READ RULE),
// answers them through approve_online_order_cloud, and hears new ones through Realtime; the approved orders on their way
// through list_app_orders, moved through set_order_status and cancel_online_order. The business always comes from
// the login (RLS, the function), never from this code.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { OnlineOrdersDb, OrderType, WaitingOrder } from "../online-orders.ts";
import type { LocalText } from "../text.ts";
import { DbError, withTimeout } from "../errors.ts";
import { toDbError } from "./errors.ts";

const EXPIRES_AFTER_MS = 30 * 60_000;   // WAITING ORDER TIMEOUT RULE

type Row = {
  id: number; order_group: string; order_type: OrderType; quantity: number | string; price_shown: number | string;
  note: string | null; delivery_phone: string | null; delivery_address: string | null; created_at: string;
  id_customer: string | null; product: { name: LocalText } | null;
  bill: { place: { number: number | string } | null } | null;
  id_reservation: number | null; id_reservation_gifter: number | null;
  is_gift_wish: boolean; id_customer_gifter: string | null; gifter_bill: { place: { number: number | string } | null } | null;
};

export function supabaseOnlineOrders(client: SupabaseClient, onLoginGone: (code: string) => void): OnlineOrdersDb {
  // a login that is no longer valid (expired, password changed: STAFF TOKEN RULE) signs this device out
  const fail = (e: unknown) => {
    const err = e instanceof DbError ? e : toDbError(e as never);
    if (err.code === "LOGIN_AGAIN" || err.code === "STAFF_INACTIVE") onLoginGone(err.code);
    return err;
  };

  return {
    async listWaiting() {
      const [rows, currency] = await Promise.all([
        client.from("reservation_order_pending")
          .select("id, order_group, order_type, quantity, price_shown, note, delivery_phone, delivery_address, created_at, id_customer," +
            " id_reservation, id_reservation_gifter, is_gift_wish, id_customer_gifter, product:product!reservation_order_pending_product_fkey(name)," +
            " bill:reservation!reservation_order_pending_bill_fkey(place(number))," +
            " gifter_bill:reservation!reservation_order_pending_gifter_bill_fkey(place(number))")
          // a wish waits for staff only once someone gifted it (GIFT WISH RULE, step 4); before that it is not an order
          .eq("status", "pending").or("is_gift_wish.eq.false,id_customer_gifter.not.is.null").order("created_at").order("id"),
        client.from("currency").select("code, decimal_places").eq("is_base", true).maybeSingle(),
      ]);
      if (rows.error) throw fail(rows.error);
      if (currency.error) throw fail(currency.error);
      const data = rows.data as unknown as Row[];

      // the customers' nicknames, never their names (CUSTOMER NAME READ RULE: staff may read only id, nickname, …; 0054),
      // for the customers with an order waiting at their business (customer_staff_read). No nickname: the page says "App customer"
      // (a gift's giver too: they sit here, customer_staff_read's join rule)
      const ids = [...new Set(data.flatMap((r) => [r.id_customer, r.id_customer_gifter]).filter((x): x is string => !!x))];
      const names = new Map<string, string>();
      if (ids.length) {
        const c = await client.from("customer").select("id, nickname").in("id", ids);
        if (c.error) throw fail(c.error);
        for (const x of c.data) names.set(x.id, x.nickname ?? "");
      }

      const orders = new Map<string, WaitingOrder>();
      for (const r of data) {
        let o = orders.get(r.order_group);
        if (!o) {
          const createdAt = new Date(r.created_at);
          o = { orderGroup: r.order_group, orderType: r.order_type, customerName: names.get(r.id_customer ?? "") ?? "",
            phone: r.delivery_phone, address: r.delivery_address, table: r.bill?.place ? String(r.bill.place.number) : null,
            idBill: r.id_reservation,
            createdAt, expiresAt: r.is_gift_wish ? null : new Date(createdAt.getTime() + EXPIRES_AFTER_MS),
            gift: r.is_gift_wish ? { from: names.get(r.id_customer_gifter ?? "") ?? "",
              fromTable: r.gifter_bill?.place ? String(r.gifter_bill.place.number) : null, fromBill: Number(r.id_reservation_gifter) } : null, lines: [] };
          orders.set(r.order_group, o);
        }
        o.lines.push({ id: r.id, product: r.product?.name ?? {}, quantity: Number(r.quantity), priceShown: Number(r.price_shown), note: r.note });
      }
      return {
        currency: { code: currency.data?.code ?? "IQD", decimals: currency.data?.decimal_places ?? 0 },
        orders: [...orders.values()],
      };
    },

    async approve(orderGroup, rejected) {
      const { data, error } = await withTimeout(Promise.resolve(client.rpc("approve_online_order_cloud",
        { p_order_group: orderGroup, p_rejected: rejected.map((r) => ({ id: r.id, reason: r.reason })) })));
      if (error) throw fail(error);
      return { idReservation: (data as { id_reservation: number | null }).id_reservation ?? null };
    },

    async approved(q) {
      const r = await withTimeout(Promise.resolve(client.rpc("list_app_orders", { p_sort: q.sort, p_descending: q.descending, p_offset: q.offset })));
      if (r.error) throw fail(r.error);
      const d = r.data as { rows: { id: number; id_reservation: number; order_type: "takeaway" | "delivery"; status: "preparing" | "done" | "shipping"; since: string;
        id_customer: string | null; delivery_phone: string | null; delivery_address: string | null; final_total: number | string; paid: number | string }[]; total: number };
      // the customers' nicknames, as for the waiting orders (CUSTOMER NAME READ RULE; customer_staff_read)
      const ids = [...new Set(d.rows.map((x) => x.id_customer).filter((x): x is string => !!x))];
      const names = new Map<string, string>();
      if (ids.length) {
        const c = await client.from("customer").select("id, nickname").in("id", ids);
        if (c.error) throw fail(c.error);
        for (const x of c.data) names.set(x.id, x.nickname ?? "");
      }
      return { total: d.total, rows: d.rows.map((x) => ({ id: x.id, idBill: x.id_reservation, orderType: x.order_type, step: x.status, since: new Date(x.since),
        customer: (x.id_customer && names.get(x.id_customer)) || null, phone: x.delivery_phone, address: x.delivery_address,
        total: Number(x.final_total), paid: Number(x.paid) })) };
    },
    async setStep(id, step) {
      const { error } = await withTimeout(Promise.resolve(client.rpc("set_order_status", { p_id_customer_order_tracking: id, p_status: step })));
      if (error) throw fail(error);
    },
    async cancelOrder(id, reason, wasted) {
      const { error } = await withTimeout(Promise.resolve(client.rpc("cancel_online_order", { p_id_customer_order_tracking: id, p_reason: reason.trim(),
        p_is_wasted: wasted })));
      if (error) throw fail(error);
    },
    watch(onChange) {
      // one channel per page: any insert or change of this business's waiting orders (RLS limits what Realtime sends)
      const channel = client.channel(`online-orders-${Math.random().toString(36).slice(2)}`)
        .on("postgres_changes", { event: "*", schema: "public", table: "reservation_order_pending" }, () => onChange())
        .subscribe();
      return () => { void client.removeChannel(channel); };
    },
  };
}

// shared/services/supabase/bills.ts — the Floor, Bill and Kitchen pages' service on the cloud: reads places, open bills,
// a bill's items, discount and money rows (their staff read policies limit every row to the login's business), and
// changes them only through the database functions (RPC ONLY RULE). Money is never sent as a price or a total: only
// what was handed over (MINIMUM INPUT RULE).
import { businessZone, startOfDay } from "../zone.ts";
import type { SupabaseClient } from "@supabase/supabase-js";
import { lineAmount, type BillMoney, type BillsDb, type Currency, type DebtRequest, type Handed, type KitchenLine, type Place } from "../bills.ts";
import type { OrderType } from "../online-orders.ts";
import type { LocalText } from "../text.ts";
import { watchTables } from "./live.ts";
import { allPages, PAGE } from "./pages.ts";
import { caller } from "./rpc.ts";
import { readCurrencies } from "./currencies.ts";

type StaffName = { username: string | null; is_admin: boolean };
type PlaceRow = { id: number; number: number; characters: string | null; status: string };
type BillRow = { id: number; id_place: number | null; order_type: OrderType; total: number | string; final_total: number | string;
  paid: number | string; is_discharged: boolean; created_at: string };

const place = (p: PlaceRow): Place => ({ id: p.id, number: p.number, label: p.characters, available: p.status === "available" });
const one = <T,>(v: T | T[] | null): T | null => (Array.isArray(v) ? v[0] ?? null : v);
/** SPLIT-PRINTING RULE: a sale taken from two batches is a parent row (the first batch's part) and a child row per other
 *  batch. Staff see one line with the full quantity: each child's quantity is added to its parent and the child is dropped.
 *  Why: the parent alone showed "Cola × 3" for 9 colas the bill charges (0249 does the same for the kitchen ticket). */
/** The money handed back as the database answers it (refund_money: {amount, id_currency}, REFUND CURRENCY RULE), or null
 *  when none went back. */
export const handedOf = (raw: unknown): Handed | null => {
  const h = raw as { amount?: number | string; id_currency?: number } | null | undefined;
  return h && h.amount !== undefined && h.id_currency !== undefined ? { amount: Number(h.amount), idCurrency: Number(h.id_currency) } : null;
};

export function fullLines<T extends { id: number; parent_order_id: number | null; quantity: number | string; price_sell?: number | string }>(rows: T[]): (T & { line_total?: number })[] {
  const parents = new Map(rows.filter((r) => r.parent_order_id === null).map((r) => [r.id, {
    ...r, quantity: Number(r.quantity),
    ...(r.price_sell !== undefined ? { line_total: lineAmount(r.quantity, r.price_sell) } : {}),
  }]));
  for (const c of rows) {
    const p = c.parent_order_id === null ? undefined : parents.get(c.parent_order_id);
    if (!p) continue;
    p.quantity = Math.round((p.quantity + Number(c.quantity)) * 1000) / 1000;   // quantities have at most 3 decimals
    // sum each batch row's rounded subtotal so a split fractional line matches reservation.total and printed receipts
    if (p.line_total !== undefined && c.price_sell !== undefined) {
      p.line_total = Math.round((p.line_total + lineAmount(c.quantity, c.price_sell)) * 1000) / 1000;
    }
  }
  return [...parents.values()];
}

export function supabaseBills(client: SupabaseClient, onLoginGone: (code: string) => void): BillsDb {
  const { call, rows } = caller(client, onLoginGone);
  const currencies = () => readCurrencies(client, rows);   // all: to show any row; on: to offer for new money

  return {
    async floor() {
      const end = startOfDay(new Date(), businessZone(), 1);   // the end of today on the business's own clock (zone.ts)
      const [places, bills, { all: cur }, bookings] = await Promise.all([
        allPages((from) => rows<PlaceRow[]>(client.from("place").select("id, number, characters, status").eq("is_deleted", false).order("number").order("id").range(from, from + PAGE - 1))),
        allPages((from) => rows<(BillRow & { bill_requested_at: string | null })[]>(client.from("reservation")
          .select("id, id_place, order_type, total, final_total, paid, is_discharged, created_at, bill_requested_at")
          .eq("is_discharged", false).order("created_at").order("id").range(from, from + PAGE - 1))),
        currencies(),
        // each table's bookings still waiting from now to the end of today: the Floor shows the first as "Reserved 21:00"
        allPages((from) => rows<{ id_place: number; booked_for: string; people_count: number | null }[]>(client.from("booking")
          .select("id_place, booked_for, people_count").eq("status", "pending").gte("booked_for", new Date().toISOString())
          .lt("booked_for", end.toISOString()).order("booked_for").order("id").range(from, from + PAGE - 1))),
      ]);
      return {
        base: cur.find((c) => c.isBase) ?? cur[0],
        places: places.map(place),
        bills: bills.map((b) => ({ id: b.id, idPlace: b.id_place, orderType: b.order_type, finalTotal: Number(b.final_total),
          paid: Number(b.paid), createdAt: new Date(b.created_at), billRequestedAt: b.bill_requested_at ? new Date(b.bill_requested_at) : null })),
        bookings: bookings.map((k) => ({ idPlace: k.id_place, at: new Date(k.booked_for), people: k.people_count })),
      };
    },
    async addPlace(requestKey, number, label) {
      return (await call<{ id: number }>("create_place", { p_request_key: requestKey, p_number: number, p_characters: label })).id;
    },
    async updatePlace(p, next) {
      await call("update_place", { p_id_place: p.id, p_number: next.number, p_characters: next.label,
        p_status: next.available ? "available" : "not_available", p_is_deleted: next.removed });
    },
    async requestBill(idBill, requested) { await call("set_bill_request", { p_id_reservation: idBill, p_requested: requested }); },
    async printBill(idBill) { return (await call<{ kind: "bill" | "receipt" }>("print_bill_again", { p_id_reservation: idBill })).kind; },
    async moveBill(idBill, idPlace) { await call("move_bill", { p_id_reservation: idBill, p_id_place: idPlace }); },
    async openBill(requestKey, idPlace, type) {
      return (await call<{ id_reservation: number }>("open_bill", { p_request_key: requestKey, p_id_place: idPlace, p_order_type: type })).id_reservation;
    },
    async bill(id) {
      const [bill, lines, money, discount, { all: cur, on }, rates] = await Promise.all([
        rows<(BillRow & { bill_requested_at: string | null; join_token: string; place: PlaceRow | PlaceRow[] | null })>(client.from("reservation")
          .select("id, id_place, order_type, total, final_total, paid, is_discharged, created_at, bill_requested_at, join_token, place:place!reservation_place_fkey(id, number, characters, status)")
          .eq("id", id).single()),
        allPages((from) => rows<{ id: number; parent_order_id: number | null; id_product: number; quantity: number | string; price_sell: number | string; note: string | null;
          is_done: boolean; created_at: string; product: { name: LocalText } | { name: LocalText }[] | null; staff: StaffName | StaffName[] | null }[]>(client.from("reservation_order")
          .select("id, parent_order_id, id_product, quantity, price_sell, note, is_done, created_at, product:product!reservation_order_product_fkey(name), staff:staff!reservation_order_staff_fkey(username, is_admin)")
          .eq("id_reservation", id).eq("is_deleted", false).order("id").range(from, from + PAGE - 1))).then(fullLines),
        allPages((from) => rows<{ id: number; type: string; payment_method: string | null; amount: number | string; id_currency: number; exchange_rate: string; is_change: boolean;
          id_payment_transaction: number | null; id_reversed_transaction: number | null; created_at: string; amount_in_base_currency: number | string;
          id_business_customer: number | null; note: string | null; customer: { name: string } | { name: string }[] | null }[]>(client.from("reservation_transaction")
          .select("id, type, payment_method, amount, id_currency, exchange_rate::text, is_change, id_payment_transaction, id_reversed_transaction, created_at, amount_in_base_currency, id_business_customer, note, customer:business_customer!reservation_transaction_customer_fkey(name)")
          .eq("id_reservation", id).order("id").range(from, from + PAGE - 1))),
        rows<{ type: "amount" | "percent"; value: number | string } | null>(client.from("reservation_discount")
          .select("type, value").eq("id_reservation", id).maybeSingle()),
        currencies(),
        // the owner's rates to the base (fn_current_rate reads the same rows); staff may read them
        allPages((from) => rows<{ id_currency_from: number; id_currency_to: number; rate: string }[]>(client.from("exchange_rate")
          .select("id_currency_from, id_currency_to, rate::text")
          .order("id_currency_from").order("id_currency_to").range(from, from + PAGE - 1))),
      ]);
      const base = cur.find((c) => c.isBase) ?? cur[0];
      const reversed = new Set(money.map((m) => m.id_reversed_transaction).filter((x): x is number => x !== null));
      const p = one(bill.place);
      return {
        id: bill.id, place: p ? place(p) : null, orderType: bill.order_type, isClosed: bill.is_discharged, openedAt: new Date(bill.created_at),
        billRequestedAt: bill.bill_requested_at ? new Date(bill.bill_requested_at) : null, joinToken: bill.join_token,
        waiter: ((w) => (w ? { name: w.username, isOwner: w.is_admin } : null))(lines.length ? one(lines[0].staff) : null),
        total: Number(bill.total), finalTotal: Number(bill.final_total), paid: Number(bill.paid),
        discount: discount ? { type: discount.type, value: Number(discount.value) } : null,
        lines: lines.map((l) => ({ id: l.id, idProduct: l.id_product, name: one(l.product)?.name ?? {}, quantity: Number(l.quantity),
          price: Number(l.price_sell), total: l.line_total ?? lineAmount(l.quantity, l.price_sell), note: l.note, isDone: l.is_done, createdAt: new Date(l.created_at) })),
        money: money.map((m): BillMoney => ({ id: m.id, type: m.type, method: m.payment_method as BillMoney["method"], amount: Number(m.amount),
          currency: cur.find((c) => c.id === m.id_currency) ?? base, isChange: m.is_change, isReversal: m.id_reversed_transaction !== null,
          cancelled: reversed.has(m.id), createdAt: new Date(m.created_at), base: Number(m.amount_in_base_currency),
          customer: m.id_business_customer !== null ? { id: m.id_business_customer, name: one(m.customer)?.name ?? "" } : null,
          note: m.note, idPayment: m.id_payment_transaction, rate: String(m.exchange_rate) })),
        currencies: on, base,
        // only rates into the base count: a base switched later leaves old rows into the old base (fn_current_rate)
        rates: Object.fromEntries(rates.filter((r) => r.id_currency_to === base.id && r.id_currency_from !== base.id).map((r) => [r.id_currency_from, String(r.rate)])),
      };
    },
    async send(requestKey, idBill, lines) {
      await call("send_order", { p_request_key: requestKey, p_id_reservation: idBill,
        p_lines: lines.map((l) => ({ id_product: l.idProduct, quantity: l.quantity, ...(l.note?.trim() ? { note: l.note.trim() } : {}) })) });
    },
    async cancelLine(requestKey, idLine, wasted) {
      await call("cancel_order_line", { p_id_reservation_order: idLine, p_is_wasted: wasted, p_request_key: requestKey });
    },
    async setDiscount(idBill, d) { await call("set_discount", { p_id_reservation: idBill, p_id_invoice: null, p_type: d.type, p_value: d.value }); },
    async removeDiscount(requestKey, idBill) { await call("remove_discount", { p_id_reservation: idBill, p_id_invoice: null, p_request_key: requestKey }); },
    async pay(requestKey, idBill, p) {
      await call("record_payment", { p_request_key: requestKey, p_id_reservation: idBill, p_amount: p.amount, p_id_currency: p.idCurrency,
        p_payment_method: p.method, p_change_amount: p.change, p_change_id_currency: p.change > 0 ? p.changeIdCurrency ?? p.idCurrency : null,
        p_keep_change: p.keepChange ?? false, p_pay_for: p.payFor ? p.payFor : null });
    },
    async cancelMoney(requestKey, id, note) { await call("cancel_transaction", { p_id_transaction: id, p_note: note || null, p_request_key: requestKey }); },
    async close(requestKey, idBill, s) {
      const args: Record<string, unknown> = { p_request_key: requestKey, p_id_reservation: idBill };
      if (s.way === "none") Object.assign(args, { p_refund_id_currency: s.refundIdCurrency, ...(s.refundMethod ? { p_refund_method: s.refundMethod } : {}) });
      if (s.way === "payment") Object.assign(args, { p_settle_way: "payment", p_amount: s.amount, p_id_currency: s.idCurrency,
        p_payment_method: s.method, p_change_amount: s.change, p_change_id_currency: s.change > 0 ? s.changeIdCurrency ?? s.idCurrency : null,
        p_keep_change: s.keepChange ?? false, p_pay_for: s.payFor ? s.payFor : null });
      if (s.way === "debt") Object.assign(args, { p_settle_way: "debt", p_id_business_customer: s.idCustomer });
      if (s.way === "write_off") Object.assign(args, { p_settle_way: "write_off", p_note: s.note });
      // SEVERAL ON THE TAB RULE (0253): every person's part in p_debts, in the order staff added them; nobody on a tab: 0
      if (s.way === "split") Object.assign(args, { p_settle_way: "split", p_write_off_amount: s.writeOff, p_note: s.note || null,
        ...(s.debts.length ? { p_debts: s.debts.map((d) => ("idCustomer" in d ? { id_business_customer: d.idCustomer, amount: d.amount }
          : { id_debt_request: d.debtRequest, amount: d.amount, ...(d.name?.trim() ? { name: d.name.trim() } : {}) })) } : { p_debt_amount: 0 }) });
      // every input named, so the call matches close_bill's one signature whatever was left out
      const r = await call<{ settled?: { refund_money?: unknown } }>("close_bill", { p_request_key: args.p_request_key, p_id_reservation: args.p_id_reservation, p_settle_way: args.p_settle_way ?? null,
        p_amount: args.p_amount ?? null, p_id_currency: args.p_id_currency ?? null, p_payment_method: args.p_payment_method ?? null,
        p_change_amount: args.p_change_amount ?? 0, p_change_id_currency: args.p_change_id_currency ?? null, p_tip_amount: 0,
        p_keep_change: args.p_keep_change ?? false, p_id_business_customer: args.p_id_business_customer ?? null,
        p_refund_method: args.p_refund_method ?? "cash", p_note: args.p_note ?? null,
        p_debt_amount: args.p_debt_amount ?? null, p_write_off_amount: args.p_write_off_amount ?? null,
        p_id_debt_request: args.p_id_debt_request ?? null, p_name: args.p_name ?? null, p_debts: args.p_debts ?? null,
        p_refund_id_currency: args.p_refund_id_currency ?? null, p_pay_for: args.p_pay_for ?? null });
      return handedOf(r?.settled?.refund_money);
    },
    async debts(idBill) {
      const d = await call<{ people: { id_join: number; nickname: string | null }[]; requests: { id: number; id_join: number; nickname: string | null;
        amount: number; status: DebtRequest["status"]; name: string | null; phone: string | null; asked_at: string; answered_at: string | null }[] }>(
        "list_bill_debts", { p_id_reservation: idBill });
      return { people: d.people.map((x) => ({ idJoin: x.id_join, nickname: x.nickname })),
        requests: d.requests.map((x) => ({ id: x.id, idJoin: x.id_join, nickname: x.nickname, amount: Number(x.amount), status: x.status,
          name: x.name, phone: x.phone, askedAt: x.asked_at, answeredAt: x.answered_at })) };
    },
    async askDebt(idJoin, amount) { return (await call<{ id: number }>("ask_debt", { p_id_join_table: idJoin, p_amount: amount })).id; },
    async removeDebt(id) { await call("remove_debt_request", { p_id_debt_request: id }); },
    async kitchen() {
      const data = fullLines(await allPages((from) => rows<{ id: number; parent_order_id: number | null; id_reservation: number; quantity: number | string;
        note: string | null; created_at: string; product: { name: LocalText; id_menu: number | null } | { name: LocalText; id_menu: number | null }[] | null;
        bill: { order_type: OrderType; is_discharged: boolean; place: { number: number } | { number: number }[] | null } | null }[]>(
        client.from("reservation_order")
          .select("id, parent_order_id, id_reservation, quantity, note, created_at, product:product!reservation_order_product_fkey(name, id_menu)," +
            " bill:reservation!reservation_order_bill_fkey(order_type, is_discharged, place:place!reservation_place_fkey(number))")
          .eq("is_done", false).eq("is_deleted", false).order("created_at").order("id").range(from, from + PAGE - 1))));
      return data.filter((l) => l.bill && !l.bill.is_discharged).map((l): KitchenLine => ({ id: l.id, idBill: l.id_reservation,
        placeNumber: one(l.bill!.place)?.number ?? null, orderType: l.bill!.order_type, name: one(l.product)?.name ?? {},
        quantity: Number(l.quantity), note: l.note, createdAt: new Date(l.created_at), idMenu: one(l.product)?.id_menu ?? null }));
    },
    async setDone(idLine, done) { await call("set_line_done", { p_id_reservation_order: idLine, p_is_done: done }); },
    watch: (onChange) => watchTables(client, "bills", ["reservation", "reservation_order"], onChange),
  };
}

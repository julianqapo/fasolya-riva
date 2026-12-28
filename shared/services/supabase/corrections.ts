// shared/services/supabase/corrections.ts — the Corrections service: the closed bills through
// list_closed_bills (sorted and paged by the database), and corrections through refund_bill, return_items,
// correct_transaction, list_overpaid_bills and refund_overpayment (RPC ONLY RULE).
import type { SupabaseClient } from "@supabase/supabase-js";
import type { OrderType } from "../online-orders.ts";
import type { CorrectionsDb, OverpaidBill, TabPart } from "../corrections.ts";
import { caller } from "./rpc.ts";
import { handedOf } from "./bills.ts";

/** Whose tab, as refund_bill, return_items and correct_transaction take it (p_debts); null: everyone on the tab. */
const debts = (tab: TabPart[] | null = null) =>
  tab && tab.map((p) => ({ id_business_customer: p.idCustomer, ...(p.amount !== undefined ? { amount: p.amount } : {}) }));

export function supabaseCorrections(client: SupabaseClient, onLoginGone: (code: string) => void): CorrectionsDb {
  const { call } = caller(client, onLoginGone);
  return {
    async page(q) {
      const r = await call<{ rows: { id: number; closed_at: string; order_type: OrderType; place_number: number | null; final_total: number | string }[];
        total: number }>("list_closed_bills", { p_period: q.period, p_number: q.number, p_sort: q.sort, p_descending: q.descending, p_offset: q.offset });
      return { total: r.total, rows: r.rows.map((b) => ({ id: b.id, closedAt: new Date(b.closed_at), orderType: b.order_type, placeNumber: b.place_number,
        finalTotal: Number(b.final_total) })) };
    },
    async refund(requestKey, idBill, amount, way, idCurrency, note, tab) {
      const r = await call<{ money_back?: { refund_money?: unknown } }>("refund_bill", { p_request_key: requestKey, p_id_reservation: idBill,
        p_amount: amount, p_refund_way: way, p_note: note.trim(), p_debts: debts(tab), p_refund_id_currency: idCurrency });
      return handedOf(r?.money_back?.refund_money);
    },
    async returnItems(requestKey, idBill, items, backToStock, way, idCurrency, note, tab) {
      const r = await call<{ money_back?: { refund_money?: unknown } }>("return_items", { p_request_key: requestKey, p_id_reservation: idBill,
        p_items: items.map((i) => ({ id_reservation_order: i.idLine, quantity: i.quantity })), p_back_to_stock: backToStock, p_refund_way: way, p_note: note.trim(),
        p_debts: debts(tab), p_refund_id_currency: idCurrency });
      return handedOf(r?.money_back?.refund_money);
    },
    async fixPayment(requestKey, idMoney, method, amount, oldAmount, idCurrency, note, tab, todaysRate = false, edit) {
      // a payment made smaller (net of change) leaves the bill paid short: written off; made larger, the extra goes back by
      // the right method. At today's rate only the database knows which way the value moved (WRONG RATE CORRECTION RULE).
      const settle = todaysRate ? null
        : edit?.settleWay !== undefined ? edit.settleWay
        : amount < oldAmount ? "write_off" : amount > oldAmount ? method : null;
      const changeArgs = edit && (edit.changeAmount !== undefined || edit.changeIdCurrency !== undefined)
        ? { p_change_amount: edit.changeAmount ?? null, p_change_id_currency: edit.changeAmount && edit.changeAmount > 0 ? edit.changeIdCurrency ?? null : null }
        : {};
      const r = await call<{ settled?: { refund_money?: unknown } }>("correct_transaction", { p_request_key: requestKey, p_id_transaction: idMoney,
        p_payment_method: method, p_id_business_customer: null, p_id_currency: edit?.paymentIdCurrency ?? null,
        p_amount: amount === oldAmount ? null : amount, p_settle_way: settle, p_note: note.trim(), p_debts: debts(tab),
        p_revalue: todaysRate, p_refund_id_currency: idCurrency, ...changeArgs });
      return handedOf(r?.settled?.refund_money);
    },
    async overpaidBills() {
      const rows = await call<{ id_reservation: number; overpaid: number | string; id_currency: number; order_type: OrderType;
        place_number: number | null; paid_at: string; note: string | null }[]>("list_overpaid_bills", {});
      return rows.map((p): OverpaidBill => ({ idBill: p.id_reservation, overpaid: Number(p.overpaid), idCurrency: p.id_currency,
        orderType: p.order_type, placeNumber: p.place_number, paidAt: new Date(p.paid_at), note: p.note }));
    },
    async refundOverpayment(requestKey, idBill, amount, way, idCurrency, note) {
      const r = await call<{ refund_money?: unknown }>("refund_overpayment", { p_request_key: requestKey, p_id_reservation: idBill,
        p_amount: amount, p_refund_way: way, p_note: note.trim(), p_refund_id_currency: idCurrency });
      return handedOf(r?.refund_money);
    },
  };
}

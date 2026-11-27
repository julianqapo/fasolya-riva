// shared/services/supabase/expenses.ts — the Expenses service on the cloud: reads the kinds, expenses, drawer totals and
// cash moves (their read policies limit every row to the login's business and permissions), and changes them only
// through the database functions (RPC ONLY RULE). The sign of a cash move is set here from Put in / Take out.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Currency, PaymentMethod } from "../bills.ts";
import type { ExpensesDb } from "../expenses.ts";
import { caller } from "./rpc.ts";

type CurrencyRow = { id: number; code: string; symbol: string; decimal_places: number; is_base: boolean };
const currency = (c: CurrencyRow): Currency => ({ id: c.id, code: c.code, symbol: c.symbol, decimals: c.decimal_places, isBase: c.is_base });

export function supabaseExpenses(client: SupabaseClient, onLoginGone: (code: string) => void): ExpensesDb {
  const { call, rows } = caller(client, onLoginGone);
  return {
    async load() {
      const [cur, types, spent, summary, moves] = await Promise.all([
        rows<CurrencyRow[]>(client.from("currency").select("id, code, symbol, decimal_places, is_base").eq("is_active", true).order("id")),
        rows<{ id: number; name: string }[]>(client.from("expenditure_type").select("id, name").eq("is_deleted", false).order("name")),
        rows<{ id: number; id_expenditure_type: number; id_currency: number; amount: number | string; payment_method: PaymentMethod;
          recipient_name: string | null; note: string | null; id_reversed_transaction: number | null; created_at: string }[]>(client.from("expenditure")
          .select("id, id_expenditure_type, id_currency, amount, payment_method, recipient_name, note, id_reversed_transaction, created_at")
          .order("created_at", { ascending: false }).limit(400)),
        rows<{ id_currency: number; balance: number | string; tips: number | string }[]>(client.from("business_summary").select("id_currency, balance, tips")),
        rows<{ id: number; id_currency: number; amount: number | string; is_tip_payout: boolean; note: string | null; id_reversed_transaction: number | null;
          created_at: string }[]>(client.from("add_take_money").select("id, id_currency, amount, is_tip_payout, note, id_reversed_transaction, created_at")
          .order("created_at", { ascending: false }).limit(400)),
      ]);
      const currencies = cur.map(currency);
      const base = currencies.find((c) => c.isBase) ?? currencies[0];
      const of = (id: number) => currencies.find((c) => c.id === id) ?? base;
      // a reversal row undoes its original (REVERSAL RULE): the original shows cancelled, the reversal is left out
      const gone = (list: { id_reversed_transaction: number | null }[]) => new Set(list.map((r) => r.id_reversed_transaction).filter((x): x is number => x !== null));
      const spentGone = gone(spent);
      const movesGone = gone(moves);
      return {
        base, currencies, types,
        expenses: spent.filter((e) => e.id_reversed_transaction === null).slice(0, 200).map((e) => ({ id: e.id, idType: e.id_expenditure_type,
          amount: Math.abs(Number(e.amount)), currency: of(e.id_currency), method: e.payment_method, recipient: e.recipient_name, note: e.note,
          cancelled: spentGone.has(e.id), createdAt: new Date(e.created_at) })),
        drawer: summary.map((d) => ({ currency: of(d.id_currency), balance: Number(d.balance), tips: Number(d.tips) }))
          .sort((a, b) => Number(b.currency.isBase) - Number(a.currency.isBase)),
        moves: moves.filter((m) => m.id_reversed_transaction === null).slice(0, 200).map((m) => ({ id: m.id, amount: Number(m.amount),
          currency: of(m.id_currency), isTipPayout: m.is_tip_payout, note: m.note, cancelled: movesGone.has(m.id), createdAt: new Date(m.created_at) })),
      };
    },
    async addType(requestKey, name) {
      return (await call<{ id: number }>("create_expenditure_type", { p_request_key: requestKey, p_name: name })).id;
    },
    async updateType(t, name, removed) {
      await call("update_expenditure_type", { p_id_expenditure_type: t.id, p_name: name, p_is_deleted: removed });
    },
    async addExpense(requestKey, e) {
      await call("record_expenditure", { p_request_key: requestKey, p_id_expenditure_type: e.idType, p_amount: e.amount, p_id_currency: e.idCurrency,
        p_payment_method: e.method, p_id_staff_receiver: null, p_recipient_name: e.recipient.trim() || null, p_note: e.note?.trim() || null });
    },
    async cancelExpense(id, note) { await call("cancel_expenditure", { p_id: id, p_note: note.trim() || null }); },
    async moveCash(requestKey, amount, idCurrency, isTipPayout, note) {
      await call("record_add_take_money", { p_request_key: requestKey, p_amount: amount, p_id_currency: idCurrency, p_is_tip_payout: isTipPayout,
        p_note: note?.trim() || null });
    },
    async cancelCash(id, note) { await call("cancel_add_take_money", { p_id: id, p_note: note.trim() || null }); },
  };
}

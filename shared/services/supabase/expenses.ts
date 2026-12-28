// shared/services/supabase/expenses.ts — the Expenses service on the cloud: reads the kinds, drawer totals and cash moves
// (their read policies limit every row to the login's business and permissions), the expenses through list_expenses
// (sorted and paged by the database, TABLE READ RULE), and changes them only through the database functions (RPC ONLY RULE). The sign of a cash move is set here from Put in / Take out.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Currency, PaymentMethod } from "../bills.ts";
import type { ExpensesDb } from "../expenses.ts";
import { allPages, PAGE } from "./pages.ts";
import { caller } from "./rpc.ts";
import { readCurrencies } from "./currencies.ts";

type CurrencyRow = { id: number; code: string; symbol: string; is_base: boolean };
const currency = (c: CurrencyRow): Currency => ({ id: c.id, code: c.code, symbol: c.symbol, isBase: c.is_base });

export function supabaseExpenses(client: SupabaseClient, onLoginGone: (code: string) => void): ExpensesDb {
  const { call, rows } = caller(client, onLoginGone);
  return {
    async load() {
      const [{ all, on }, types, summary, moves] = await Promise.all([
        readCurrencies(client, rows),
        allPages((from) => rows<{ id: number; name: string }[]>(client.from("expenditure_type").select("id, name").eq("is_deleted", false).order("name").order("id").range(from, from + PAGE - 1))),
        allPages((from) => rows<{ id_currency: number; balance: number | string; tips: number | string }[]>(client.from("business_summary").select("id_currency, balance, tips").order("id_currency").range(from, from + PAGE - 1))),
        allPages((from) => rows<{ id: number; id_currency: number; amount: number | string; is_tip_payout: boolean; payment_method: PaymentMethod; note: string | null; id_reversed_transaction: number | null;
          created_at: string }[]>(client.from("add_take_money").select("id, id_currency, amount, is_tip_payout, payment_method, note, id_reversed_transaction, created_at")
          .order("created_at", { ascending: false }).order("id", { ascending: false }).range(from, from + PAGE - 1)), 400),
      ]);
      // a cash move shows in its own currency, also one turned off later; only the ones still on are offered for new money
      const currencies = on;
      const base = all.find((c) => c.isBase) ?? all[0];
      const of = (id: number) => all.find((c) => c.id === id) ?? base;
      // a reversal row undoes its original (REVERSAL RULE): the original shows cancelled, the reversal is left out
      const gone = (list: { id_reversed_transaction: number | null }[]) => new Set(list.map((r) => r.id_reversed_transaction).filter((x): x is number => x !== null));
      const movesGone = gone(moves);
      return {
        base, currencies, types,
        // a currency turned off holds nothing (CURRENCY_HAS_MONEY), so it has no drawer card
        drawer: summary.filter((d) => on.some((c) => c.id === d.id_currency)).map((d) => ({ currency: of(d.id_currency), balance: Number(d.balance), tips: Number(d.tips) }))
          .sort((a, b) => Number(b.currency.isBase) - Number(a.currency.isBase)),
        moves: moves.filter((m) => m.id_reversed_transaction === null).slice(0, 200).map((m) => ({ id: m.id, amount: Number(m.amount),
          currency: of(m.id_currency), isTipPayout: m.is_tip_payout, method: m.payment_method, note: m.note, cancelled: movesGone.has(m.id), createdAt: new Date(m.created_at) })),
      };
    },
    async page(q) {
      const [cur, r] = await Promise.all([
        allPages((from) => rows<CurrencyRow[]>(client.from("currency").select("id, code, symbol, is_base").order("id").range(from, from + PAGE - 1))),
        call<{ rows: { id: number; id_type: number; kind: string; amount: number | string; id_currency: number; method: PaymentMethod; recipient: string | null;
          note: string | null; cancelled: boolean; created_at: string }[]; total: number; month: number | string }>("list_expenses",
          { p_sort: q.sort, p_descending: q.descending, p_offset: q.offset }),
      ]);
      const currencies = cur.map(currency);
      const of = (id: number) => currencies.find((c) => c.id === id) ?? currencies.find((c) => c.isBase) ?? currencies[0];
      return { total: r.total, month: Number(r.month), rows: r.rows.map((e) => ({ id: e.id, idType: e.id_type, kind: e.kind, amount: Number(e.amount),
        currency: of(e.id_currency), method: e.method, recipient: e.recipient, note: e.note, cancelled: e.cancelled, createdAt: new Date(e.created_at) })) };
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
    async cancelExpense(requestKey, id, note) { await call("cancel_expenditure", { p_id: id, p_note: note.trim() || null, p_request_key: requestKey }); },
    async moveCash(requestKey, amount, idCurrency, isTipPayout, note, method = "cash") {
      await call("record_add_take_money", { p_request_key: requestKey, p_amount: amount, p_id_currency: idCurrency, p_is_tip_payout: isTipPayout,
        p_note: note?.trim() || null, p_payment_method: method });
    },
    async cancelCash(requestKey, id, note) { await call("cancel_add_take_money", { p_id: id, p_note: note.trim() || null, p_request_key: requestKey }); },
  };
}

// shared/services/supabase/customers.ts — the Customers service on the cloud: reads the business's customers and the debt
// rows of one (their read policies limit them to the login's business and its permissions), and changes them only
// through the database functions (RPC ONLY RULE).
import type { SupabaseClient } from "@supabase/supabase-js";
import type { CustomersDb } from "../customers.ts";
import { caller } from "./rpc.ts";
import { allPages, PAGE } from "./pages.ts";

export function supabaseCustomers(client: SupabaseClient, onLoginGone: (code: string) => void): CustomersDb {
  const { call, rows } = caller(client, onLoginGone);
  return {
    async currencies() {
      const data = await allPages((from) => rows<{ id: number; code: string; symbol: string; is_base: boolean }[]>(
        client.from("currency").select("id, code, symbol, is_base").eq("is_active", true).order("id").range(from, from + PAGE - 1)));
      return data.map((c) => ({ id: c.id, code: c.code, symbol: c.symbol, isBase: c.is_base }));
    },
    async rates() {
      // only rates into the base count: a base switched later leaves old rows into the old base (fn_current_rate)
      const [base, rates] = await Promise.all([
        rows<{ id: number } | null>(client.from("currency").select("id").eq("is_base", true).maybeSingle()),
        allPages((from) => rows<{ id_currency_from: number; id_currency_to: number; rate: string }[]>(client.from("exchange_rate")
          .select("id_currency_from, id_currency_to, rate::text").order("id_currency_from").order("id_currency_to").range(from, from + PAGE - 1)))]);
      return Object.fromEntries(rates.filter((r) => r.id_currency_to === base?.id).map((r) => [r.id_currency_from, String(r.rate)]));
    },
    async list() {
      const data = await allPages((from) => rows<{ id: number; name: string; phone_number: string | null; note: string | null; debt: number | string; is_active: boolean }[]>(
        client.from("business_customer").select("id, name, phone_number, note, debt, is_active").eq("is_deleted", false).order("name").order("id").range(from, from + PAGE - 1)));
      return data.map((c) => ({ id: c.id, name: c.name, phone: c.phone_number, note: c.note, debt: Number(c.debt), isActive: c.is_active }))
        .sort((a, b) => Number(b.debt > 0) - Number(a.debt > 0));
    },
    // the Customers table: one page filtered, sorted and counted by the database (list_customers, TABLE READ RULE)
    async page(q) {
      const r = await call<{ rows: { id: number; name: string; phone: string | null; note: string | null; debt: number | string; is_active: boolean }[];
        total: number; counts: Record<"all" | "owe" | "off", number>; owed: number | string }>("list_customers",
        { p_filter: q.filter, p_search: q.search, p_sort: q.sort, p_descending: q.descending, p_offset: q.offset });
      return { total: r.total, counts: r.counts, owed: Number(r.owed),
        rows: r.rows.map((c) => ({ id: c.id, name: c.name, phone: c.phone, note: c.note, debt: Number(c.debt), isActive: c.is_active })) };
    },
    async findOrAdd(name, phone) {
      return (await call<{ id: number }>("find_or_create_business_customer", { p_name: name, p_phone_number: phone })).id;
    },
    async update(c, n) {
      await call("update_business_customer", { p_id_business_customer: c.id, p_name: n.name, p_phone_number: n.phone, p_note: n.note,
        p_is_active: n.isActive, p_is_deleted: n.removed });
    },
    async debts(idCustomer) {
      const data = await allPages((from) => rows<{ id: number; id_reservation: number; type: string; amount_in_base_currency: number | string;
        id_reversed_transaction: number | null; created_at: string }[]>(client.from("reservation_transaction")
        .select("id, id_reservation, type, amount_in_base_currency, id_reversed_transaction, created_at")
        .eq("id_business_customer", idCustomer).in("type", ["debt", "debt_payment", "debt_write_off"]).order("created_at").order("id").range(from, from + PAGE - 1)));
      // a reversal row undoes its original (REVERSAL RULE): both leave the sum. Each row counts with its own sign, as
      // fn_bill_open_debt does: a debt payment's change (0258) and MONEY BACK are negative rows that add back.
      const reversed = new Set(data.map((r) => r.id_reversed_transaction).filter((x): x is number => x !== null));
      const byBill = new Map<number, { owed: number; since: Date }>();
      for (const r of data) {
        if (r.id_reversed_transaction !== null || reversed.has(r.id)) continue;
        const b = byBill.get(r.id_reservation) ?? { owed: 0, since: new Date(r.created_at) };
        b.owed += (r.type === "debt" ? 1 : -1) * Number(r.amount_in_base_currency);
        byBill.set(r.id_reservation, b);
      }
      // rounded to the 3 decimals the database keeps before "still owed" is decided. Why: JavaScript adds decimals a hair off;
      // $25.30 paid as $10.10 and $15.20 summed to 0.0000000000000018, and the paid bill stayed listed as "0 USD" owed
      return [...byBill].map(([idBill, b]) => ({ idBill, owed: Math.round(b.owed * 1000) / 1000, since: b.since })).filter((d) => d.owed > 0);
    },
    async payDebt(requestKey, idCustomer, idBill, amount, idCurrency, method, change) {
      await call("record_debt_payment", { p_request_key: requestKey, p_id_business_customer: idCustomer, p_id_reservation: idBill,
        p_amount: amount, p_id_currency: idCurrency, p_payment_method: method,
        ...(change ? { p_change_amount: change.amount, p_change_id_currency: change.idCurrency } : {}) });
    },
    async writeOff(requestKey, idCustomer, idBill, amount, note) {
      await call("write_off_debt", { p_request_key: requestKey, p_id_business_customer: idCustomer, p_id_reservation: idBill, p_amount: amount, p_note: note });
    },
  };
}

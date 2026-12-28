// shared/ui/log-words.ts — how one change-history (Log) row reads in words, for every screen that shows Log rows: the
// Change history page (apps/staff/app/(shared)/logs/), the Dashboard's latest changes and the switched-off shop PC's list of changes never sent
// (apps/staff/app/shop-pc-unsent.tsx). Their words are the shared table.*, action.*, field.* and value.* keys
// (shared/ui/i18n). Why shared: both screens must say "Added a payment: 11,500 IQD" the same way; two copies would drift.
// No React, tested on its own (log-words.test.ts).

import { LANGUAGES } from "./i18n.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** The records the change history has words for; any other shows its own name as words. */
export const TABLES = ["reservation", "reservation_order", "reservation_transaction", "reservation_discount", "place", "menu", "product", "product_price",
  "product_prep", "product_finish", "product_finish_movement", "supplier", "invoice", "invoice_transaction", "invoice_discount", "expenditure",
  "expenditure_type", "add_take_money", "customer_online_payment", "business_customer", "staff", "access_permission", "currency", "exchange_rate", "business", "booking",
  "business_summary", "order_status", "customer_order_tracking", "product_img", "shortcut_order", "printer", "menu_printer", "business_sync",
  "business_email_change", "debt_request"];
export const FIELDS = ["amount", "price", "total", "total_cost", "quantity", "note", "type", "method", "name", "username", "is_active", "is_deleted", "status",
  "permission", "rate", "code", "balance", "id_currency", "id_product", "id_invoice", "reason", "source",
  "printer", "paper_mm",
  // 2026-12-07: these showed their database names ("booked for", "settled") in English on every screen
  "booked_for", "settled", "order_type", "language", "unit", "is_prepared", "is_discharged", "number", "password_changed", "phone_number",
  "inv_num", "expiry_date"];
/** Internal row numbers, whole rows and file paths are left out of a change's detail (the currency is shown by its code). */
export const HIDDEN_FIELD = (k: string) => k === "old_value" || k === "new_value" || k === "reversed_by" || k === "cloud_path" || k === "local_path"
  || (k.startsWith("id_") && k !== "id_currency");
/** Words the database saves (payment, damaged, cash…) shown in the person's language. */
export const VALUES = ["payment", "debt", "debt_payment", "write_off", "debt_write_off", "refund", "tip", "damaged", "consumed", "returned_to_supplier", "sold",
  "purchase", "production", "cash", "card", "transfer", "percent", "on_site", "takeaway", "delivery", "available", "not_available"];
/** Fields that hold money, a plain number in its currency (MONEY IS A NUMBER RULE): shown with the currency. */
export const MONEY_FIELDS = new Set(["amount", "price", "price_sell", "total", "final_total", "total_cost", "cost", "balance", "paid", "value",
  "amount_in_base_currency", "change_amount", "tips", "debt"]);

/** A product's units (product.unit), each with words of its own (value.unit.*). */
export const UNITS = ["portion", "piece", "kg", "g", "l", "ml", "tray"];

/** A saved time ("2026-12-08T01:00:00+00:00"): shown as a date in the business's own time zone, never as that text, which
 *  is in London time. Why: Lana's 04:00 booking read "2026-12-08T01:00:00+00:00" (owner, 2026-12-07). */
export const isTime = (v: unknown): v is string => typeof v === "string" && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/.test(v);

const SETTLED_ORDER = ["payment", "debt", "write_off", "refund", "tip"];
/** How a bill was closed (close_bill's `settled`), in a fixed order: debt, write-off and refund carry their amount in the
 *  base currency; payment and tip hold a record number, so they say only that there was one. The customer's number and
 *  "change" are left out. Why: "settled: 1000, 5124" mixed Omar's debt with his customer number, and "settled: 3342" read
 *  as 3,342 IQD though it was the payment's record number (owner, 2026-12-07). */
export function settledParts(v: unknown): { kind: string; amount: number | null }[] {
  if (!v || typeof v !== "object" || Array.isArray(v)) return [];
  const o = v as Record<string, unknown>;
  return SETTLED_ORDER.flatMap((k): { kind: string; amount: number | null }[] => {
    const x = o[k];
    if (x === null || x === undefined) return [];
    if (k === "payment" || k === "tip") return [{ kind: k, amount: null }];
    return typeof x === "number" ? [{ kind: k, amount: Math.abs(x) }] : [];
  });
}

/** A field name as words: "total_cost" → "total cost" (the ones with words of their own are translated first). */
export const fieldWords = (name: string) => name.replace(/^id_/, "").replace(/_/g, " ");

/** A plain value as text: yes/no, a number, a short object; never the raw JSON of a whole row. */
export function valueText(v: unknown, yes: string, no: string, none: string): string {
  if (v === null || v === undefined || v === "") return none;
  if (typeof v === "boolean") return v ? yes : no;
  if (typeof v === "object") return Object.values(v as Record<string, unknown>).filter((x) => typeof x !== "object" && x !== "").slice(0, 3).join(", ") || none;
  return String(v);
}

/** One saved value as words, for every screen that shows Log rows: money with its currency (`money`; a closed bill's
 *  `settled` in the base currency, `base`), a time in the business's zone (`time`), a language by its own name, a unit and
 *  a saved word in the person's language, yes or no. Why one place: the Change history page and the shop PC's unsent list
 *  must read a value the same way. */
export function logValue(t: T, field: string, v: unknown,
  show: { money: (n: number) => string; base: (n: number) => string; time: (iso: string) => string }): string {
  if (field === "settled") {
    const parts = settledParts(v).map((p) => (p.amount === null ? t(`value.${p.kind}`) : `${t(`value.${p.kind}`)} ${show.base(p.amount)}`));
    return parts.length ? parts.join(", ") : "—";
  }
  if (isTime(v)) return show.time(v);
  if (field === "language" && typeof v === "string" && v in LANGUAGES) return LANGUAGES[v as keyof typeof LANGUAGES].name;
  if (field === "unit" && typeof v === "string" && UNITS.includes(v)) return t(`value.unit.${v}`);
  if (MONEY_FIELDS.has(field) && typeof v === "number") return show.money(v);
  if (typeof v === "string" && VALUES.includes(v)) return t(`value.${v}`);
  return valueText(v, t("yes"), t("no"), "—");
}

/** "Order line", "Payment": the record's name. */
export const tableName = (t: T, table: string) => (TABLES.includes(table) ? t(`table.${table}`) : fieldWords(table));
/** A change that closed a bill: close_bill sets is_discharged to true (its details hold { old_value, new_value }). */
export const closesBill = (action: string, details: Record<string, unknown> | undefined) => {
  const d = details?.is_discharged;
  return action === "update" && !!d && typeof d === "object" && (d as { new_value?: unknown }).new_value === true;
};
/** "Added a payment", "Changed a product price", "Closed a bill". Why "Closed": a closed bill read "Changed a bill: Closed
 *  by, Closed", two field names instead of what happened (owner, 2026-12-07, unslop pass). */
export const sentence = (t: T, action: string, table: string, details?: Record<string, unknown>) =>
  t(closesBill(action, details) ? "action.close" : `action.${action}`, { what: tableName(t, table) });
/** A field's name: "Amount", or its own name as words. */
export const fieldName = (t: T, k: string) => (FIELDS.includes(k) ? t(`field.${k}`) : fieldWords(k));

/** What one change was about, in a few words, for a one-line list (the Dashboard's latest changes): the record's name
 *  when the change holds one ("Water bottle"), otherwise, for a change ("update"), the fields changed ("Price, Note"), only those with words of their own; "" when neither: an added row's field names ("number, characters") say
 *  nothing to the owner.
 *  Why: "Changed a staff member #7143" gave the owner a number to look up (owner, 2026-12-07). */
export function changeAbout(t: T, action: string, details: Record<string, unknown>, pick: (name: unknown) => string): string {
  const name = details.name;
  if (name !== undefined && name !== null) {
    const now = typeof name === "object" && !Array.isArray(name) && "new_value" in name ? (name as { new_value: unknown }).new_value : name;
    const text = pick(now);
    if (text) return text;
  }
  if (action !== "update") return "";
  // a closed bill: how it was settled ("Payment", "Debt, Tip"), never its field names
  if (closesBill(action, details)) {
    const s = details.settled;
    const now = s && typeof s === "object" && "new_value" in s ? (s as { new_value: unknown }).new_value : s;
    return settledParts(now).map((x) => t(`value.${x.kind}`)).join(", ");
  }
  // only fields with words of their own in every language: a raw "color mode" would show in English on an Arabic screen
  return Object.keys(details).filter((k) => FIELDS.includes(k) && !HIDDEN_FIELD(k)).slice(0, 2).map((k) => fieldName(t, k)).join(", ");
}

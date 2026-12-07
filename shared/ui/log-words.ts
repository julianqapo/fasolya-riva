// shared/ui/log-words.ts — how one change-history (Log) row reads in words, for every screen that shows Log rows: the
// Change history page (apps/staff/app/(shared)/logs/), the Dashboard's latest changes and the switched-off shop PC's list of changes never sent
// (apps/staff/app/shop-pc-unsent.tsx). Their words are the shared table.*, action.*, field.* and value.* keys
// (shared/ui/i18n). Why shared: both screens must say "Added a payment: 11,500 IQD" the same way; two copies would drift.
// No React, tested on its own (log-words.test.ts).

type T = (key: string, vars?: Record<string, string | number>) => string;

/** The records the change history has words for; any other shows its own name as words. */
export const TABLES = ["reservation", "reservation_order", "reservation_transaction", "reservation_discount", "place", "menu", "product", "product_price",
  "product_prep", "product_finish", "product_finish_movement", "supplier", "invoice", "invoice_transaction", "invoice_discount", "expenditure",
  "expenditure_type", "add_take_money", "business_customer", "staff", "access_permission", "currency", "exchange_rate", "business", "booking",
  "business_summary", "order_status", "customer_order_tracking", "product_img", "shortcut_order", "printer", "menu_printer", "business_sync",
  "business_email_change", "debt_request"];
export const FIELDS = ["amount", "price", "total", "total_cost", "quantity", "note", "type", "method", "name", "username", "is_active", "is_deleted", "status",
  "permission", "rate", "code", "balance", "id_currency", "id_product", "id_invoice", "reason", "source",
  "printer", "paper_mm"];
/** Internal row numbers, whole rows and file paths are left out of a change's detail (the currency is shown by its code). */
export const HIDDEN_FIELD = (k: string) => k === "old_value" || k === "new_value" || k === "reversed_by" || k === "cloud_path" || k === "local_path"
  || (k.startsWith("id_") && k !== "id_currency");
/** Words the database saves (payment, damaged, cash…) shown in the person's language. */
export const VALUES = ["payment", "debt", "debt_payment", "write_off", "debt_write_off", "refund", "tip", "damaged", "consumed", "returned_to_supplier", "sold",
  "purchase", "production", "cash", "card", "transfer", "percent", "on_site", "takeaway", "delivery", "available", "not_available"];
/** Fields that hold money, a plain number in its currency (MONEY IS A NUMBER RULE): shown with the currency. */
export const MONEY_FIELDS = new Set(["amount", "price", "price_sell", "total", "final_total", "total_cost", "cost", "balance", "paid", "value",
  "amount_in_base_currency", "change_amount", "tips", "debt"]);

/** A field name as words: "total_cost" → "total cost" (the ones with words of their own are translated first). */
export const fieldWords = (name: string) => name.replace(/^id_/, "").replace(/_/g, " ");

/** A plain value as text: yes/no, a number, a short object; never the raw JSON of a whole row. */
export function valueText(v: unknown, yes: string, no: string, none: string): string {
  if (v === null || v === undefined || v === "") return none;
  if (typeof v === "boolean") return v ? yes : no;
  if (typeof v === "object") return Object.values(v as Record<string, unknown>).filter((x) => typeof x !== "object" && x !== "").slice(0, 3).join(", ") || none;
  return String(v);
}

/** "Order line", "Payment": the record's name. */
export const tableName = (t: T, table: string) => (TABLES.includes(table) ? t(`table.${table}`) : fieldWords(table));
/** "Added a payment", "Changed a product price". */
export const sentence = (t: T, action: string, table: string) => t(`action.${action}`, { what: tableName(t, table) });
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
  // only fields with words of their own in every language: a raw "color mode" would show in English on an Arabic screen
  return Object.keys(details).filter((k) => FIELDS.includes(k) && !HIDDEN_FIELD(k)).slice(0, 2).map((k) => fieldName(t, k)).join(", ");
}

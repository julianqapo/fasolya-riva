// apps/staff/app/(shared)/logs/logs.period.ts — the Change history's plain helpers (no React, tested on their own): how a
// raw field name and value are shown.
/** Fields that hold money in a currency's smallest unit: shown with the currency's decimals. */
export const MONEY_FIELDS = new Set(["amount", "price", "price_sell", "total", "final_total", "total_cost", "cost", "balance", "paid", "value",
  "amount_in_base_currency", "change_amount", "tips", "debt"]);

/** A field name as words: "total_cost" → "total cost" (the page translates the ones it knows first). */
export const fieldWords = (name: string) => name.replace(/^id_/, "").replace(/_/g, " ");

/** A plain value as text: yes/no, a number, a short object; never the raw JSON of a whole row. */
export function valueText(v: unknown, yes: string, no: string, none: string): string {
  if (v === null || v === undefined || v === "") return none;
  if (typeof v === "boolean") return v ? yes : no;
  if (typeof v === "object") return Object.values(v as Record<string, unknown>).filter((x) => typeof x !== "object" && x !== "").slice(0, 3).join(", ") || none;
  return String(v);
}

// apps/staff/app/(shared)/logs/logs.period.ts — the Activity log's plain helpers (no React, tested on their own): where a
// period starts, and how a raw field name and value are shown.
export type Period = "today" | "week" | "month" | "all";

/** Midnight of the period's first day in the device's day, or null for all. shortcut: the device's time zone, not the
 *  business's; upgrade when the session carries it. */
export function periodStart(p: Period, now = new Date()): Date | null {
  if (p === "all") return null;
  const d = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  if (p === "week") d.setDate(d.getDate() - 6);
  if (p === "month") d.setDate(d.getDate() - 29);
  return d;
}

/** Fields that hold money in a currency's smallest unit: shown with the currency's decimals. */
export const MONEY_FIELDS = new Set(["amount", "price", "price_sell", "total", "final_total", "total_cost", "cost", "balance", "paid", "value",
  "amount_in_base_currency", "change_amount", "tips", "debt"]);

/** A field name as words: "total_cost" → "total cost" (the page translates the ones it knows first). */
export const fieldWords = (name: string) => name.replace(/^id_/, "").replace(/_/g, " ");

/** A plain value as text: yes/no, a number, a short object; never the raw JSON of a whole row. */
export function valueText(v: unknown, yes: string, no: string, none: string): string {
  if (v === null || v === undefined || v === "") return none;
  if (typeof v === "boolean") return v ? yes : no;
  if (typeof v === "object") return Object.values(v as Record<string, unknown>).filter((x) => typeof x !== "object").slice(0, 3).join(", ") || none;
  return String(v);
}

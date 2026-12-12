// apps/customer/app/[slug]/(restaurant)/table/table.bill.ts — what the Bill tab lists: the whole table, or "Only mine"
// (owner, 2026-12-12, 0292): only the dishes the customer ordered from their own phone, with what they come to, so a guest
// who leaves early knows what to pay without asking for the whole bill. Its own file so it is tested without the browser.
import type { MyBill } from "@fasolya/services/customer";

export type BillShown = { lines: { idProduct: number; quantity: number; price: number }[]; total: number };

/** The lines and the total to show. The whole table: every line, the same dish at the same price as one line again (the
 *  database keeps the customer's own apart for "Only mine"), and the bill's total (after its discount). Only mine: the
 *  customer's own lines and what they come to, with their share of the bill's discount (0293: in proportion to what they
 *  ordered, so the dishes listed may add up to more than the total under them when the bill has a discount). */
export function billShown(bill: MyBill, onlyMine: boolean): BillShown {
  if (onlyMine) return { lines: bill.lines.filter((l) => l.mine).map(({ idProduct, quantity, price }) => ({ idProduct, quantity, price })), total: bill.myTotal };
  const all = new Map<string, { idProduct: number; quantity: number; price: number }>();
  for (const l of bill.lines) {
    const k = `${l.idProduct}:${l.price}`, had = all.get(k);
    if (had) had.quantity += l.quantity; else all.set(k, { idProduct: l.idProduct, quantity: l.quantity, price: l.price });
  }
  return { lines: [...all.values()], total: bill.total };
}

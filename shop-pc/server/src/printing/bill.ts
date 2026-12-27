// shop-pc/server/src/printing/bill.ts — the bills printer's paper (BILL PRINT RULE, sql/rpc/fn_bill_prints.sql): the bill when
// someone asks for it, the receipt when it closes. Drawn as a picture like a kitchen ticket (ticket.ts: same fonts, same
// painter, Arabic right to left), with each amount at the line's other end. Its words come from the business type's file
// (business-types/<type>.ts), as the ticket's do.
// Layout: the business's name, "Bill" or "Receipt", where (Table 5 / Takeaway / Delivery), the bill's number and time; each
// dish "2 × name" with what it comes to; the total, the discount and what is to pay after it; then how it was settled
// (payments by method, change, money back, what was forgiven, the debt with the name of who owes it, debt paid back,
// tips) and what is still to pay; thanks.
import { createCanvas } from "@napi-rs/canvas";
import { billWords, type BillWords, type TicketWords } from "../business-types/index.ts";
import { dishName, fonts, paint, qty, wrap, type Mark } from "./ticket.ts";

export type Money = { code: string; symbol: string };
export type BillPrint = {
  id_reservation: number; kind: "bill" | "receipt"; since: string; place: string | null; order_type: string; business: string;
  opened_at: string; closed_at: string | null; currency: Money;
  total: number | string; final_total: number | string; paid: number | string;
  lines: { product: Record<string, string> | null; quantity: number | string; price: number | string; amount: number | string }[];
  money: { type: string; method: string | null; change: boolean; amount: number | string; currency: Money | null; customer: string | null }[];
};

/** An amount, a plain number in its currency (MONEY IS A NUMBER RULE), as people read it and as the apps write it
 *  (formatMoney): "45,000 IQD", "20.50 USD", "6,666.667 IQD". The database sends numeric as text ("45000.000"). */
export function amount(value: number | string, c: Money | null): string {
  const n = Math.round(Number(value) * 1000) / 1000, whole = Number.isInteger(n);
  const text = n.toLocaleString("en-US", { minimumFractionDigits: whole ? 0 : 2, maximumFractionDigits: whole ? 0 : 3 });
  return c ? `${text} ${c.code}` : text;
}
const when = (iso: string, zone: string | undefined) => new Date(iso).toLocaleString("en-GB",
  { day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", hour12: false, timeZone: zone });

/** What one settling row is called on the paper; its amount shown without its sign where the word already says which way. */
export function label(m: BillPrint["money"][number], W: BillWords): { text: string; plain: boolean } {
  switch (m.type) {
    case "payment": return { text: m.method === "card" ? W.card : m.method === "transfer" ? W.transfer : W.cash, plain: false };
    case "refund": return { text: m.change ? W.change : W.refund, plain: true };
    case "write_off": return { text: W.write_off, plain: false };
    case "debt": return { text: `${W.debt} ${m.customer ?? ""}`.trim(), plain: false };
    // a debt payment's change (0258) is a negative debt payment row: printed as change, as a bill payment's
    case "debt_payment": return m.change ? { text: W.change, plain: true } : { text: `${W.debt_payment} ${m.customer ?? ""}`.trim(), plain: false };
    case "debt_write_off": return { text: `${W.debt_write_off} ${m.customer ?? ""}`.trim(), plain: false };
    // an overpayment recorded on the bill (0423–0426): + received, - returned (plain omits the minus sign like refund)
    case "overpayment": return Number(m.amount) < 0 ? { text: W.overpayment_back, plain: true } : { text: W.overpayment, plain: false };
    case "tip":
    default: return { text: W.tip, plain: false };
  }
}

/** The bill or receipt as a black-and-white picture, `width` dots wide, as tall as its dishes and payments need. */
export function drawBill(b: BillPrint, opts: { width?: number; zone?: string; words?: TicketWords & BillWords } = {}): { width: number; height: number; dots: Uint8Array } {
  fonts();
  const W = opts.words ?? billWords(null);
  const width = opts.width ?? 576, pad = 12, inner = width - pad * 2, zone = opts.zone, cur = b.currency;
  const measure = createCanvas(width, 1).getContext("2d");
  const marks: Mark[] = [];
  let y = pad;
  /** a line of text; with an amount, the text wraps in the room the amount leaves and the amount sits on its first line */
  const put = (text: string, size: number, bold = true, end?: string) => {
    const font = `${bold ? "bold " : ""}${size}px Ticket`;
    measure.font = font;
    const room = end ? inner - measure.measureText(end).width - 16 : inner;
    wrap(measure, text, room).forEach((part, i) => { y += size * 1.25; marks.push({ text: part, font, y, end: i === 0 ? end : undefined }); });
  };
  const rule = () => { y += 10; marks.push({ rule: true, y }); y += 6; };

  if (b.business?.trim()) put(b.business.trim(), 34);
  put(b.kind === "receipt" ? W.receipt : W.bill, 44);
  put(b.place ? `${W.place} ${b.place}` : b.order_type === "delivery" ? W.delivery : W.takeaway, 32);
  // the date and time at the other end: numbers drawn left to right keep their order ("06/12/2026, 22:00")
  put(`${W.number} ${b.id_reservation}`, 24, false, when(b.kind === "receipt" && b.closed_at ? b.closed_at : b.since, zone));
  rule();
  for (const l of b.lines) put(`${qty(l.quantity)} × ${dishName(l.product)}`, 28, true, amount(l.amount, null));
  rule();
  const total = Number(b.total), due = Number(b.final_total), left = due - Number(b.paid);
  put(W.total, 30, true, amount(total, cur));
  if (total > due) { put(W.discount, 26, false, `-${amount(total - due, null)}`); put(W.due, 32, true, amount(due, cur)); }
  if (b.money.length) {
    rule();
    for (const m of b.money) {
      const { text, plain } = label(m, W), units = Number(m.amount);
      put(text, 26, false, amount(plain ? Math.abs(units) : units, m.currency));
    }
  }
  if (left > 0 && Number(b.paid) !== 0) put(W.left, 32, true, amount(left, cur));
  rule();
  put(W.thanks, 26, false);
  return paint(width, Math.ceil(y + pad), marks);
}

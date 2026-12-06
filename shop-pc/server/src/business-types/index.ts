// shop-pc/server/src/business-types/index.ts — every business type the shop PC knows, by its name: business_type.name, as in
// each app's business-types/ folder (CLAUDE.md section 1, Business types). Adding a type adds its file and one line here;
// nothing else in the program names a type.
import { restaurant, type BillWords, type TicketWords } from "./restaurant.ts";

export type { BillWords, TicketWords };

export const BUSINESS_TYPES = { restaurant } as const;

/** The words on this business type's tickets (printing/ticket.ts).
 *  shortcut: a type with no file here yet, or a PC that does not know its business yet, prints the restaurant's words, as it
 *  did before types had files; give the type its own file when it is built (CLAUDE.md section 1, Adding a new business type). */
export function ticketWords(type: string | null): TicketWords {
  return typeOf(type).ticket;
}

/** The words on this business type's bills and receipts (printing/bill.ts), with its place words. The same shortcut. */
export function billWords(type: string | null): TicketWords & BillWords {
  return { ...typeOf(type).ticket, ...typeOf(type).bill };
}

const typeOf = (type: string | null) => (type && Object.hasOwn(BUSINESS_TYPES, type) ? BUSINESS_TYPES[type as keyof typeof BUSINESS_TYPES] : restaurant);

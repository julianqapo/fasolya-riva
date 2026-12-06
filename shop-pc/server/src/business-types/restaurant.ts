// shop-pc/server/src/business-types/restaurant.ts — what the shop PC does differently for a restaurant (CLAUDE.md section 1,
// Business types: one file per type decides what that type gets). Today: the words on its kitchen and bar tickets
// (printing/ticket.ts, PRINT TICKET RULE), in Arabic, the app's default language.
// Why here and not in ticket.ts: a hotel's ticket says "Room 12", not "Table 12"; each type brings its own words in its own
// file, and the ticket code never asks which type it is printing for.

/** The words a ticket prints. Every type's file fills all of them, so a missing word fails the type check, not the paper. */
export type TicketWords = {
  /** before the place's number: "Table 5" */
  place: string;
  /** an order with no place, taken away */
  takeaway: string;
  /** an order with no place, delivered */
  delivery: string;
  /** before a line's note */
  note: string;
  /** before the customer's number at the place */
  customer: string;
  /** a gift: before the place it is served at */
  gift: string;
  /** before who sent the order */
  by: string;
};

export const restaurant = {
  ticket: { place: "طاولة", takeaway: "سفري", delivery: "توصيل", note: "ملاحظة", customer: "زبون", gift: "هدية لطاولة", by: "من" },
} satisfies { ticket: TicketWords };

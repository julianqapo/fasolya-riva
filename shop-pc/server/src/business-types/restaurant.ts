// shop-pc/server/src/business-types/restaurant.ts — what the shop PC does differently for a restaurant (CLAUDE.md section 1,
// Business types: one file per type decides what that type gets). Today: the words on its kitchen and bar tickets
// (printing/ticket.ts, PRINT TICKET RULE) and on the bills and receipts of its bills printer (printing/bill.ts, BILL PRINT
// RULE), in Arabic, the app's default language.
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
  /** the title of a "cancelled" ticket: a dish cancelled after its ticket printed (CANCEL TICKET RULE, 0337) */
  cancelled: string;
};

/** The words a bill and a receipt print (BILL PRINT RULE), besides the ticket's place words. */
export type BillWords = {
  /** the title of a bill still to pay, and of the receipt of a closed one */
  bill: string; receipt: string;
  /** before the bill's number */
  number: string;
  /** the dishes' sum, the discount, what is to pay after it, what came in, what is still to pay */
  total: string; discount: string; due: string; paid: string; left: string;
  /** a payment by each method */
  cash: string; card: string; transfer: string;
  /** cash handed back with a payment; money given back */
  change: string; refund: string;
  /** what was forgiven; a debt (before the name of who owes it); a debt paid back; a debt forgiven; a tip; an overpayment received or returned */
  write_off: string; debt: string; debt_payment: string; debt_write_off: string; tip: string; overpayment: string; overpayment_back: string;
  /** the last line */
  thanks: string;
};

export const restaurant = {
  ticket: { place: "طاولة", takeaway: "سفري", delivery: "توصيل", note: "ملاحظة", customer: "زبون", gift: "هدية لطاولة", by: "من", cancelled: "ملغى" },
  bill: { bill: "الفاتورة", receipt: "إيصال الدفع", number: "رقم", total: "المجموع", discount: "الخصم", due: "المطلوب",
    paid: "المدفوع", left: "المتبقي", cash: "نقداً", card: "بطاقة", transfer: "تحويل", change: "الباقي المُعاد", refund: "مبلغ مُعاد",
    write_off: "مبلغ مُسامَح به", debt: "دين على", debt_payment: "سداد دين", debt_write_off: "دين مُسامَح به", tip: "إكرامية",
    overpayment: "دفع زائد", overpayment_back: "إرجاع دفع زائد",
    thanks: "شكراً لزيارتكم" },
} satisfies { ticket: TicketWords; bill: BillWords };

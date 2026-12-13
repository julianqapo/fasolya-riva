// apps/staff/app/(restaurant)/bill/bill.help.ts — the help of the Bill page and of every button on it (CLAUDE.md section 7,
// ONLY WHAT MATTERS). The page's help lists only Send: every other button opens a window that explains itself, or is
// plain (unlisted, help.ts). Cancelling an item or a payment and closing (a write-off cannot be undone) carry a warning.
import { installHelp, sidebarHelp, signOutHelp, type HelpEntry, type PageHelp } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
    { id: "bill-ask", title: "bill_ask", summary: "help.ask.summary", steps: ["help.ask.step.1"], needs: ["take_orders"] },
    { id: "bill-move", title: "move", summary: "help.move.summary", steps: ["help.move.step.1"], needs: ["take_orders"] },
    { id: "move-to", title: "move", summary: "help.moveto.summary", steps: ["help.moveto.step.1"], needs: ["take_orders"] },
    { id: "print", title: "print_bill", summary: "help.print.summary", steps: ["help.print.step.1"], unlisted: "plain" },
    { id: "join-qr", title: "join_qr", summary: "help.join_qr.summary", steps: ["help.join_qr.step.1"], unlisted: "window" },
    { id: "picker-section", title: "help.section.title", summary: "help.section.summary", steps: ["help.section.step.1"], unlisted: "plain" },
    { id: "picker-dish", title: "help.dish.title", summary: "help.dish.summary", steps: ["help.dish.step.1"], needs: ["take_orders"], unlisted: "plain" },
    { id: "cart-line", title: "help.cart.title", summary: "help.cart.summary", steps: ["help.cart.step.1"], unlisted: "window" },
    { id: "cart-remove", title: "remove", summary: "help.cart_remove.summary", steps: ["help.cart_remove.step.1"] },
    { id: "bill-sheet", title: "help.sheet.title", summary: "help.sheet.summary", steps: ["help.sheet.step.1"], unlisted: "window" },
    { id: "saved-note", title: "help.saved_note.title", summary: "help.saved_note.summary", steps: ["help.saved_note.step.1"] },
    { id: "send", title: "send", summary: "help.send.summary", steps: ["help.send.step.1"], needs: ["take_orders"] },
    { id: "line", title: "help.line.title", summary: "help.line.summary", steps: ["help.line.step.1"], unlisted: "window" },
    { id: "line-put-back", title: "line.put_back", summary: "help.put_back.summary", steps: ["help.put_back.step.1"], warnings: ["help.cancel.warning"], needs: ["cancel_order_line"] },
    { id: "line-wasted", title: "line.wasted", summary: "help.wasted.summary", steps: ["help.wasted.step.1"], warnings: ["help.cancel.warning"], needs: ["cancel_order_line"] },
    { id: "discount", title: "discount", summary: "help.discount.summary", steps: ["help.discount.step.1"], needs: ["corrections"], unlisted: "window" },
    { id: "discount-type", title: "discount.kind", summary: "help.discount_type.summary", steps: ["help.discount_type.step.1"], needs: ["corrections"] },
    { id: "discount-remove", title: "remove", summary: "help.discount_remove.summary", steps: ["help.discount_remove.step.1"], needs: ["corrections"] },
    { id: "pay", title: "pay", summary: "help.pay.summary", steps: ["help.pay.step.1", "help.pay.step.2"], needs: ["take_payment"], unlisted: "window" },
    { id: "pay-method", title: "pay.method", summary: "help.method.summary", steps: ["help.method.step.1"] },
    { id: "pay-extra", title: "help.extra.title", summary: "help.extra.summary", steps: ["help.extra.step.1"] },
    { id: "pay-change-currency", title: "pay.change_in", summary: "help.change_currency.summary", steps: ["help.change_currency.step.1"] },
    { id: "pay-left", title: "help.exact.title", summary: "help.exact.summary", steps: ["help.exact.step.1"] },
    { id: "pay-save", title: "pay.save", summary: "help.pay_save.summary", steps: ["help.pay_save.step.1"], needs: ["take_payment"] },
    { id: "money", title: "help.money.title", summary: "help.money.summary", steps: ["help.money.step.1"], unlisted: "window" },
    { id: "money-cancel", title: "money.cancel", summary: "help.money_cancel.summary", steps: ["help.money_cancel.step.1"], warnings: ["help.money_cancel.warning"], needs: ["cancel_payment"] },
    { id: "close-bill", title: "close_bill", summary: "help.close.summary", steps: ["help.close.step.1", "help.close.step.2"], needs: ["take_payment"], unlisted: "window" },
    { id: "close-way", title: "close.part", summary: "help.way.summary", steps: ["help.way.step.1"] },
    { id: "close-pay", title: "pay.save", summary: "help.close_pay.summary", steps: ["help.close_pay.step.1"] },
    { id: "close-rest", title: "help.rest.title", summary: "help.rest.summary", steps: ["help.rest.step.1"] },
    { id: "close-refund", title: "help.refund.title", summary: "help.refund.summary", steps: ["help.refund.step.1"] },
    { id: "close-refund-currency", title: "close.refund_in", summary: "help.refund_currency.summary", steps: ["help.refund_currency.step.1"] },
    { id: "close-customer", title: "help.customer.title", summary: "help.customer.summary", steps: ["help.customer.step.1"] },
    { id: "close-guest", title: "close.at_table", summary: "help.guest.summary", steps: ["help.guest.step.1", "help.guest.step.2"] },
    { id: "close-ask", title: "close.ask", summary: "help.ask_debt.summary", steps: ["help.ask_debt.step.1"], needs: ["take_payment"] },
    { id: "close-take-back", title: "close.take_back", summary: "help.take_back.summary", steps: ["help.take_back.step.1"], needs: ["take_payment"] },
    { id: "close-add-tab", title: "close.add_tab", summary: "help.add_tab.summary", steps: ["help.add_tab.step.1"], needs: ["take_payment"] },
    { id: "close-tab-person", title: "close.on_tab", summary: "help.tab_person.summary", steps: ["help.tab_person.step.1"] },
    { id: "close-tab-remove", title: "close.tab_remove", summary: "help.tab_remove.summary", steps: ["help.tab_remove.step.1"] },
    { id: "close-new-customer", title: "close.new_customer", summary: "help.new_customer.summary", steps: ["help.new_customer.step.1"] },
    { id: "close-confirm", title: "help.confirm.title", summary: "help.confirm.summary", steps: ["help.confirm.step.1"], warnings: ["help.confirm.warning"], needs: ["take_payment"] },
    { ...installHelp, unlisted: "window" },
    { ...sidebarHelp, unlisted: "plain" },
    { ...signOutHelp, unlisted: "window" },
];
const pick = (ids: string[]) => ids.map((id) => entries.find((e) => e.id === id)!);
/** A window's help: the title and one line of the page button that opens it, and only the buttons inside the window
 *  (owner, 2026-12-08: each window explains itself from its own "?"; plain buttons such as Save are not explained). */
const win = (name: string, opener: string, ids: string[]): PageHelp => {
  const o = entries.find((e) => e.id === opener)!;
  return { page: `bill/${name}`, title: o.title, purpose: o.summary, steps: [], notes: [], buttons: pick(ids) };
};
/** Buttons drawn only inside a window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["bill-ask", "bill-move", "cart-remove", "close-add-tab", "close-ask", "close-confirm", "close-customer", "close-guest", "close-new-customer", "close-pay", "close-refund", "close-refund-currency", "close-rest", "close-tab-person", "close-tab-remove", "close-take-back", "close-way", "discount-remove", "discount-type", "line-put-back", "line-wasted", "money-cancel", "move-to", "pay-change-currency", "pay-extra", "pay-left", "pay-method", "pay-save", "saved-note"]);

export const billWindows = {
  windows: {
    cart: win("cart", "cart-line", ["cart-remove", "saved-note"]),
    sheet: win("sheet", "bill-sheet", ["bill-ask", "bill-move"]),
    join: win("join", "join-qr", []),
    move: win("move", "bill-move", ["move-to"]),
    line: win("line", "line", ["line-wasted", "line-put-back"]),
    discount: win("discount", "discount", ["discount-remove", "discount-type"]),
    pay: win("pay", "pay", ["pay-method", "pay-extra", "pay-change-currency", "pay-left", "pay-save"]),
    money: win("money", "money", ["money-cancel"]),
    close: win("close", "close-bill", ["pay-method", "pay-extra", "pay-change-currency", "pay-left", "close-pay", "close-ask", "close-add-tab", "close-confirm", "close-refund", "close-refund-currency", "close-rest", "close-way", "close-guest", "close-take-back", "close-tab-person", "close-tab-remove", "close-customer", "close-new-customer"]),
  },
};

export const billHelp: PageHelp = {
  page: "bill",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: billWindows.windows,
};

// apps/staff/app/(shared)/suppliers/suppliers.help.ts — the help of the Suppliers page and of every button on it
// (CLAUDE.md section 7, ONLY WHAT MATTERS). Cancelling money and removing a supplier carry a warning.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type HelpEntry, type PageHelp } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
    { id: "supplier", title: "help.supplier.title", summary: "help.supplier.summary", steps: ["help.supplier.step.1"] },
    { id: "supplier-add", title: "add_supplier", summary: "help.add.summary", steps: ["help.add.step.1"], needs: ["receive_stock"] },
    { id: "supplier-edit", title: "edit", summary: "help.edit.summary", steps: ["help.edit.step.1"], needs: ["receive_stock"] },
    { id: "supplier-active", title: "field.active", summary: "help.active.summary", steps: ["help.active.step.1"], needs: ["receive_stock"] },
    { id: "supplier-remove", title: "remove", summary: "help.remove.summary", steps: ["help.remove.step.1"], warnings: ["help.remove.warning"], needs: ["receive_stock"] },
    { id: "invoice", title: "help.invoice.title", summary: "help.invoice.summary", steps: ["help.invoice.step.1"] },
    { id: "invoice-add", title: "new_invoice", summary: "help.new_invoice.summary", steps: ["help.new_invoice.step.1"], needs: ["receive_stock"] },
    { id: "invoice-currency", title: "invoice_currency", summary: "help.currency.summary", steps: ["help.currency.step.1"] },
    { id: "invoice-save", title: "open_invoice", summary: "help.open.summary", steps: ["help.open.step.1"], needs: ["receive_stock"] },
    { id: "receive", title: "receive", summary: "help.receive.summary", steps: ["help.receive.step.1", "help.receive.step.2"], needs: ["receive_stock"] },
    { id: "receive-product", title: "help.product.title", summary: "help.product.summary", steps: ["help.product.step.1"] },
    { id: "receive-save", title: "receive_save", summary: "help.receive_save.summary", steps: ["help.receive_save.step.1"], needs: ["receive_stock"] },
    { id: "invoice-pay", title: "pay", summary: "help.pay.summary", steps: ["help.pay.step.1", "help.pay.step.2"], needs: ["pay_suppliers"] },
    { id: "pay-left", title: "help.exact.title", summary: "help.exact.summary", steps: ["help.exact.step.1"] },
    { id: "pay-type", title: "kind", summary: "help.type.summary", steps: ["help.type.step.1"] },
    { id: "pay-method", title: "paid_by", summary: "help.method.summary", steps: ["help.method.step.1"] },
    { id: "pay-save", title: "help.pay_save.title", summary: "help.pay_save.summary", steps: ["help.pay_save.step.1"], needs: ["pay_suppliers"] },
    { id: "money", title: "help.money.title", summary: "help.money.summary", steps: ["help.money.step.1"] },
    { id: "money-cancel", title: "cancel_money", summary: "help.cancel.summary", steps: ["help.cancel.step.1"], warnings: ["help.cancel.warning"], needs: ["cancel_supplier_payment"] },
    { id: "invoice-discount", title: "discount", summary: "help.discount.summary", steps: ["help.discount.step.1"], needs: ["receive_stock"] },
    { id: "discount-type", title: "kind", summary: "help.discount_type.summary", steps: ["help.discount_type.step.1"], needs: ["receive_stock"] },
    { id: "discount-remove", title: "remove", summary: "help.discount_remove.summary", steps: ["help.discount_remove.step.1"], needs: ["receive_stock"] },
    tableHelp,
    installHelp,
    sidebarHelp,
    signOutHelp,
];
const pick = (ids: string[]) => ids.map((id) => entries.find((e) => e.id === id)!);
/** A window's help: the title and one line of the page button that opens it, and only the buttons inside the window
 *  (owner, 2026-12-08: each window explains itself from its own "?"; plain buttons such as Save are not explained). */
const win = (name: string, opener: string, ids: string[]): PageHelp => {
  const o = entries.find((e) => e.id === opener)!;
  return { page: `suppliers/${name}`, title: o.title, purpose: o.summary, steps: [], notes: [], buttons: pick(ids) };
};
/** Buttons drawn only inside a window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["discount-remove", "discount-type", "invoice-currency", "invoice-discount", "invoice-pay", "invoice-save", "money", "money-cancel", "pay-left", "pay-method", "pay-save", "pay-type", "receive", "receive-product", "receive-save", "supplier-active", "supplier-remove"]);

export const suppliersWindows = {
  windows: {
    invoice: win("invoice", "invoice", ["money", "invoice-discount", "invoice-pay", "receive"]),
    supplier: win("supplier", "supplier-edit", ["supplier-remove", "supplier-active"]),
    new_invoice: win("new_invoice", "invoice-add", ["invoice-save", "invoice-currency"]),
    receive: win("receive", "receive", ["receive-save", "receive-product"]),
    pay: win("pay", "invoice-pay", ["pay-save", "pay-type", "pay-method", "pay-left"]),
    money: win("money", "money", ["money-cancel"]),
    discount: win("discount", "invoice-discount", ["discount-remove", "discount-type"]),
  },
};

export const suppliersHelp: PageHelp = {
  page: "suppliers",
  needs: ["view_reports", "receive_stock", "pay_suppliers", "cancel_supplier_payment"],   // what the page needs to show its rows, any one (allowed.tsx)
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: suppliersWindows.windows,
};

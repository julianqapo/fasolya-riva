// apps/staff/app/(shared)/customers/customers.help.ts — the help of the Customers page and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS). A write-off and removing a customer carry a warning.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type HelpEntry, type PageHelp } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
    { id: "customers-filter", title: "filter.label", summary: "help.filter.summary", steps: ["help.filter.step.1"] },
    { id: "customer", title: "help.customer.title", summary: "help.customer.summary", steps: ["help.customer.step.1"] },
    { id: "customer-add", title: "add", summary: "help.add.summary", steps: ["help.add.step.1"], needs: ["manage_customers"] },
    { id: "customer-edit", title: "edit", summary: "help.edit.summary", steps: ["help.edit.step.1"], needs: ["manage_customers"] },
    { id: "customer-active", title: "field.active", summary: "help.active.summary", steps: ["help.active.step.1"], needs: ["manage_customers"] },
    { id: "customer-remove", title: "remove", summary: "help.remove.summary", steps: ["help.remove.step.1"], warnings: ["help.remove.warning"], needs: ["manage_customers"] },
    { id: "customer-remove-confirm", title: "remove", summary: "help.remove.summary", steps: ["help.remove.step.1"], warnings: ["help.remove.warning"], needs: ["manage_customers"] },
    { id: "debt-pay", title: "pay_debt", summary: "help.pay.summary", steps: ["help.pay.step.1", "help.pay.step.2"], warnings: ["help.pay.change"], needs: ["take_payment"] },
    { id: "pay-method", title: "paid_by", summary: "help.method.summary", steps: ["help.method.step.1"] },
    { id: "pay-change-currency", title: "change_in", summary: "help.change_currency.summary", steps: ["help.change_currency.step.1"] },
    { id: "pay-save", title: "pay_save", summary: "help.pay_save.summary", steps: ["help.pay_save.step.1"], needs: ["take_payment"] },
    { id: "debt-write-off", title: "write_off", summary: "help.write_off.summary", steps: ["help.write_off.step.1"], warnings: ["help.write_off.warning"], needs: ["corrections"] },
    { id: "write-off-save", title: "write_off_save", summary: "help.write_off_save.summary", steps: ["help.write_off_save.step.1"], warnings: ["help.write_off.warning"], needs: ["corrections"] },
    { id: "debt-pick", title: "help.debt_pick.title", summary: "help.debt_pick.summary", steps: ["help.debt_pick.step.1"] },
    { id: "back", title: "title", summary: "help.back.summary", steps: ["help.back.step.1"] },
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
  return { page: `customers/${name}`, title: o.title, purpose: o.summary, steps: [], notes: [], buttons: pick(ids) };
};
/** Buttons drawn only inside a window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["customer-active", "customer-remove", "customer-remove-confirm", "pay-change-currency", "pay-method", "pay-save", "write-off-save"]);

export const customersWindows = {
  windows: {
    customer: win("customer", "customer-edit", ["customer-remove", "customer-active"]),
    remove: win("remove", "customer-remove", ["customer-remove-confirm"]),
    debt: win("debt", "debt-pay", ["write-off-save", "pay-save", "pay-method", "pay-change-currency"]),
  },
};

export const customersHelp: PageHelp = {
  page: "customers",
  needs: ["corrections", "manage_customers", "take_payment"],   // what the page needs to show its rows, any one (allowed.tsx)
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: customersWindows.windows,
};

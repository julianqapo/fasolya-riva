// apps/staff/app/(shared)/customers/customers.help.ts — the help of the Customers page and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS). A write-off and removing a customer carry a warning.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type PageHelp } from "@fasolya/ui/help";

export const customersHelp: PageHelp = {
  page: "customers",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1"],
  buttons: [
    { id: "customers-filter", title: "filter.label", summary: "help.filter.summary", steps: ["help.filter.step.1"] },
    { id: "customer", title: "help.customer.title", summary: "help.customer.summary", steps: ["help.customer.step.1"] },
    { id: "customer-add", title: "add", summary: "help.add.summary", steps: ["help.add.step.1"] },
    { id: "customer-edit", title: "edit", summary: "help.edit.summary", steps: ["help.edit.step.1"] },
    { id: "customer-save", title: "save", summary: "help.save.summary", steps: ["help.save.step.1"] },
    { id: "customer-active", title: "field.active", summary: "help.active.summary", steps: ["help.active.step.1"] },
    { id: "customer-remove", title: "remove", summary: "help.remove.summary", steps: ["help.remove.step.1"], warnings: ["help.remove.warning"] },
    { id: "debt-pay", title: "pay_debt", summary: "help.pay.summary", steps: ["help.pay.step.1", "help.pay.step.2"] },
    { id: "pay-method", title: "paid_by", summary: "help.method.summary", steps: ["help.method.step.1"] },
    { id: "pay-save", title: "pay_save", summary: "help.pay_save.summary", steps: ["help.pay_save.step.1"] },
    { id: "debt-write-off", title: "write_off", summary: "help.write_off.summary", steps: ["help.write_off.step.1"], warnings: ["help.write_off.warning"] },
    { id: "write-off-save", title: "write_off_save", summary: "help.write_off_save.summary", steps: ["help.write_off_save.step.1"], warnings: ["help.write_off.warning"] },
    { id: "debt-pick", title: "help.debt_pick.title", summary: "help.debt_pick.summary", steps: ["help.debt_pick.step.1"] },
    { id: "back", title: "title", summary: "help.back.summary", steps: ["help.back.step.1"] },
    { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    tableHelp,
    installHelp,
    sidebarHelp,
    signOutHelp,
  ],
};

// apps/staff/app/(shared)/expenses/expenses.help.ts — the help of the Expenses page and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS). Cancelling and removing a kind carry a warning.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type PageHelp } from "@fasolya/ui/help";

export const expensesHelp: PageHelp = {
  page: "expenses",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: [
    { id: "part", title: "show", summary: "help.part.summary", steps: ["help.part.step.1"] },
    { id: "expense-add", title: "add_expense", summary: "help.add.summary", steps: ["help.add.step.1", "help.add.step.2"] },
    { id: "expense-method", title: "paid_by", summary: "help.method.summary", steps: ["help.method.step.1"] },
    { id: "expense-save", title: "save_expense", summary: "help.save.summary", steps: ["help.save.step.1"] },
    { id: "expense", title: "help.expense.title", summary: "help.expense.summary", steps: ["help.expense.step.1"] },
    { id: "expense-kind-add", title: "add_kind", summary: "help.kind_first.summary", steps: ["help.kind_first.step.1"] },
    { id: "kinds", title: "kinds", summary: "help.kinds.summary", steps: ["help.kinds.step.1"] },
    { id: "kind-add", title: "add", summary: "help.kind_add.summary", steps: ["help.kind_add.step.1"] },
    { id: "kind-save", title: "save", summary: "help.kind_save.summary", steps: ["help.kind_save.step.1"] },
    { id: "kind-remove", title: "remove", summary: "help.kind_remove.summary", steps: ["help.kind_remove.step.1"], warnings: ["help.kind_remove.warning"] },
    { id: "cash-add", title: "cash_in_out", summary: "help.cash.summary", steps: ["help.cash.step.1", "help.cash.step.2"] },
    { id: "cash-way", title: "what", summary: "help.way.summary", steps: ["help.way.step.1"] },
    { id: "cash-save", title: "save", summary: "help.cash_save.summary", steps: ["help.cash_save.step.1"] },
    { id: "cash-move", title: "help.move.title", summary: "help.move.summary", steps: ["help.move.step.1"] },
    { id: "cancel-confirm", title: "cancel_it", summary: "help.cancel.summary", steps: ["help.cancel.step.1"], warnings: ["help.cancel.warning"] },
    { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    tableHelp,
    installHelp,
    sidebarHelp,
    signOutHelp,
  ],
};

// apps/staff/app/(shared)/expenses/expenses.help.ts — the help of the Expenses page and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS). Cancelling and removing a kind carry a warning.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type HelpEntry, type PageHelp } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
    { id: "part", title: "show", summary: "help.part.summary", steps: ["help.part.step.1"] },
    { id: "expense-add", title: "add_expense", summary: "help.add.summary", steps: ["help.add.step.1", "help.add.step.2"], needs: ["expenses"] },
    { id: "expense-method", title: "paid_by", summary: "help.method.summary", steps: ["help.method.step.1"] },
    { id: "expense-save", title: "save_expense", summary: "help.save.summary", steps: ["help.save.step.1"], needs: ["expenses"] },
    { id: "expense", title: "help.expense.title", summary: "help.expense.summary", steps: ["help.expense.step.1"] },
    { id: "expense-kind-add", title: "add_kind", summary: "help.kind_first.summary", steps: ["help.kind_first.step.1"], needs: ["expenses"] },
    { id: "kinds", title: "kinds", summary: "help.kinds.summary", steps: ["help.kinds.step.1"] },
    { id: "kind-add", title: "add", summary: "help.kind_add.summary", steps: ["help.kind_add.step.1"], needs: ["expenses"] },
    { id: "kind-remove", title: "remove", summary: "help.kind_remove.summary", steps: ["help.kind_remove.step.1"], warnings: ["help.kind_remove.warning"], needs: ["expenses"] },
    { id: "cash-add", title: "cash_in_out", summary: "help.cash.summary", steps: ["help.cash.step.1", "help.cash.step.2"], needs: ["cash_drawer"] },
    { id: "cash-way", title: "what", summary: "help.way.summary", steps: ["help.way.step.1"] },
    { id: "cash-move", title: "help.move.title", summary: "help.move.summary", steps: ["help.move.step.1"] },
    { id: "cancel-confirm", title: "cancel_it", summary: "help.cancel.summary", steps: ["help.cancel.step.1"], warnings: ["help.cancel.warning"], needs: ["cancel_expense", "cancel_cash_drawer"] },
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
  return { page: `expenses/${name}`, title: o.title, purpose: o.summary, steps: [], notes: [], buttons: pick(ids) };
};
/** Buttons drawn only inside a window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["cancel-confirm", "cash-way", "expense-kind-add", "expense-method", "expense-save", "kind-add", "kind-remove"]);

export const expensesWindows = {
  windows: {
    add: win("add", "expense-add", ["expense-save", "expense-kind-add", "expense-method"]),
    kinds: win("kinds", "kinds", ["kind-add", "kind-remove"]),
    cash: win("cash", "cash-add", ["cash-way"]),
    cancel: win("cancel", "expense", ["cancel-confirm"]),
  },
};

export const expensesHelp: PageHelp = {
  page: "expenses",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: expensesWindows.windows,
};

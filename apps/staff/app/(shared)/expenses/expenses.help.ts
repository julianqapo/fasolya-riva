// apps/staff/app/(shared)/expenses/expenses.help.ts — the help of the Expenses page: how-to questions, each with its steps
// in order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13: "explain things that are complicated and how to do
// them, what to press and what is the right order"). Its panel stays open while the person works (HelpPanel.tsx), so the
// page's windows have no "?" of their own. Each button keeps only its mark: its id, and the permission it needs (allowed.ts).
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type HelpMark, type PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "part" },
  { id: "expense-add", needs: ["expenses"] },
  { id: "expense-method" },
  { id: "expense-save", needs: ["expenses"] },
  { id: "expense" },
  { id: "expense-kind-add", needs: ["expenses"] },
  { id: "kinds" },
  { id: "kind-add", needs: ["expenses"] },
  { id: "kind-remove", needs: ["expenses"] },
  { id: "cash-add", needs: ["cash_drawer"] },
  { id: "cash-way" },
  { id: "cash-method" },
  { id: "cash-move" },
  { id: "cancel-confirm", needs: ["cancel_expense", "cancel_cash_drawer"] },
  { id: tableHelp.id },
  { id: installHelp.id },
  { id: sidebarHelp.id },
  { id: signOutHelp.id },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const expensesHelp: PageHelp = {
  page: "expenses",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("expense", 5), q("cash", 4), q("tips", 4), q("cancel", 3, true), q("kinds", 4, true), q("supplier", 1), q("failed", 3)],
};

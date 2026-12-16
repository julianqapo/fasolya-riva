// apps/staff/app/(shared)/customers/customers.help.ts — the help of this page (customers): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "customers-filter" },
  { id: "customer" },
  { id: "customer-add", needs: ["manage_customers"] },
  { id: "customer-edit", needs: ["manage_customers"] },
  { id: "debt-pay", needs: ["take_payment"] },
  { id: "debt-write-off", needs: ["corrections"] },
  { id: "debt-pick" },
  { id: "back" },
  { id: "table-sort" },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
  { id: "customer-remove", needs: ["manage_customers"] },
  { id: "customer-active", needs: ["manage_customers"] },
  { id: "customer-remove-confirm", needs: ["manage_customers"] },
  { id: "write-off-save", needs: ["corrections"] },
  { id: "pay-save", needs: ["take_payment"] },
  { id: "pay-method" },
  { id: "pay-change-currency" },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const customersHelp: PageHelp = {
  page: "customers",
  needs: ["corrections","manage_customers","take_payment"],
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("add", 3), q("pay", 3, true), q("writeoff", 2, true), q("edit", 3, true), q("owe", 2), q("failed", 3)],
};

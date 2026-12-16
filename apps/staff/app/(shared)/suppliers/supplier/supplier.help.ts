// apps/staff/app/(shared)/suppliers/supplier/supplier.help.ts — the help of a supplier's own page: how-to questions, each with
// its steps in order (CLAUDE.md section 7, HELP IS QUESTIONS). Its panel stays open while the person works (HelpPanel.tsx),
// so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the permission it needs
// (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "supplier-edit", needs: ["receive_stock"] },
  { id: "invoice" },
  { id: "invoices-filter" },
  { id: "invoice-add", needs: ["receive_stock"] },
  { id: "invoice-save", needs: ["receive_stock"] },
  { id: "invoice-currency" },
  { id: "due-edit", needs: ["receive_stock"] },
  { id: "due-clear", needs: ["receive_stock"] },
  { id: "table-sort" },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
  { id: "money" },
  { id: "invoice-discount", needs: ["receive_stock"] },
  { id: "invoice-pay", needs: ["pay_suppliers"] },
  { id: "receive", needs: ["receive_stock"] },
  { id: "receive-save", needs: ["receive_stock"] },
  { id: "paper-scan" },
  { id: "paper-scan-line" },
  { id: "paper-pick" },
  { id: "paper-new", needs: ["manage_menu"] },
  { id: "paper-remove" },
  { id: "pay-save", needs: ["pay_suppliers"] },
  { id: "pay-type" },
  { id: "pay-method" },
  { id: "pay-left" },
  { id: "money-cancel", needs: ["cancel_supplier_payment"] },
  { id: "discount-remove", needs: ["receive_stock"] },
  { id: "discount-type", needs: ["receive_stock"] },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const supplierHelp: PageHelp = {
  page: "supplier",
  needs: ["view_reports","receive_stock","pay_suppliers","cancel_supplier_payment"],
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("receive", 6, true), q("pay", 5), q("due", 3), q("overdue", 3), q("refund", 3), q("discount", 3), q("cancel", 2, true),
    q("supplier", 3, true)],
};

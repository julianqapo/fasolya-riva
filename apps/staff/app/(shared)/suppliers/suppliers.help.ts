// apps/staff/app/(shared)/suppliers/suppliers.help.ts — the help of this page (suppliers): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "supplier" },
  { id: "supplier-add", needs: ["receive_stock"] },
  { id: "supplier-edit", needs: ["receive_stock"] },
  { id: "invoice" },
  { id: "invoice-add", needs: ["receive_stock"] },
  { id: "table-sort" },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
  { id: "money" },
  { id: "invoice-discount", needs: ["receive_stock"] },
  { id: "invoice-pay", needs: ["pay_suppliers"] },
  { id: "receive", needs: ["receive_stock"] },
  { id: "supplier-remove", needs: ["receive_stock"] },
  { id: "supplier-active", needs: ["receive_stock"] },
  { id: "invoice-save", needs: ["receive_stock"] },
  { id: "invoice-currency" },
  { id: "receive-save", needs: ["receive_stock"] },
  { id: "receive-product" },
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

export const suppliersHelp: PageHelp = {
  page: "suppliers",
  needs: ["view_reports","receive_stock","pay_suppliers","cancel_supplier_payment"],
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("receive", 5), q("pay", 4), q("refund", 3), q("discount", 3), q("cancel", 2, true), q("supplier", 3, true)],
};

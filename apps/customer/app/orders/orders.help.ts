// apps/customer/app/orders/orders.help.ts — the help of this page (orders): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id.
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "order" },
  { id: "cancel-order" },
  { id: "restore-order" },
  { id: "order-again" },
  { id: "history-link" },
  { id: "retry" },
  { id: "tabs" },
  { id: "sidebar" },
  { id: "install" },
  { id: "brand" },
  { id: "back" },
  { id: "scan" },
  { id: "bell" },
  { id: "alert" },
  { id: "alert-phone" },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const ordersHelp: PageHelp = {
  page: "orders",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("follow", 3), q("cancel", 2, true)],
};

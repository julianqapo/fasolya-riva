// apps/staff/app/(shared)/online-orders/online-orders.help.ts — the help of this page (online-orders): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "orders-view" },
  { id: "approved-order" },
  { id: "order-next", needs: ["online_orders"] },
  { id: "order-cancel", needs: ["online_orders"] },
  { id: "orders-filter" },
  { id: "back" },
  { id: "pick" },
  { id: "approve", needs: ["online_orders"] },
  { id: "line" },
  { id: "reject", needs: ["online_orders"] },
  { id: "call" },
  { id: "conflict-open" },
  { id: "table-sort" },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
  { id: "order-cancel-save", needs: ["online_orders"] },
  { id: "order-wasted", needs: ["online_orders"] },
  { id: "reject-confirm", needs: ["online_orders"] },
  { id: "quick-reason" },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const onlineOrdersHelp: PageHelp = {
  page: "online-orders",
  needs: ["online_orders"],
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("answer", 3, true), q("leave", 3), q("reject", 3, true), q("follow", 2, true), q("cancel", 3, true), q("expire", 2)],
};

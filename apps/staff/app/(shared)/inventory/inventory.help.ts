// apps/staff/app/(shared)/inventory/inventory.help.ts — the help of this page (inventory): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "inventory-filter" },
  { id: "stock-item" },
  { id: "batch" },
  { id: "batch-loss", needs: ["stock_loss"] },
  { id: "batch-correct", needs: ["receive_stock"] },
  { id: "batch-remove", needs: ["receive_stock"] },
  { id: "loss", needs: ["stock_loss"] },   // cancelling a loss row: cancel_movement checks stock_loss
  { id: "produce", needs: ["receive_stock"] },
  { id: "low-limit", needs: ["receive_stock"] },
  { id: "low-limit-save", needs: ["receive_stock"] },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
  { id: "table-sort" },
  { id: "loss-save", needs: ["stock_loss"] },
  { id: "loss-kind" },
  { id: "remove-confirm", needs: ["receive_stock"] },
  { id: "loss-cancel", needs: ["stock_loss"] },
  { id: "produce-save", needs: ["receive_stock"] },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const inventoryHelp: PageHelp = {
  page: "inventory",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("low", 3), q("out", 3), q("correct", 3), q("delete", 2, true), q("made", 2), q("undo", 2, true), q("bought", 2), q("failed", 3)],
};

// apps/staff/app/(shared)/corrections/corrections.help.ts — the help of this page (corrections): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "period" },
  { id: "bill" },
  { id: "fix-payment", needs: ["corrections"] },
  { id: "money-back", needs: ["corrections"] },
  { id: "items-back", needs: ["corrections"] },
  { id: "back" },
  { id: "late-give-back", needs: ["corrections"] },
  { id: "overpayment-back", needs: ["corrections"] },
  { id: "overpayment-back-save", needs: ["corrections"] },
  { id: "table-sort" },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
  { id: "tab-person" },
  { id: "method" },
  { id: "back-currency" },
  { id: "money-back-save", needs: ["corrections"] },
  { id: "items-back-save", needs: ["corrections"] },
  { id: "items-count" },
  { id: "to-stock" },
  { id: "todays-rate", needs: ["corrections"] },
  { id: "fix-save", needs: ["corrections"] },
  { id: "back-how" },
  { id: "give-back-save", needs: ["corrections"] },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const correctionsHelp: PageHelp = {
  page: "corrections",
  needs: ["corrections"],
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("money", 4, true), q("items", 4, true), q("payment", 3, true), q("late", 3, true), q("debt", 2), q("failed", 3)],
};

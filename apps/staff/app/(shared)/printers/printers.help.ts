// apps/staff/app/(shared)/printers/printers.help.ts — the help of this page (printers): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "printer" },
  { id: "section", needs: ["manage_printers"] },
  { id: "bills", needs: ["manage_printers"] },
  { id: "print-cancelled", needs: ["manage_printers"] },
  { id: "test" },
  { id: "name", needs: ["manage_printers"] },
  { id: "look" },
  { id: "forget", needs: ["manage_printers"] },
  { id: "back" },
  { id: "table-sort" },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
  { id: "paper", needs: ["manage_printers"] },
  { id: "forget-confirm", needs: ["manage_printers"] },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const printersHelp: PageHelp = {
  page: "printers",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("setup", 4), q("bills", 2), q("cancelled", 2), q("missing", 2), q("forget", 2, true)],
};

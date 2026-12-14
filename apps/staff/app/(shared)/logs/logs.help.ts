// apps/staff/app/(shared)/logs/logs.help.ts — the help of this page (logs): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "log-period" },
  { id: "log-row" },
  { id: "log-who" },
  { id: "back" },
  { id: "retry" },
  { id: "table-sort" },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const logsHelp: PageHelp = {
  page: "logs",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("find", 4), q("mine", 2)],
};

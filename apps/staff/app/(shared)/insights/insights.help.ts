// apps/staff/app/(shared)/insights/insights.help.ts — the help of this page (insights): how-to questions, each with its
// steps in order (CLAUDE.md section 7, HELP IS QUESTIONS). Its panel stays open while the person works (HelpPanel.tsx), so
// the page has no "?" of its own anywhere else. Each button keeps only its mark: its id, and the permission it needs
// (allowed.ts): the whole page needs advanced_reports (ADVANCED REPORTS RULE, 0346).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "tab" },
  { id: "period" },
  { id: "supplier-filter" },
  { id: "days" },
  { id: "retry" },
  { id: "table-sort" },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const insightsHelp: PageHelp = {
  page: "insights",
  needs: ["advanced_reports"],
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("buy", 3), q("shopping", 3), q("forecast", 4, true), q("expiry", 2), q("suppliers", 5), q("waste", 2), q("profit", 3), q("busy", 2)],
};

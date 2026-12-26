// apps/staff/app/setup/setup.help.ts — the help of this page (setup): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "setup-ask" },
  { id: "show-password" },
  { id: "setup-again" },
  { id: "setup-open" },
  { id: "setup-check" },
  { id: "setup-start-again" },
  { id: "setup-again-go" },
  { id: "setup-sign-out" },
  { id: "setup-sign-out-go" },
  { id: "setup-unsent-list" },
  { id: "setup-network" },
  { id: "setup-network-change" },
  { id: "setup-network-login" },
  { id: "setup-update" },
  { id: "retry" },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const setupHelp: PageHelp = {
  page: "setup",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("ask", 3, true), q("stuck", 3), q("network", 3), q("again", 3, true), q("signout", 3, true)],
};

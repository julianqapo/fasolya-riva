// apps/staff/app/(shared)/staff/staff.help.ts — the help of this page (staff): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "person" },
  { id: "person-add", needs: ["owner"] },
  { id: "person-edit", needs: ["owner"] },
  { id: "person-active", needs: ["owner"] },
  { id: "person-remove", needs: ["owner"] },
  { id: "permission", needs: ["grant_permissions"] },
  { id: "back" },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
  { id: "person-remove-confirm", needs: ["owner"] },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const staffHelp: PageHelp = {
  page: "staff",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("add", 4), q("permission", 3), q("password", 3), q("stop", 2, true)],
};

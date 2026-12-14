// apps/staff/app/(restaurant)/kitchen/kitchen.help.ts — the help of this page (kitchen): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "kitchen-filter" },
  { id: "kitchen-sections" },
  { id: "kitchen-alert" },
  { id: "kitchen-sound-on" },
  { id: "dish-ready", needs: ["take_orders"] },
  { id: "ticket-ready", needs: ["take_orders"] },
  { id: "retry" },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
  { id: "kitchen-alert-sound" },
  { id: "kitchen-alert-flash" },
  { id: "kitchen-alert-seconds" },
  { id: "kitchen-alert-test" },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const kitchenHelp: PageHelp = {
  page: "kitchen",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("ready", 3), q("sections", 3), q("alert", 3)],
};

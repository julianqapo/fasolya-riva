// apps/staff/app/(restaurant)/floor/floor.help.ts — the help of this page (floor): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "floor-filter" },
  { id: "table" },
  { id: "open-bill", needs: ["take_orders"] },
  { id: "bill-ask", needs: ["take_orders"] },
  { id: "bill-move", needs: ["take_orders"] },
  { id: "table-edit", needs: ["manage_places"] },
  { id: "takeaway", needs: ["take_orders"] },
  { id: "table-add", needs: ["manage_places"] },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
  { id: "table-remove", needs: ["manage_places"] },
  { id: "table-available", needs: ["manage_places"] },
  { id: "move-to", needs: ["take_orders"] },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const floorHelp: PageHelp = {
  page: "floor",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("open", 3), q("takeaway", 2), q("move", 2), q("ask", 2), q("tables", 3, true)],
};

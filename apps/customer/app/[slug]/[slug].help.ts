// apps/customer/app/[slug]/[slug].help.ts — the help of this page (place): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Only a signed-in customer has the "?" here: a
// visitor's frame has none (customer-shell.tsx: VisitorShell; owner, 2026-12-20). Each button keeps only its mark: its id.
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "kind" },
  { id: "section" },
  { id: "menu-view" },
  { id: "dish-photo" },
  { id: "qty" },
  { id: "note" },
  { id: "pick-phone" },
  { id: "pick-address" },
  { id: "view-order" },
  { id: "place-order" },
  { id: "pin" },
  { id: "seat" },
  { id: "retry" },
  { id: "tabs" },
  { id: "sidebar" },
  { id: "install" },
  { id: "brand" },
  { id: "back" },
  { id: "scan" },
  { id: "bell" },
  { id: "alert" },
  { id: "alert-phone" },
  { id: "sign-in" },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const placeHelp: PageHelp = {
  page: "place",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("order", 4, true), q("view", 2), q("pin", 2)],
};

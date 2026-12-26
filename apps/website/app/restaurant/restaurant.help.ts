// apps/website/app/restaurant/restaurant.help.ts — the help of this page (website-restaurant): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id.
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "section" },
  { id: "start" },
  { id: "customer-app" },
  { id: "staff-app" },
  { id: "see-features" },
  { id: "feature-group" },
  { id: "feature" },
  { id: "choices" },
  { id: "privacy" },
  { id: "download" },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const restaurantHelp: PageHelp = {
  page: "website-restaurant",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("start", 3), q("features", 3), q("apps", 2), q("install", 3, true), q("choices", 2)],
};

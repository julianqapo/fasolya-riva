// apps/staff/app/(restaurant)/bookings/bookings.help.ts — the help of this page (bookings): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "day" },
  { id: "booking-add", needs: ["take_orders"] },
  { id: "booking" },
  { id: "booking-edit", needs: ["take_orders"] },
  { id: "booking-deposit", needs: ["take_orders"] },
  { id: "booking-arrived", needs: ["take_orders"] },
  { id: "booking-cancel", needs: ["take_orders"] },
  { id: "back" },
  { id: "table-sort" },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
  { id: "table-pick" },
  { id: "booking-people" },
  { id: "deposit-save", needs: ["take_orders"] },
  { id: "deposit-method" },
  { id: "arrived-save", needs: ["take_orders"] },
  { id: "cancel-save", needs: ["take_orders"] },
  { id: "cancel-kind" },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const bookingsHelp: PageHelp = {
  page: "bookings",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("add", 4), q("deposit", 3), q("arrived", 3), q("change", 2), q("cancel", 3, true), q("failed", 3)],
};

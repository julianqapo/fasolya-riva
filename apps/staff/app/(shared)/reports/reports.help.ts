// apps/staff/app/(shared)/reports/reports.help.ts — the help of the Reports page and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS).
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type PageHelp } from "@fasolya/ui/help";

export const reportsHelp: PageHelp = {
  page: "reports",
  needs: ["view_reports"],   // what the page needs to show its rows, any one (allowed.tsx)
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2"],
  notes: ["help.note.1", "help.note.2"],
  buttons: [
    { id: "period", title: "period.label", summary: "help.period.summary", steps: ["help.period.step.1"] },
    { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    tableHelp,
    installHelp,
    sidebarHelp,
    signOutHelp,
  ],
};

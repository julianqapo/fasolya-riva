// apps/staff/app/(shared)/logs/logs.help.ts — the help of the Activity log and of every button on it (CLAUDE.md section 7,
// ONLY WHAT MATTERS).
import { panelHelp, sidebarHelp, signOutHelp, type PageHelp } from "@fasolya/ui/help";

export const logsHelp: PageHelp = {
  page: "logs",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: [
    { id: "log-period", title: "period.label", summary: "help.period.summary", steps: ["help.period.step.1"] },
    { id: "log-row", title: "help.row.title", summary: "help.row.summary", steps: ["help.row.step.1"] },
    { id: "log-more", title: "older", summary: "help.more.summary", steps: ["help.more.step.1"] },
    { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    panelHelp,
    sidebarHelp,
    signOutHelp,
  ],
};

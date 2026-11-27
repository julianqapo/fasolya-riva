// apps/staff/app/(restaurant)/dashboard/dashboard.help.ts — the help of the Dashboard and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS).
import { panelHelp, sidebarHelp, signOutHelp, type PageHelp } from "@fasolya/ui/help";

export const dashboardHelp: PageHelp = {
  page: "dashboard",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2"],
  notes: ["help.note.1", "help.note.2"],
  buttons: [
    { id: "card", title: "help.card.title", summary: "help.card.summary", steps: ["help.card.step.1"] },
    { id: "refresh", title: "refresh", summary: "help.refresh.summary", steps: ["help.refresh.step.1"] },
    panelHelp,
    sidebarHelp,
    signOutHelp,
  ],
};

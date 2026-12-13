// apps/staff/app/(restaurant)/kitchen/kitchen.help.ts — the help of the Kitchen page and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS).
import { installHelp, sidebarHelp, signOutHelp, type PageHelp } from "@fasolya/ui/help";

export const kitchenHelp: PageHelp = {
  page: "kitchen",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2"],
  notes: ["help.note.1"],
  buttons: [
    { id: "kitchen-filter", title: "filter.label", summary: "help.filter.summary", steps: ["help.filter.step.1"] },
    { id: "kitchen-sections", title: "sections.label", summary: "help.sections.summary", steps: ["help.sections.step.1"] },
    { id: "dish-ready", title: "help.dish.title", summary: "help.dish.summary", steps: ["help.dish.step.1"], needs: ["take_orders"] },
    { id: "ticket-ready", title: "all_ready", summary: "help.all.summary", steps: ["help.all.step.1"], needs: ["take_orders"] },
    { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    installHelp,
    sidebarHelp,
    signOutHelp,
  ],
};

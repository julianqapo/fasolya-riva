// apps/staff/app/(restaurant)/floor/floor.help.ts — the help of the Floor page and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS). Removing a table carries a warning.
import { installHelp, sidebarHelp, signOutHelp, type PageHelp } from "@fasolya/ui/help";

export const floorHelp: PageHelp = {
  page: "floor",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1"],
  buttons: [
    { id: "floor-filter", title: "filter.label", summary: "help.filter.summary", steps: ["help.filter.step.1"] },
    { id: "table", title: "help.table.title", summary: "help.table.summary", steps: ["help.table.step.1", "help.table.step.2"] },
    { id: "open-bill", title: "open_bill", summary: "help.open.summary", steps: ["help.open.step.1"] },
    { id: "bill-ask", title: "bill_ask", summary: "help.ask.summary", steps: ["help.ask.step.1"] },
    { id: "bill-move", title: "move", summary: "help.move.summary", steps: ["help.move.step.1", "help.move.step.2"] },
    { id: "move-to", title: "move", summary: "help.moveto.summary", steps: ["help.moveto.step.1"] },
    { id: "table-edit", title: "table.edit", summary: "help.edit.summary", steps: ["help.edit.step.1"] },
    { id: "takeaway", title: "takeaway", summary: "help.takeaway.summary", steps: ["help.takeaway.step.1"] },
    { id: "table-add", title: "table.add", summary: "help.add.summary", steps: ["help.add.step.1"] },
    { id: "table-save", title: "save", summary: "help.save.summary", steps: ["help.save.step.1"] },
    { id: "table-available", title: "field.available", summary: "help.available.summary", steps: ["help.available.step.1"] },
    { id: "table-remove", title: "remove", summary: "help.remove.summary", steps: ["help.remove.step.1"], warnings: ["help.remove.warning"] },
    { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    installHelp,
    sidebarHelp,
    signOutHelp,
  ],
};

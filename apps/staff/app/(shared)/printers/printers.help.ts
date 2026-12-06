// apps/staff/app/(shared)/printers/printers.help.ts — the help of the Printers page and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS). Forgetting a printer carries a warning.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type PageHelp } from "@fasolya/ui/help";

export const printersHelp: PageHelp = {
  page: "printers",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: [
    { id: "printer", title: "help.printer.title", summary: "help.printer.summary", steps: ["help.printer.step.1"] },
    { id: "section", title: "help.section.title", summary: "help.section.summary", steps: ["help.section.step.1"] },
    { id: "bills", title: "help.bills.title", summary: "help.bills.summary", steps: ["help.bills.step.1"] },
    { id: "test", title: "test", summary: "help.test.summary", steps: ["help.test.step.1"] },
    { id: "name", title: "name_paper", summary: "help.name.summary", steps: ["help.name.step.1"] },
    { id: "paper", title: "paper", summary: "help.paper.summary", steps: ["help.paper.step.1"] },
    { id: "name-save", title: "save", summary: "help.save.summary", steps: ["help.save.step.1"] },
    { id: "look", title: "look", summary: "help.look.summary", steps: ["help.look.step.1"] },
    { id: "forget", title: "forget", summary: "help.forget.summary", steps: ["help.forget.step.1"], warnings: ["help.forget.warning"] },
    { id: "forget-confirm", title: "forget", summary: "help.forget.summary", steps: ["help.forget.step.1"], warnings: ["help.forget.warning"] },
    { id: "back", title: "title", summary: "help.back.summary", steps: ["help.back.step.1"] },
    { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    tableHelp,
    installHelp,
    sidebarHelp,
    signOutHelp,
  ],
};

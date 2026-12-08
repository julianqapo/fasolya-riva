// apps/staff/app/(shared)/corrections/corrections.help.ts — the help of the Corrections page and of every button on it
// (CLAUDE.md section 7, ONLY WHAT MATTERS). Every correction carries a warning: it cannot be undone.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type PageHelp } from "@fasolya/ui/help";

export const correctionsHelp: PageHelp = {
  page: "corrections",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: [
    { id: "period", title: "period.label", summary: "help.period.summary", steps: ["help.period.step.1"] },
    { id: "bill", title: "help.bill.title", summary: "help.bill.summary", steps: ["help.bill.step.1"] },
    { id: "fix-payment", title: "help.fix.title", summary: "help.fix.summary", steps: ["help.fix.step.1"] },
    { id: "money-back", title: "money_back", summary: "help.money_back.summary", steps: ["help.money_back.step.1"] },
    { id: "items-back", title: "items_back", summary: "help.items_back.summary", steps: ["help.items_back.step.1"] },
    { id: "items-count", title: "help.count.title", summary: "help.count.summary", steps: ["help.count.step.1"] },
    { id: "to-stock", title: "to_stock", summary: "help.to_stock.summary", steps: ["help.to_stock.step.1"] },
    { id: "tab-person", title: "tab.title", summary: "help.tab.summary", steps: ["help.tab.step.1"] },
    { id: "method", title: "paid_by", summary: "help.method.summary", steps: ["help.method.step.1"] },
    { id: "money-back-save", title: "give_back", summary: "help.money_back.summary", steps: ["help.money_back.step.1"], warnings: ["help.warning"] },
    { id: "items-back-save", title: "take_back", summary: "help.items_back.summary", steps: ["help.items_back.step.1"], warnings: ["help.warning"] },
    { id: "fix-save", title: "fix_it", summary: "help.fix.summary", steps: ["help.fix.step.1"], warnings: ["help.warning"] },
    { id: "back", title: "title", summary: "help.back.summary", steps: ["help.back.step.1"] },
    { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    tableHelp,
    installHelp,
    sidebarHelp,
    signOutHelp,
  ],
};

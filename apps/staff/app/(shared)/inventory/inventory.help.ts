// apps/staff/app/(shared)/inventory/inventory.help.ts — the help of the Inventory page and of every button on it
// (CLAUDE.md section 7, ONLY WHAT MATTERS). Deleting a batch, correcting one and cancelling a loss carry a warning.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type PageHelp } from "@fasolya/ui/help";

export const inventoryHelp: PageHelp = {
  page: "inventory",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: [
    { id: "inventory-filter", title: "filter.label", summary: "help.filter.summary", steps: ["help.filter.step.1"] },
    { id: "stock-item", title: "help.item.title", summary: "help.item.summary", steps: ["help.item.step.1"] },
    { id: "batch", title: "help.batch.title", summary: "help.batch.summary", steps: ["help.batch.step.1"] },
    { id: "batch-loss", title: "stock_out", summary: "help.loss.summary", steps: ["help.loss.step.1", "help.loss.step.2"] },
    { id: "loss-kind", title: "why", summary: "help.kind.summary", steps: ["help.kind.step.1"] },
    { id: "loss-save", title: "loss_save", summary: "help.loss_save.summary", steps: ["help.loss_save.step.1"] },
    { id: "batch-correct", title: "correct", summary: "help.correct.summary", steps: ["help.correct.step.1"], warnings: ["help.correct.warning"] },
    { id: "correct-save", title: "save", summary: "help.correct_save.summary", steps: ["help.correct_save.step.1"] },
    { id: "batch-remove", title: "delete", summary: "help.remove.summary", steps: ["help.remove.step.1"], warnings: ["help.remove.warning"] },
    { id: "remove-confirm", title: "delete", summary: "help.remove_confirm.summary", steps: ["help.remove_confirm.step.1"], warnings: ["help.remove.warning"] },
    { id: "loss", title: "help.loss_row.title", summary: "help.loss_row.summary", steps: ["help.loss_row.step.1"] },
    { id: "loss-cancel", title: "cancel_loss", summary: "help.cancel.summary", steps: ["help.cancel.step.1"], warnings: ["help.cancel.warning"] },
    { id: "produce", title: "produce", summary: "help.produce.summary", steps: ["help.produce.step.1"] },
    { id: "produce-save", title: "produce_save", summary: "help.produce_save.summary", steps: ["help.produce_save.step.1"] },
    { id: "back", title: "back", summary: "help.back.summary", steps: ["help.back.step.1"] },
    { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    installHelp,
    sidebarHelp,
    signOutHelp,
    tableHelp,
  ],
};

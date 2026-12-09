// apps/staff/app/(shared)/inventory/inventory.help.ts — the help of the Inventory page and of every button on it
// (CLAUDE.md section 7, ONLY WHAT MATTERS). Deleting a batch, correcting one and cancelling a loss carry a warning.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type HelpEntry, type PageHelp } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
    { id: "inventory-filter", title: "filter.label", summary: "help.filter.summary", steps: ["help.filter.step.1"] },
    { id: "stock-item", title: "help.item.title", summary: "help.item.summary", steps: ["help.item.step.1"] },
    { id: "batch", title: "help.batch.title", summary: "help.batch.summary", steps: ["help.batch.step.1"] },
    { id: "batch-loss", title: "stock_out", summary: "help.loss.summary", steps: ["help.loss.step.1", "help.needs.stock_loss"], needs: ["stock_loss"] },
    { id: "loss-kind", title: "why", summary: "help.kind.summary", steps: ["help.kind.step.1"] },
    { id: "loss-save", title: "loss_save", summary: "help.loss_save.summary", steps: ["help.loss_save.step.1"], needs: ["stock_loss"] },
    { id: "batch-correct", title: "correct", summary: "help.correct.summary", steps: ["help.correct.step.1", "help.needs.receive_stock"], warnings: ["help.correct.warning"], needs: ["receive_stock"] },
    { id: "batch-remove", title: "delete", summary: "help.remove.summary", steps: ["help.remove.step.1", "help.needs.receive_stock"], warnings: ["help.remove.warning"], needs: ["receive_stock"] },
    { id: "remove-confirm", title: "delete", summary: "help.remove_confirm.summary", steps: ["help.remove_confirm.step.1"], warnings: ["help.remove.warning"], needs: ["receive_stock"] },
    { id: "loss", title: "help.loss_row.title", summary: "help.loss_row.summary", steps: ["help.loss_row.step.1", "help.needs.stock_loss"] },
    { id: "loss-cancel", title: "cancel_loss", summary: "help.cancel.summary", steps: ["help.cancel.step.1"], warnings: ["help.cancel.warning"], needs: ["stock_loss"] },
    { id: "produce", title: "produce", summary: "help.produce.summary", steps: ["help.produce.step.1", "help.needs.receive_stock"], needs: ["receive_stock"] },
    { id: "produce-save", title: "produce_save", summary: "help.produce_save.summary", steps: ["help.produce_save.step.1"], needs: ["receive_stock"] },
    installHelp,
    sidebarHelp,
    signOutHelp,
    tableHelp,
];
const pick = (ids: string[]) => ids.map((id) => entries.find((e) => e.id === id)!);
/** A window's help: the title and one line of the page button that opens it, and only the buttons inside the window
 *  (owner, 2026-12-08: each window explains itself from its own "?"; plain buttons such as Save are not explained). */
const win = (name: string, opener: string, ids: string[]): PageHelp => {
  const o = entries.find((e) => e.id === opener)!;
  return { page: `inventory/${name}`, title: o.title, purpose: o.summary, steps: [], notes: [], buttons: pick(ids) };
};
/** Buttons drawn only inside a window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["loss-cancel", "loss-kind", "loss-save", "produce-save", "remove-confirm"]);

export const inventoryWindows = {
  windows: {
    loss: win("loss", "batch-loss", ["loss-save", "loss-kind"]),
    correct: win("correct", "batch-correct", []),
    remove: win("remove", "batch-remove", ["remove-confirm"]),
    movement: win("movement", "loss", ["loss-cancel"]),
    produce: win("produce", "produce", ["produce-save"]),
  },
};

export const inventoryHelp: PageHelp = {
  page: "inventory",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: inventoryWindows.windows,
};

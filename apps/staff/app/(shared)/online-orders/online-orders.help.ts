// apps/staff/app/(shared)/online-orders/online-orders.help.ts — the help of the Online orders page and of every button
// on it (CLAUDE.md section 7). Rejecting, cancelling and a next step cannot be undone, so they carry a warning.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type HelpEntry, type PageHelp } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
    { id: "orders-view", title: "view.label", summary: "help.view.summary", steps: ["help.view.step.1"] },
    { id: "approved-order", title: "help.approved.title", summary: "help.approved.summary", steps: ["help.approved.step.1"] },
    { id: "order-next", title: "help.next.title", summary: "help.next.summary", steps: ["help.next.step.1"], warnings: ["help.next.warning"], needs: ["online_orders"] },
    { id: "order-cancel", title: "approved.cancel", summary: "help.cancel.summary", steps: ["help.cancel.step.1"], warnings: ["help.cancel.warning"], needs: ["online_orders"] },
    { id: "order-cancel-save", title: "approved.cancel", summary: "help.cancel.summary", steps: ["help.cancel.step.1"], warnings: ["help.cancel.warning"], needs: ["online_orders"] },
    { id: "order-wasted", title: "help.wasted.title", summary: "help.wasted.summary", steps: ["help.wasted.step.1"], needs: ["online_orders"] },
    { id: "orders-filter", title: "filter.label", summary: "help.filter.summary", steps: ["help.filter.step.1"] },
    { id: "back", title: "title", summary: "help.back.summary", steps: ["help.back.step.1"] },
    { id: "pick", title: "help.pick.title", summary: "help.pick.summary", steps: ["help.pick.step.1"] },
    { id: "approve", title: "approve", summary: "help.approve.summary", steps: ["help.approve.step.1", "help.approve.step.2"],
      warnings: ["help.approve.warning"], needs: ["online_orders"] },
    { id: "line", title: "help.line.title", summary: "help.line.summary", steps: ["help.line.step.1", "help.line.step.2"],
      warnings: ["help.line.warning"], relatedActions: ["approve"] },
    { id: "reject", title: "reject", summary: "help.reject.summary", steps: ["help.reject.step.1", "help.reject.step.2"],
      warnings: ["help.reject.warning"], needs: ["online_orders"] },
    { id: "quick-reason", title: "help.quick.title", summary: "help.quick.summary", steps: ["help.quick.step.1"] },
    { id: "reject-confirm", title: "help.reject_confirm.title", summary: "help.reject_confirm.summary",
      steps: ["help.reject_confirm.step.1"], warnings: ["help.reject.warning"], needs: ["online_orders"] },
    { id: "call", title: "help.call.title", summary: "help.call.summary", steps: ["help.call.step.1"] },
    { id: "conflict-open", title: "conflict.open", summary: "help.conflict_open.summary", steps: ["help.conflict_open.step.1"] },
    tableHelp,
    installHelp,
    sidebarHelp,
    signOutHelp,
];
const pick = (ids: string[]) => ids.map((id) => entries.find((e) => e.id === id)!);
/** A window's help: the title and one line of the page button that opens it, and only the buttons inside the window
 *  (owner, 2026-12-08: each window explains itself from its own "?"; plain buttons such as Save are not explained). */
const win = (name: string, opener: string, ids: string[]): PageHelp => {
  const o = entries.find((e) => e.id === opener)!;
  return { page: `online-orders/${name}`, title: o.title, purpose: o.summary, steps: [], notes: [], buttons: pick(ids) };
};
/** Buttons drawn only inside a window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["order-cancel-save", "order-wasted", "quick-reason", "reject-confirm"]);

export const onlineOrdersWindows = {
  windows: {
    cancel: win("cancel", "order-cancel", ["order-cancel-save", "order-wasted"]),
    reject: win("reject", "reject", ["reject-confirm", "quick-reason"]),
  },
};

export const onlineOrdersHelp: PageHelp = {
  page: "online-orders",
  needs: ["online_orders"],   // what the page needs to show its rows, any one (allowed.tsx)
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: onlineOrdersWindows.windows,
};

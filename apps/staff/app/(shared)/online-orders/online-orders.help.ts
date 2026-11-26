// apps/staff/app/(shared)/online-orders/online-orders.help.ts — the help of the Online orders page and of every button
// on it (CLAUDE.md section 7). Rejecting cannot be undone, so it carries a warning.
import { panelHelp, sidebarHelp, signOutHelp, type PageHelp } from "@fasolya/ui/help";

export const onlineOrdersHelp: PageHelp = {
  page: "online-orders",
  title: "help.title",
  purpose: "help.purpose",
  canDo: ["help.can_do.1", "help.can_do.2", "help.can_do.3"],
  steps: ["help.step.1", "help.step.2", "help.step.3", "help.step.4"],
  cannotDo: ["help.cannot_do.1", "help.cannot_do.2", "help.cannot_do.3"],
  buttons: [
    { id: "pick", title: "help.pick.title", summary: "help.pick.summary", steps: ["help.pick.step.1"] },
    { id: "approve", title: "approve", summary: "help.approve.summary", steps: ["help.approve.step.1", "help.approve.step.2"],
      warnings: ["help.approve.warning"] },
    { id: "line", title: "help.line.title", summary: "help.line.summary", steps: ["help.line.step.1", "help.line.step.2"],
      warnings: ["help.line.warning"], relatedActions: ["approve"] },
    { id: "reject", title: "reject", summary: "help.reject.summary", steps: ["help.reject.step.1", "help.reject.step.2"],
      warnings: ["help.reject.warning"] },
    { id: "quick-reason", title: "help.quick.title", summary: "help.quick.summary", steps: ["help.quick.step.1"] },
    { id: "reject-confirm", title: "help.reject_confirm.title", summary: "help.reject_confirm.summary",
      steps: ["help.reject_confirm.step.1"], warnings: ["help.reject.warning"] },
    { id: "reject-cancel", title: "cancel", summary: "help.reject_cancel.summary", steps: ["help.reject_cancel.step.1"] },
    { id: "call", title: "help.call.title", summary: "help.call.summary", steps: ["help.call.step.1"] },
    { id: "retry", title: "try_again", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    panelHelp,
    sidebarHelp,
    signOutHelp,
  ],
};

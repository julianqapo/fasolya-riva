// apps/customer/app/orders/orders.help.ts — the help of Orders and of every button on it (CLAUDE.md section 7).
import type { PageHelp } from "@fasolya/ui/help";
import { frameHelp } from "../frame-help.ts";

export const ordersHelp: PageHelp = {
  page: "orders",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: [],
  buttons: [
    { id: "order", title: "help.order.title", summary: "help.order.summary", steps: ["help.order.step.1"] },
    { id: "cancel-order", title: "cancel_order", summary: "help.cancel.summary", steps: ["help.cancel.step.1"], warnings: ["help.cancel.warning"] },
    { id: "restore-order", title: "still_want", summary: "help.restore.summary", steps: ["help.restore.step.1"], warnings: ["help.restore.warning"] },
    { id: "order-again", title: "order_again", summary: "help.again.summary", steps: ["help.again.step.1"] },
    { id: "history-link", title: "tab.history", summary: "help.history.summary", steps: ["help.history.step.1"] },
    { id: "retry", title: "try_again", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    ...frameHelp,
  ],
};

// apps/customer/app/orders/history/history.help.ts — the help of History and of every button on it (CLAUDE.md section 7).
import type { PageHelp } from "@fasolya/ui/help";
import { frameHelp } from "../../frame-help.ts";

export const historyHelp: PageHelp = {
  page: "history",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: [],
  buttons: [
    { id: "visit-place", title: "help.place.title", summary: "help.place.summary", steps: ["help.place.step.1"] },
    { id: "order-again", title: "order_again", summary: "help.again.summary", steps: ["help.again.step.1"] },
    { id: "more", title: "more", summary: "help.more.summary", steps: ["help.more.step.1"] },
    { id: "retry", title: "try_again", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    ...frameHelp,
  ],
};

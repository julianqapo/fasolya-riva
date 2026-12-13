// apps/customer/app/orders/history/history.help.ts — the help of History, of every button on it and of its two windows
// (CLAUDE.md section 7).
import type { PageHelp } from "@fasolya/ui/help";
import { frameHelp } from "../../frame-help.ts";

/** History's windows, each explaining only itself from its own "?" (owner, 2026-12-08). */
export const historyWindows = {
  windows: {
    qr: { page: "history/qr", title: "qr", purpose: "help.win.qr.purpose", steps: ["help.win.qr.step.1"], notes: [], buttons: [] } as PageHelp,
    days: { page: "history/days", title: "days", purpose: "help.win.days.purpose", steps: ["help.win.days.step.1"], notes: [],
      buttons: [{ id: "days-show", title: "show", summary: "help.show.summary", steps: ["help.show.step.1"] }] } as PageHelp,
  },
};

export const historyHelp: PageHelp = {
  page: "history",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: [],
  buttons: [
    { id: "status", title: "help.status.title", summary: "help.status.summary", steps: ["help.status.step.1"] },
    { id: "days", title: "days", summary: "help.days.summary", steps: ["help.days.step.1"], unlisted: "window" },
    { id: "visit", title: "help.visit.title", summary: "help.visit.summary", steps: ["help.visit.step.1"] },
    { id: "qr", title: "qr", summary: "help.qr.summary", steps: ["help.qr.step.1"], unlisted: "window" },
    { id: "order-again", title: "order_again", summary: "help.again.summary", steps: ["help.again.step.1"] },
    { id: "more", title: "more", summary: "help.more.summary", steps: ["help.more.step.1"] },
    { id: "retry", title: "try_again", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    ...frameHelp,
  ],
  windows: historyWindows.windows,
};

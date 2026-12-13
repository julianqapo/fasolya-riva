// apps/staff/app/(shared)/history/history.help.ts — the help of the Reservation history page and of every button on it
// (CLAUDE.md section 7, ONLY WHAT MATTERS). The page changes nothing, so nothing here carries a warning.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type HelpEntry, type PageHelp } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
  { id: "status", title: "status.label", summary: "help.status.summary", steps: ["help.status.step.1"] },
  { id: "bill", title: "help.bill.title", summary: "help.bill.summary", steps: ["help.bill.step.1"] },
  { id: "scan", title: "scan", summary: "help.scan.summary", steps: ["help.scan.step.1"], unlisted: "window" },
  { id: "filters", title: "filters", summary: "help.filters.summary", steps: ["help.filters.step.1"], unlisted: "window" },
  { id: "back", title: "title", summary: "help.back.summary", steps: ["help.back.step.1"], unlisted: "plain" },
  // inside the Filters window
  { id: "filters-show", title: "show", summary: "help.show.summary", steps: ["help.show.step.1"] },
  tableHelp,
  installHelp,
  sidebarHelp,
  signOutHelp,
];
const pick = (ids: string[]) => ids.map((id) => entries.find((e) => e.id === id)!);
/** Buttons drawn only inside the Filters window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["filters-show"]);

export const historyWindows = {
  windows: {
    // the fields are plain; the window's two steps say what is not plain about them
    filters: { page: "history/filters", title: "filters", purpose: "help.filters.summary", steps: ["help.win_filters.step.1", "help.win_filters.step.2"], notes: [],
      buttons: pick(["filters-show"]) } as PageHelp,
    scan: { page: "history/scan", title: "scan.title", purpose: "help.scan.summary", steps: ["help.win_scan.step.1", "help.win_scan.step.2"], notes: [],
      buttons: [] } as PageHelp,
  },
};

export const historyHelp: PageHelp = {
  page: "history",
  needs: ["view_reports"],   // what the page needs to show its rows (allowed.tsx); the owner always
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: historyWindows.windows,
};

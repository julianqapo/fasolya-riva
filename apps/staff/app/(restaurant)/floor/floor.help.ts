// apps/staff/app/(restaurant)/floor/floor.help.ts — the help of the Floor page and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS). Removing a table carries a warning.
import { installHelp, sidebarHelp, signOutHelp, type HelpEntry, type PageHelp } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
    { id: "floor-filter", title: "filter.label", summary: "help.filter.summary", steps: ["help.filter.step.1"] },
    { id: "table", title: "help.table.title", summary: "help.table.summary", steps: ["help.table.step.1", "help.table.step.2"] },
    { id: "open-bill", title: "open_bill", summary: "help.open.summary", steps: ["help.open.step.1"], needs: ["take_orders"] },
    { id: "bill-ask", title: "bill_ask", summary: "help.ask.summary", steps: ["help.ask.step.1"], needs: ["take_orders"] },
    { id: "bill-move", title: "move", summary: "help.move.summary", steps: ["help.move.step.1", "help.move.step.2"], needs: ["take_orders"] },
    { id: "move-to", title: "move", summary: "help.moveto.summary", steps: ["help.moveto.step.1"], needs: ["take_orders"] },
    { id: "table-edit", title: "table.edit", summary: "help.edit.summary", steps: ["help.edit.step.1"], needs: ["manage_places"] },
    { id: "takeaway", title: "takeaway", summary: "help.takeaway.summary", steps: ["help.takeaway.step.1"], needs: ["take_orders"] },
    { id: "table-add", title: "table.add", summary: "help.add.summary", steps: ["help.add.step.1"], needs: ["manage_places"] },
    { id: "table-available", title: "field.available", summary: "help.available.summary", steps: ["help.available.step.1"], needs: ["manage_places"] },
    { id: "table-remove", title: "remove", summary: "help.remove.summary", steps: ["help.remove.step.1"], warnings: ["help.remove.warning"], needs: ["manage_places"] },
    installHelp,
    sidebarHelp,
    signOutHelp,
];
const pick = (ids: string[]) => ids.map((id) => entries.find((e) => e.id === id)!);
/** A window's help: the title and one line of the page button that opens it, and only the buttons inside the window
 *  (owner, 2026-12-08: each window explains itself from its own "?"; plain buttons such as Save are not explained). */
const win = (name: string, opener: string, ids: string[]): PageHelp => {
  const o = entries.find((e) => e.id === opener)!;
  return { page: `floor/${name}`, title: o.title, purpose: o.summary, steps: [], notes: [], buttons: pick(ids) };
};
/** Buttons drawn only inside a window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["move-to", "table-available", "table-remove"]);

export const floorWindows = {
  windows: {
    table: win("table", "table-edit", ["table-remove", "table-available"]),
    move: win("move", "bill-move", ["move-to"]),
  },
};

export const floorHelp: PageHelp = {
  page: "floor",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: floorWindows.windows,
};

// apps/staff/app/(shared)/printers/printers.help.ts — the help of the Printers page and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS). Forgetting a printer carries a warning.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type HelpEntry, type PageHelp } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
    { id: "printer", title: "help.printer.title", summary: "help.printer.summary", steps: ["help.printer.step.1"] },
    { id: "section", title: "help.section.title", summary: "help.section.summary", steps: ["help.section.step.1"], needs: ["manage_printers"] },
    { id: "bills", title: "help.bills.title", summary: "help.bills.summary", steps: ["help.bills.step.1"], needs: ["manage_printers"] },
    { id: "test", title: "test", summary: "help.test.summary", steps: ["help.test.step.1"] },
    { id: "name", title: "name_paper", summary: "help.name.summary", steps: ["help.name.step.1"], needs: ["manage_printers"] },
    { id: "paper", title: "paper", summary: "help.paper.summary", steps: ["help.paper.step.1"], needs: ["manage_printers"] },
    { id: "look", title: "look", summary: "help.look.summary", steps: ["help.look.step.1"] },
    { id: "forget", title: "forget", summary: "help.forget.summary", steps: ["help.forget.step.1"], warnings: ["help.forget.warning"], needs: ["manage_printers"] },
    { id: "forget-confirm", title: "forget", summary: "help.forget.summary", steps: ["help.forget.step.1"], warnings: ["help.forget.warning"], needs: ["manage_printers"] },
    { id: "back", title: "title", summary: "help.back.summary", steps: ["help.back.step.1"] },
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
  return { page: `printers/${name}`, title: o.title, purpose: o.summary, steps: [], notes: [], buttons: pick(ids) };
};
/** Buttons drawn only inside a window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["forget-confirm", "paper"]);

export const printersWindows = {
  windows: {
    name: win("name", "name", ["paper"]),
    forget: win("forget", "forget", ["forget-confirm"]),
  },
};

export const printersHelp: PageHelp = {
  page: "printers",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: printersWindows.windows,
};

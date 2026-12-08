// apps/staff/app/design/design.help.ts — the help of the design page and of every button on it (CLAUDE.md section 7).
import { installHelp, sidebarHelp, type HelpEntry, type PageHelp } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
    { id: "open-modal", title: "open_modal", summary: "help.open_modal.summary", steps: ["help.open_modal.step.1"] },
    { id: "open-sub-modal", title: "open_sub_modal", summary: "help.open_sub_modal.summary", steps: ["help.open_sub_modal.step.1"] },
    { id: "split", title: "button.other", summary: "help.split.summary", steps: ["help.split.step.1"] },
    { id: "send", title: "button.main", summary: "help.send.summary", steps: ["help.send.step.1"] },
    { id: "delete", title: "button.danger", summary: "help.delete.summary", steps: ["help.delete.step.1"], warnings: ["help.delete.warning"] },
    { id: "off", title: "button.off", summary: "help.off.summary", steps: ["help.off.step.1"] },
    { id: "choice", title: "card.choices", summary: "help.choice.summary", steps: ["help.choice.step.1"] },
    { id: "switch", title: "switch", summary: "help.switch.summary", steps: ["help.switch.step.1"] },
    installHelp,
    sidebarHelp,
];
const pick = (ids: string[]) => ids.map((id) => entries.find((e) => e.id === id)!);
/** A window's help: the title and one line of the page button that opens it, and only the buttons inside the window
 *  (owner, 2026-12-08: each window explains itself from its own "?"; plain buttons such as Save are not explained). */
const win = (name: string, opener: string, ids: string[]): PageHelp => {
  const o = entries.find((e) => e.id === opener)!;
  return { page: `design/${name}`, title: o.title, purpose: o.summary, steps: [], notes: [], buttons: pick(ids) };
};
/** Buttons drawn only inside a window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["open-sub-modal"]);

export const designWindows = {
  windows: {
    modal: win("modal", "open-modal", ["open-sub-modal"]),
    sub: win("sub", "open-sub-modal", []),
  },
};

export const designHelp: PageHelp = {
  page: "design",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2"],
  notes: ["help.note.1"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: designWindows.windows,
};

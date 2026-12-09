// apps/staff/app/(shared)/staff/staff.help.ts — the help of the Staff page and of every button on it (CLAUDE.md section 7,
// ONLY WHAT MATTERS). Removing a person carries a warning.
import { installHelp, sidebarHelp, signOutHelp, type HelpEntry, type PageHelp, OWNER } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
    { id: "person", title: "help.person.title", summary: "help.person.summary", steps: ["help.person.step.1"] },
    { id: "person-add", title: "add", summary: "help.add.summary", steps: ["help.add.step.1", "help.add.step.2"], needs: [OWNER] },
    { id: "person-edit", title: "edit", summary: "help.edit.summary", steps: ["help.edit.step.1"], needs: [OWNER] },
    { id: "person-active", title: "can_log_in", summary: "help.active.summary", steps: ["help.active.step.1"], needs: [OWNER] },
    { id: "person-remove", title: "remove", summary: "help.remove.summary", steps: ["help.remove.step.1"], warnings: ["help.remove.warning"], needs: [OWNER] },
    { id: "permission", title: "help.permission.title", summary: "help.permission.summary", steps: ["help.permission.step.1"], needs: ["grant_permissions"] },
    { id: "person-remove-confirm", title: "remove", summary: "help.remove_confirm.summary", steps: ["help.remove_confirm.step.1"], warnings: ["help.remove.warning"], needs: [OWNER] },
    { id: "back", title: "title", summary: "help.back.summary", steps: ["help.back.step.1"] },
    installHelp,
    sidebarHelp,
    signOutHelp,
];
const pick = (ids: string[]) => ids.map((id) => entries.find((e) => e.id === id)!);
/** A window's help: the title and one line of the page button that opens it, and only the buttons inside the window
 *  (owner, 2026-12-08: each window explains itself from its own "?"; plain buttons such as Save are not explained). */
const win = (name: string, opener: string, ids: string[]): PageHelp => {
  const o = entries.find((e) => e.id === opener)!;
  return { page: `staff/${name}`, title: o.title, purpose: o.summary, steps: [], notes: [], buttons: pick(ids) };
};
/** Buttons drawn only inside a window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["person-remove-confirm"]);

export const staffWindows = {
  windows: {
    person: win("person", "person-edit", []),
    remove: win("remove", "person-remove", ["person-remove-confirm"]),
  },
};

export const staffHelp: PageHelp = {
  page: "staff",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: staffWindows.windows,
};

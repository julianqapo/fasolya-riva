// apps/staff/app/(shared)/staff/staff.help.ts — the help of the Staff page and of every button on it (CLAUDE.md section 7,
// ONLY WHAT MATTERS). Removing a person carries a warning.
import { installHelp, sidebarHelp, signOutHelp, type PageHelp } from "@fasolya/ui/help";

export const staffHelp: PageHelp = {
  page: "staff",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: [
    { id: "person", title: "help.person.title", summary: "help.person.summary", steps: ["help.person.step.1"] },
    { id: "person-add", title: "add", summary: "help.add.summary", steps: ["help.add.step.1", "help.add.step.2"] },
    { id: "person-edit", title: "edit", summary: "help.edit.summary", steps: ["help.edit.step.1"] },
    { id: "person-save", title: "save", summary: "help.save.summary", steps: ["help.save.step.1"] },
    { id: "person-active", title: "can_log_in", summary: "help.active.summary", steps: ["help.active.step.1"] },
    { id: "person-remove", title: "remove", summary: "help.remove.summary", steps: ["help.remove.step.1"], warnings: ["help.remove.warning"] },
    { id: "permission", title: "help.permission.title", summary: "help.permission.summary", steps: ["help.permission.step.1"] },
    { id: "person-remove-confirm", title: "remove", summary: "help.remove_confirm.summary", steps: ["help.remove_confirm.step.1"], warnings: ["help.remove.warning"] },
    { id: "back", title: "title", summary: "help.back.summary", steps: ["help.back.step.1"] },
    { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    installHelp,
    sidebarHelp,
    signOutHelp,
  ],
};

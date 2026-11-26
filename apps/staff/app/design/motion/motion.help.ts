// apps/staff/app/design/motion/motion.help.ts — the help of the motion page and of every button on it (CLAUDE.md
// section 7).
import type { PageHelp } from "@fasolya/ui/help";
import { panelHelp } from "@fasolya/ui/components/Panel";
import { sidebarHelp } from "@fasolya/ui/components/AppShell";

export const motionHelp: PageHelp = {
  page: "design/motion",
  title: "help.title",
  purpose: "help.purpose",
  canDo: ["help.can_do.1", "help.can_do.2", "help.can_do.3"],
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  cannotDo: ["help.cannot_do.1"],
  buttons: [
    { id: "add", title: "add", summary: "help.add.summary", steps: ["help.add.step.1"] },
    { id: "add-many", title: "add_many", summary: "help.add_many.summary", steps: ["help.add_many.step.1"] },
    { id: "sort", title: "sort", summary: "help.sort.summary", steps: ["help.sort.step.1"] },
    { id: "status", title: "help.status.title", summary: "help.status.summary", steps: ["help.status.step.1"] },
    { id: "remove", title: "remove", summary: "help.remove.summary", steps: ["help.remove.step.1"] },
    { id: "message", title: "show_message", summary: "help.message.summary", steps: ["help.message.step.1"] },
    { id: "reload", title: "reload", summary: "help.reload.summary", steps: ["help.reload.step.1"] },
    panelHelp,
    sidebarHelp,
  ],
};

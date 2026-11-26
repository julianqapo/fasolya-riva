// apps/staff/app/design/design.help.ts — the help of the design page and of every button on it (CLAUDE.md section 7).
import { panelHelp, sidebarHelp, type PageHelp } from "@fasolya/ui/help";

export const designHelp: PageHelp = {
  page: "design",
  title: "help.title",
  purpose: "help.purpose",
  canDo: ["help.can_do.1", "help.can_do.2"],
  steps: ["help.step.1", "help.step.2"],
  cannotDo: ["help.cannot_do.1"],
  buttons: [
    { id: "open-modal", title: "open_modal", summary: "help.open_modal.summary", steps: ["help.open_modal.step.1"] },
    { id: "open-sub-modal", title: "open_sub_modal", summary: "help.open_sub_modal.summary", steps: ["help.open_sub_modal.step.1"] },
    { id: "split", title: "split", summary: "help.split.summary", steps: ["help.split.step.1"] },
    { id: "send", title: "send", summary: "help.send.summary", steps: ["help.send.step.1"] },
    { id: "delete", title: "delete", summary: "help.delete.summary", steps: ["help.delete.step.1"], warnings: ["help.delete.warning"] },
    { id: "close-modal", title: "close", summary: "help.close_modal.summary", steps: ["help.close_modal.step.1"] },
    panelHelp,
    sidebarHelp,
  ],
};

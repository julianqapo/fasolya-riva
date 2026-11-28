// apps/staff/app/design/design.help.ts — the help of the design page and of every button on it (CLAUDE.md section 7).
import { installHelp, sidebarHelp, type PageHelp } from "@fasolya/ui/help";

export const designHelp: PageHelp = {
  page: "design",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2"],
  notes: ["help.note.1"],
  buttons: [
    { id: "open-modal", title: "open_modal", summary: "help.open_modal.summary", steps: ["help.open_modal.step.1"] },
    { id: "open-sub-modal", title: "open_sub_modal", summary: "help.open_sub_modal.summary", steps: ["help.open_sub_modal.step.1"] },
    { id: "split", title: "button.other", summary: "help.split.summary", steps: ["help.split.step.1"] },
    { id: "send", title: "button.main", summary: "help.send.summary", steps: ["help.send.step.1"] },
    { id: "delete", title: "button.danger", summary: "help.delete.summary", steps: ["help.delete.step.1"], warnings: ["help.delete.warning"] },
    { id: "off", title: "button.off", summary: "help.off.summary", steps: ["help.off.step.1"] },
    { id: "choice", title: "card.choices", summary: "help.choice.summary", steps: ["help.choice.step.1"] },
    { id: "switch", title: "switch", summary: "help.switch.summary", steps: ["help.switch.step.1"] },
    { id: "close-modal", title: "close", summary: "help.close_modal.summary", steps: ["help.close_modal.step.1"] },
    installHelp,
    sidebarHelp,
  ],
};

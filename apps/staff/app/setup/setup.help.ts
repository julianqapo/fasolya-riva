// apps/staff/app/setup/setup.help.ts — the help of the shop PC's setup page and of every button on it (CLAUDE.md section 7).
import type { PageHelp } from "@fasolya/ui/help";

export const setupHelp: PageHelp = {
  page: "setup",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1"],
  buttons: [
    { id: "setup-ask", title: "ask", summary: "help.ask.summary", steps: ["help.ask.step.1"] },
    { id: "show-password", title: "show_password", summary: "help.show.summary", steps: ["help.show.step.1"] },
    { id: "setup-again", title: "again", summary: "help.again.summary", steps: ["help.again.step.1"] },
    { id: "setup-open", title: "open_app", summary: "help.open.summary", steps: ["help.open.step.1"] },
    { id: "setup-check", title: "check", summary: "help.check.summary", steps: ["help.check.step.1"] },
    { id: "setup-start-again", title: "again_pc.button", summary: "help.start_again.summary", steps: ["help.start_again.step.1"],
      warnings: ["help.start_again.warning"] },
    { id: "setup-again-go", title: "again_pc.go", summary: "help.again_go.summary", steps: ["help.again_go.step.1"], warnings: ["help.start_again.warning"] },
    { id: "setup-unsent-list", title: "again_pc.list", summary: "help.unsent_list.summary", steps: ["help.unsent_list.step.1"] },
    { id: "setup-network", title: "network.label", summary: "help.network.summary", steps: ["help.network.step.1"] },
    { id: "setup-network-change", title: "network.change", summary: "help.network_change.summary", steps: ["help.network_change.step.1"] },
    { id: "setup-network-login", title: "network.login", summary: "help.network_login.summary", steps: ["help.network_login.step.1"] },
    { id: "setup-update", title: "older.update", summary: "help.update.summary", steps: ["help.update.step.1"] },
    { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
  ],
};

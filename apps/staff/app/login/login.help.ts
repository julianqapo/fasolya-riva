// apps/staff/app/login/login.help.ts — the help of the login page and of every button on it (CLAUDE.md section 7).
import type { PageHelp } from "@fasolya/ui/help";

export const loginHelp: PageHelp = {
  page: "login",
  title: "help.title",
  purpose: "help.purpose",
  canDo: ["help.can_do.1"],
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  cannotDo: ["help.cannot_do.1", "help.cannot_do.2"],
  buttons: [
    { id: "log-in", title: "log_in", summary: "help.log_in.summary", steps: ["help.log_in.step.1"],
      warnings: ["help.log_in.warning"] },
    { id: "show-password", title: "show_password", summary: "help.show.summary", steps: ["help.show.step.1"] },
  ],
};

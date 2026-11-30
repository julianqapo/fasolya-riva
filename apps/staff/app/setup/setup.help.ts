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
    { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
  ],
};

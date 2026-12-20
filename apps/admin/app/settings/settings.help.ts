// apps/admin/app/settings/settings.help.ts — the admin app's Settings help: how-to questions, each with its steps in order
// (CLAUDE.md section 7, HELP IS QUESTIONS); its window passes help={null}. Each button keeps only its mark: its id.
import { tableHelp, type HelpMark, type PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [{ id: "add-admin" }, { id: "disable-admin" }, { id: "delete-admin" }, { id: "add-email" }, { id: "remove-email" }, { id: "change-save" }, { id: tableHelp.id }];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const settingsHelp: PageHelp = {
  page: "settings", title: "help.title", purpose: "help.purpose", steps: [], notes: [], buttons: marks,
  questions: [q("admin", 4), q("disable", 3, true), q("delete", 3, true), q("email", 4), q("push", 2), q("log", 2)],
};

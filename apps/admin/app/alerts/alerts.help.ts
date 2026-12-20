// apps/admin/app/alerts/alerts.help.ts — the Alerts page's help: how-to questions, each with its steps in order (CLAUDE.md
// section 7, HELP IS QUESTIONS). Each button keeps only its mark: its id.
import { tableHelp, type HelpMark, type PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [{ id: "alert-show" }, { id: tableHelp.id }];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const alertsHelp: PageHelp = {
  page: "alerts", title: "help.title", purpose: "help.purpose", steps: [], notes: [], buttons: marks,
  questions: [q("new", 2), q("email", 3), q("push", 3)],
};

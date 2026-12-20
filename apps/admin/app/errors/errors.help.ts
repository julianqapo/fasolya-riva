// apps/admin/app/errors/errors.help.ts — the Errors page's help: how-to questions, each with its steps in order (CLAUDE.md
// section 7, HELP IS QUESTIONS); its window passes help={null}. Each button keeps only its mark: its id.
import { tableHelp, type HelpMark, type PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [{ id: "err-period" }, { id: "err-severity" }, { id: "err-row" }, { id: tableHelp.id }];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const errorsHelp: PageHelp = {
  page: "errors", title: "help.title", purpose: "help.purpose", steps: [], notes: [], buttons: marks,
  questions: [q("critical", 3), q("one", 3), q("business", 2)],
};

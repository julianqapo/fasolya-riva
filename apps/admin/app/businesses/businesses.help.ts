// apps/admin/app/businesses/businesses.help.ts — the Businesses page's help: how-to questions, each with its steps in order
// (CLAUDE.md section 7, HELP IS QUESTIONS); its windows pass help={null}, since the steps walk through them. Each button keeps
// only its mark: its id.
import { tableHelp, type HelpMark, type PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [{ id: "biz-type" }, { id: "biz-status" }, { id: "biz-row" }, { id: "add-month" }, { id: "save-month" },
  { id: "reverse-month" }, { id: "reverse-save" }, { id: tableHelp.id }];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const businessesHelp: PageHelp = {
  page: "businesses", title: "help.title", purpose: "help.purpose", steps: [], notes: [], buttons: marks,
  questions: [q("find", 3), q("add", 5), q("reverse", 4, true), q("unpaid", 2)],
};

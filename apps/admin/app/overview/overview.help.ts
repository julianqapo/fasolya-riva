// apps/admin/app/overview/overview.help.ts — the Overview's help: how-to questions, each with its steps in order (CLAUDE.md
// section 7, HELP IS QUESTIONS). Each button keeps only its mark: its id.
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [{ id: "overview-type" }, { id: "open-alerts" }, { id: "open-pcs" }, { id: "open-businesses" }];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const overviewHelp: PageHelp = {
  page: "overview", title: "help.title", purpose: "help.purpose", steps: [], notes: [], buttons: marks,
  questions: [q("type", 2), q("backup", 2, true), q("alerts", 2), q("pcs", 2)],
};

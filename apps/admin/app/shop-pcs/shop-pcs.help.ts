// apps/admin/app/shop-pcs/shop-pcs.help.ts — the Shop PCs page's help: how-to questions, each with its steps in order (CLAUDE.md
// section 7, HELP IS QUESTIONS). Each button keeps only its mark: its id.
import { tableHelp, type HelpMark, type PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [{ id: "pc-show" }, { id: tableHelp.id }];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const shopPcsHelp: PageHelp = {
  page: "shop-pcs", title: "help.title", purpose: "help.purpose", steps: [], notes: [], buttons: marks,
  questions: [q("problem", 3), q("old", 2), q("waiting", 2)],
};

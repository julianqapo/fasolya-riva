// apps/staff/app/(shared)/settings/settings.help.ts — the help of this page (settings): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "currency-add", needs: ["owner"] },
  { id: "currency" },
  { id: "currency-edit", needs: ["owner"] },
  { id: "currency-offered", needs: ["owner"] },
  { id: "currency-delete", needs: ["owner"] },
  { id: "back" },
  { id: "currency-rate", needs: ["owner"] },
  { id: "close-business", needs: ["owner"] },
  { id: "part" },
  { id: "link-copy" },
  { id: "link-search", needs: ["owner"] },
  { id: "pay-change", needs: ["owner"] },
  { id: "pay-test", needs: ["owner"] },
  { id: "pay-online", needs: ["owner"] },
  { id: "pay-setup", needs: ["owner"] },
  { id: "location-change", needs: ["owner"] },
  { id: "pos-change", needs: ["owner"] },
  { id: "pos-reset", needs: ["owner"] },
  { id: "pc-download" },
  { id: "pc-approve", needs: ["owner"] },
  { id: "pc-reject", needs: ["owner"] },
  { id: "pc-switch", needs: ["owner"] },
  { id: "pc-disconnect", needs: ["owner"] },
  { id: "pc-update", needs: ["owner"] },
  { id: "pc-move", needs: ["owner"] },
  { id: "pc-cancel-move", needs: ["owner"] },
  { id: "pc-back", needs: ["owner"] },
  { id: "table-sort" },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
  { id: "currency-delete-confirm", needs: ["owner"] },
  { id: "rate-way" },
  { id: "close-confirm", needs: ["owner"] },
  { id: "city-change", needs: ["owner"] },
  { id: "city-pick", needs: ["owner"] },
  { id: "locate", needs: ["owner"] },
  { id: "location-save", needs: ["owner"] },
  { id: "pay-apply" },
  { id: "pay-mode", needs: ["owner"] },
  { id: "pay-save", needs: ["owner"] },
  { id: "pos-reset-save", needs: ["owner"] },
  { id: "pc-approve-confirm", needs: ["owner"] },
  { id: "pc-update-confirm", needs: ["owner"] },
  { id: "pc-move-confirm", needs: ["owner"] },
  { id: "pc-back-confirm", needs: ["owner"] },
  { id: "pc-switch-confirm", needs: ["owner"] },
  { id: "pc-disconnect-confirm", needs: ["owner"] },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const settingsHelp: PageHelp = {
  page: "settings",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("rate", 3), q("currency", 3, true), q("location", 3), q("pos", 3), q("pay", 4), q("pc", 4, true), q("cloud", 4, true), q("close", 2, true)],
};

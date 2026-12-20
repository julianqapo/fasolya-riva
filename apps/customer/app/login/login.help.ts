// apps/customer/app/login/login.help.ts — the help of this page (login): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id.
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "passkey-in" },
  { id: "passkey-about" },
  { id: "send-code" },
  { id: "log-in" },
  { id: "resend" },
  { id: "change-email" },
  { id: "start" },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const loginHelp: PageHelp = {
  page: "login",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("face", 3), q("email", 3), q("nocode", 3, true)],
};

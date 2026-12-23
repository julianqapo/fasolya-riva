// apps/staff/app/login/login.help.ts — the help of this page (login): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "login-owner" },
  { id: "login-staff" },
  { id: "staff-log-in" },
  { id: "show-password" },
  { id: "create-business" },
  { id: "currency-why" },
  { id: "zone-confirm" },
  { id: "zone-create" },
  { id: "leave-sign-up" },
  { id: "send-code" },
  { id: "log-in" },
  { id: "resend" },
  { id: "change-email" },
  { id: "pc-download" },
  { id: "android-app" },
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
  questions: [q("owner", 3), q("staff", 3, true), q("create", 4, true)],
};

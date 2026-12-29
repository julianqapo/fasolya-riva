// apps/customer/app/account/account.help.ts — the help of this page (account): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id.
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "profile" },
  { id: "name" },
  { id: "photo-choose" },
  { id: "photo-turn" },
  { id: "photo-look" },
  { id: "photo-save" },
  { id: "theme" },
  { id: "language" },
  { id: "push" },
  { id: "install" },
  { id: "phones" },
  { id: "addresses" },
  { id: "debts" },
  { id: "blocks" },
  { id: "passkeys" },
  { id: "add-email" },
  { id: "delete-account" },
  { id: "log-out" },
  { id: "tabs" },
  { id: "sidebar" },
  { id: "brand" },
  { id: "back" },
  { id: "scan" },
  { id: "bell" },
  { id: "alert" },
  { id: "alert-phone" },
  { id: "add-phone" },
  { id: "add-address" },
  { id: "confirm-debt" },
  { id: "deny-debt" },
  { id: "pay-debt" },
  { id: "pay-debt-method" },
  { id: "pay-debt-how" },
  { id: "pay-debt-go" },
  { id: "chat-switch" },
  { id: "delete-sure" },
  { id: "add-passkey" },
  { id: "passkey-about" },
  { id: "send-email-code" },
  { id: "confirm-email" },
  { id: "retry" },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const accountHelp: PageHelp = {
  page: "account",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("profile", 4), q("name", 2), q("delivery", 2), q("debts", 2, true), q("pay_debt", 5), q("signin", 3), q("choices", 3), q("delete", 3, true)],
};

// apps/customer/app/[slug]/(restaurant)/table/table.help.ts — the help of this page (table): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id.
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "section" },
  { id: "menu-view" },
  { id: "dish-photo" },
  { id: "qty" },
  { id: "note" },
  { id: "pick-phone" },
  { id: "pick-address" },
  { id: "view-order" },
  { id: "place-order" },
  { id: "table-tab" },
  { id: "cancel-waiting" },
  { id: "bill-filter" },
  { id: "ask-bill" },
  { id: "pay-online" },
  { id: "invite" },
  { id: "leave" },
  { id: "make-wish" },
  { id: "cancel-wish" },
  { id: "gift-it" },
  { id: "chat-switch" },
  { id: "ask-chat" },
  { id: "answer-chat" },
  { id: "open-chat" },
  { id: "block" },
  { id: "send" },
  { id: "retry" },
  { id: "tabs" },
  { id: "sidebar" },
  { id: "install" },
  { id: "brand" },
  { id: "back" },
  { id: "scan" },
  { id: "bell" },
  { id: "alert" },
  { id: "alert-phone" },
  { id: "wish-pick" },
  { id: "wish-ok" },
  { id: "pay-method" },
  { id: "pay-choice" },
  { id: "pay-go" },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const tableHelp: PageHelp = {
  page: "table",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("order", 3), q("bill", 4), q("gift", 2, true), q("chat", 3), q("friend", 2, true)],
};

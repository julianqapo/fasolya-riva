// apps/staff/app/(restaurant)/bill/bill.help.ts — the help of this page (bill): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "print" },
  { id: "join-qr" },
  { id: "picker-section" },
  { id: "picker-dish", needs: ["take_orders"] },
  { id: "menu-view" },
  { id: "dish-photo" },
  { id: "photo-add", needs: ["take_orders"] },
  { id: "cart-line" },
  { id: "bill-sheet" },
  { id: "send", needs: ["take_orders"] },
  { id: "line" },
  { id: "discount", needs: ["corrections"] },
  { id: "pay", needs: ["take_payment"] },
  { id: "money" },
  { id: "close-bill", needs: ["take_payment"] },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
  { id: "cart-remove" },
  { id: "saved-note" },
  { id: "bill-ask", needs: ["take_orders"] },
  { id: "bill-move", needs: ["take_orders"] },
  { id: "move-to", needs: ["take_orders"] },
  { id: "line-wasted", needs: ["cancel_order_line"] },
  { id: "line-put-back", needs: ["cancel_order_line"] },
  { id: "discount-remove", needs: ["corrections"] },
  { id: "discount-type", needs: ["corrections"] },
  { id: "pay-method" },
  { id: "pay-extra" },
  { id: "pay-change-currency" },
  { id: "pay-left" },
  { id: "pay-save", needs: ["take_payment"] },
  { id: "money-cancel", needs: ["cancel_payment"] },
  { id: "close-pay" },
  { id: "close-ask", needs: ["take_payment"] },
  { id: "close-add-tab", needs: ["take_payment"] },
  { id: "close-confirm", needs: ["take_payment"] },
  { id: "close-refund" },
  { id: "close-refund-currency" },
  { id: "close-rest" },
  { id: "close-way" },
  { id: "close-guest" },
  { id: "close-take-back", needs: ["take_payment"] },
  { id: "close-tab-person" },
  { id: "close-tab-remove" },
  { id: "close-customer" },
  { id: "close-new-customer" },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const billHelp: PageHelp = {
  page: "bill",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("send", 3), q("pay", 4), q("close", 4, true), q("debt", 4), q("cancel", 2, true), q("discount", 3), q("table", 3), q("photos", 3)],
};

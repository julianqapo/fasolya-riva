// apps/customer/app/[slug]/(restaurant)/table/table.help.ts — the help of the table page and of every button on it
// (CLAUDE.md section 7): the menu's buttons, the tabs, the bill, gifts and chat, and the frame's.
import type { PageHelp } from "@fasolya/ui/help";
import { frameHelp } from "../../../frame-help.ts";
import { menuHelp } from "../../../menu-help.ts";

const b = (id: string, title: string, warn = false) =>
  ({ id, title, summary: `help.${id}.summary`, steps: [`help.${id}.step.1`], ...(warn ? { warnings: [`help.${id}.warning`] } : {}) });

/** A window's help: what it is for, its steps, and only the buttons inside it (owner, 2026-12-08: each window has its own "?"). */
const win = (name: string, steps: number, buttons: ReturnType<typeof b>[]): PageHelp => ({ page: `table/${name}`, title: `help.win.${name}.title`,
  purpose: `help.win.${name}.purpose`, steps: Array.from({ length: steps }, (_, i) => `help.win.${name}.step.${i + 1}`), notes: [], buttons });

export const tableWindows = {
  windows: {
    leave: win("leave", 1, [b("leave", "leave_table", true)]),
    invite: win("invite", 2, []),
    wish: win("wish", 2, [b("wish-pick", "help.wish-pick.title"), b("wish-ok", "wish_for_it")]),
    gift: win("gift", 1, [b("gift-it", "gift_it", true)]),
    pay: win("pay", 2, [b("pay-method", "pay.with"), b("pay-choice", "pay.how_much"), b("pay-go", "pay.go")]),
  },
};

export const tableHelp: PageHelp = {
  page: "table",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: [
    ...menuHelp.filter((x) => x.id !== "kind"),   // at the table you always order to it: no order-kind switch
    b("table-tab", "help.table-tab.title"),
    b("cancel-waiting", "cancel_this_order"),
    b("bill-filter", "help.bill-filter.title"),
    b("ask-bill", "ask_for_bill"),
    b("pay-online", "pay.online"),
    b("invite", "invite"),
    b("leave", "leave_table", true),
    b("make-wish", "make_wish"),
    b("cancel-wish", "cancel_wish"),
    b("gift-it", "gift_it", true),
    b("chat-switch", "chat_on"),
    b("ask-chat", "ask_chat"),
    b("answer-chat", "help.answer-chat.title"),
    b("open-chat", "open"),
    b("block", "block"),
    b("send", "send"),
    { id: "retry", title: "try_again", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    ...frameHelp,
  ],
  windows: tableWindows.windows,
};

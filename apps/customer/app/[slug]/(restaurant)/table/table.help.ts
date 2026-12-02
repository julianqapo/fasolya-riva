// apps/customer/app/[slug]/(restaurant)/table/table.help.ts — the help of the table page and of every button on it
// (CLAUDE.md section 7): the menu's buttons, the tabs, the bill, gifts and chat, and the frame's.
import type { PageHelp } from "@fasolya/ui/help";
import { frameHelp } from "../../../frame-help.ts";
import { menuHelp } from "../../../menu-help.ts";

const b = (id: string, title: string, warn = false) =>
  ({ id, title, summary: `help.${id}.summary`, steps: [`help.${id}.step.1`], ...(warn ? { warnings: [`help.${id}.warning`] } : {}) });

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
    b("ask-bill", "ask_for_bill"),
    b("invite", "invite"),
    b("copy-invite", "copy_link"),
    b("leave", "leave_table", true),
    b("stay", "stay"),
    b("make-wish", "make_wish"),
    b("wish-pick", "help.wish-pick.title"),
    b("wish-ok", "wish_for_it"),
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
};

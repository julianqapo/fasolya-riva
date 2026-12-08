// apps/customer/app/account/account.help.ts — the help of Account and of every button on it and in its windows
// (CLAUDE.md section 7).
import type { PageHelp } from "@fasolya/ui/help";
import { frameHelp } from "../frame-help.ts";

const b = (id: string, title: string, steps = 1, warn = false) => ({ id, title, summary: `help.${id}.summary`,
  steps: Array.from({ length: steps }, (_, i) => `help.${id}.step.${i + 1}`), ...(warn ? { warnings: [`help.${id}.warning`] } : {}) });

export const accountHelp: PageHelp = {
  page: "account",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: [],
  buttons: [
    b("profile", "your_profile"), b("choose-photo", "choose_photo"), b("remove-photo", "remove_photo"), b("edit-name", "name_title"),
    b("save-profile", "save"), b("theme", "theme"), b("language", "language"), b("pick-language", "language"), b("push", "push.label"), b("install", "install"),
    b("phones", "phones"), b("add-phone", "add_phone"), b("remove-phone", "remove"), b("addresses", "addresses"), b("pick-city", "city"),
    b("add-address", "add_address"), b("remove-address", "remove"), b("debts", "debts"), b("confirm-debt", "confirm", 1, true),
    b("deny-debt", "deny"), b("blocks", "chats"), b("chat-switch", "chat_on"), b("unblock", "unblock"), b("keep-account", "keep_account"),
    b("delete-account", "delete_account", 2, true), b("delete-sure", "delete.sure"),
    b("log-out", "log_out"),
    ...frameHelp,
  ],
};

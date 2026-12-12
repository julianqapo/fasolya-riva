// apps/customer/app/account/account.help.ts — the help of Account and of every button on it and in its windows
// (CLAUDE.md section 7).
import type { PageHelp } from "@fasolya/ui/help";
import { frameHelp } from "../frame-help.ts";

const b = (id: string, title: string, steps = 1, warn = false) => ({ id, title, summary: `help.${id}.summary`,
  steps: Array.from({ length: steps }, (_, i) => `help.${id}.step.${i + 1}`), ...(warn ? { warnings: [`help.${id}.warning`] } : {}) });

/** A window's help: its title, one line on what it is for, its steps, and only the buttons inside it. */
const win = (name: string, steps: number, buttons: ReturnType<typeof b>[]) => ({ page: `account/${name}`, title: `help.win.${name}.title`,
  purpose: `help.win.${name}.purpose`, steps: Array.from({ length: steps }, (_, i) => `help.win.${name}.step.${i + 1}`), notes: [], buttons });

/** Account's windows, each explaining only itself from its own "?" (owner, 2026-12-08). */
export const accountWindows = {
  windows: {
    profile: win("profile", 2, []),
    name: win("name", 1, []),
    language: win("language", 1, []),
    phones: win("phones", 1, [b("add-phone", "add_phone")]),
    addresses: win("addresses", 1, [b("add-address", "add_address")]),
    debts: win("debts", 1, [b("confirm-debt", "confirm", 1, true), b("deny-debt", "deny")]),
    blocks: win("blocks", 2, [b("chat-switch", "chat_on")]),
    delete: win("delete", 2, [b("delete-sure", "delete.sure"), b("delete-account", "delete_account", 2, true)]),
    passkeys: win("passkeys", 2, [b("add-passkey", "add_passkey")]),
    email: win("email", 2, [b("send-email-code", "send_code"), b("confirm-email", "add_email", 1, true)]),
  },
};

export const accountHelp: PageHelp = {
  page: "account",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: [],
  buttons: [
    b("profile", "your_profile"), b("theme", "theme"), b("language", "language"), b("push", "push.label"), b("install", "install"),
    b("phones", "phones"), b("addresses", "addresses"), b("debts", "debts"), b("blocks", "chats"), b("passkeys", "passkeys"), b("add-email", "add_email"),
    b("delete-account", "delete_account", 2, true), b("log-out", "log_out"),
    ...frameHelp,
  ],
  windows: accountWindows.windows,
};

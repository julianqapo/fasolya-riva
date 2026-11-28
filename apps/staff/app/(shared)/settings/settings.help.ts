// apps/staff/app/(shared)/settings/settings.help.ts — the help of the Settings page and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS). Deleting a currency and closing the business carry a warning.
import { sidebarHelp, signOutHelp, tableHelp, type PageHelp } from "@fasolya/ui/help";

export const settingsHelp: PageHelp = {
  page: "settings",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2"],
  notes: ["help.note.1", "help.note.2"],
  buttons: [
    { id: "currency-add", title: "add_currency", summary: "help.add.summary", steps: ["help.add.step.1"] },
    { id: "currency", title: "help.currency.title", summary: "help.currency.summary", steps: ["help.currency.step.1"] },
    { id: "currency-edit", title: "edit", summary: "help.edit.summary", steps: ["help.edit.step.1"] },
    { id: "currency-decimals", title: "field.decimals", summary: "help.decimals.summary", steps: ["help.decimals.step.1"] },
    { id: "currency-offered", title: "field.offered", summary: "help.offered.summary", steps: ["help.offered.step.1"] },
    { id: "currency-save", title: "save", summary: "help.save.summary", steps: ["help.save.step.1"] },
    { id: "currency-delete", title: "remove", summary: "help.delete.summary", steps: ["help.delete.step.1"], warnings: ["help.delete.warning"] },
    { id: "currency-delete-confirm", title: "remove", summary: "help.delete_confirm.summary", steps: ["help.delete_confirm.step.1"], warnings: ["help.delete.warning"] },
    { id: "back", title: "title", summary: "help.back.summary", steps: ["help.back.step.1"] },
    { id: "currency-rate", title: "set_rate", summary: "help.rate.summary", steps: ["help.rate.step.1", "help.rate.step.2"] },
    { id: "rate-way", title: "rate_way", summary: "help.way.summary", steps: ["help.way.step.1"] },
    { id: "rate-save", title: "save", summary: "help.rate_save.summary", steps: ["help.rate_save.step.1"] },
    { id: "close-business", title: "close.button", summary: "help.close.summary", steps: ["help.close.step.1"], warnings: ["help.close.warning"] },
    { id: "close-confirm", title: "close.confirm", summary: "help.close_confirm.summary", steps: ["help.close_confirm.step.1"], warnings: ["help.close.warning"] },
    { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    tableHelp,
    sidebarHelp,
    signOutHelp,
  ],
};

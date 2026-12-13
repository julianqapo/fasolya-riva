// apps/staff/app/(shared)/settings/settings.help.ts — the help of the Settings page and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS). Deleting a currency and closing the business carry a warning.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type HelpEntry, type PageHelp, OWNER } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
    // two Saves keep their help: they are the cloud-only writes a view-only screen allows (view-only.test.ts)
    { id: "location-save", title: "save", summary: "help.location_save.summary", steps: ["help.location_save.step.1"], needs: [OWNER] },
    { id: "pos-reset-save", title: "save", summary: "help.pos_reset_save.summary", steps: ["help.pos_reset_save.step.1"], needs: [OWNER] },
    { id: "currency-add", title: "add_currency", summary: "help.add.summary", steps: ["help.add.step.1"], needs: [OWNER] },
    { id: "currency", title: "help.currency.title", summary: "help.currency.summary", steps: ["help.currency.step.1"] },
    { id: "currency-edit", title: "edit", summary: "help.edit.summary", steps: ["help.edit.step.1"], needs: [OWNER] },
    { id: "currency-offered", title: "field.offered", summary: "help.offered.summary", steps: ["help.offered.step.1", "help.offered.step.2"], needs: [OWNER] },
    { id: "currency-delete", title: "remove", summary: "help.delete.summary", steps: ["help.delete.step.1"], warnings: ["help.delete.warning"], needs: [OWNER] },
    { id: "currency-delete-confirm", title: "remove", summary: "help.delete_confirm.summary", steps: ["help.delete_confirm.step.1"], warnings: ["help.delete.warning"], needs: [OWNER] },
    { id: "back", title: "title", summary: "help.back.summary", steps: ["help.back.step.1"] },
    { id: "currency-rate", title: "set_rate", summary: "help.rate.summary", steps: ["help.rate.step.1", "help.rate.step.2"], needs: [OWNER] },
    { id: "rate-way", title: "rate_way", summary: "help.way.summary", steps: ["help.way.step.1"] },
    { id: "close-business", title: "close.button", summary: "help.close.summary", steps: ["help.close.step.1"], warnings: ["help.close.warning"], needs: [OWNER] },
    { id: "close-confirm", title: "close.confirm", summary: "help.close_confirm.summary", steps: ["help.close_confirm.step.1"], warnings: ["help.close.warning"], needs: [OWNER] },
    { id: "part", title: "part.label", summary: "help.part.summary", steps: ["help.part.step.1"] },
    { id: "link-copy", title: "link.copy", summary: "help.link.summary", steps: ["help.link.step.1"] },
    { id: "link-search", title: "link.search", summary: "help.link_search.summary", steps: ["help.link_search.step.1"], needs: [OWNER] },
    // ONLINE PAYMENT GATEWAY RULE: the cloud-only writes a view-only screen allows keep their help (view-only.test.ts)
    { id: "pay-change", title: "pay.title", summary: "help.pay.summary", steps: ["help.pay.step.1", "help.pay.step.2"], warnings: ["help.pay.warning"], needs: [OWNER] },
    { id: "pay-test", title: "pay.test", summary: "help.pay_test.summary", steps: ["help.pay_test.step.1"], needs: [OWNER] },
    { id: "pay-online", title: "pay.online", summary: "help.pay_online.summary", steps: ["help.pay_online.step.1"], needs: [OWNER] },
    { id: "pay-save", title: "pay.check_save", summary: "help.pay_save.summary", steps: ["help.pay_save.step.1"], needs: [OWNER] },
    { id: "pay-provider", title: "pay.choose", summary: "help.pay_provider.summary", steps: ["help.pay_provider.step.1"], needs: [OWNER] },
    { id: "pay-apply", title: "pay.apply", summary: "help.pay_apply.summary", steps: ["help.pay_apply.step.1"] },
    { id: "pay-mode", title: "pay.server", summary: "help.pay_mode.summary", steps: ["help.pay_mode.step.1"], needs: [OWNER] },
    { id: "location-change", title: "location.title", summary: "help.location.summary", steps: ["help.location.step.1"], needs: [OWNER] },
    { id: "city-pick", title: "location.city", summary: "help.city.summary", steps: ["help.city.step.1"], needs: [OWNER] },
    { id: "city-change", title: "location.city", summary: "help.city.summary", steps: ["help.city.step.1"], needs: [OWNER] },
    { id: "locate", title: "location.use_mine", summary: "help.locate.summary", steps: ["help.locate.step.1"], needs: [OWNER] },
    { id: "pos-change", title: "pos.title", summary: "help.pos.summary", steps: ["help.pos.step.1"], needs: [OWNER] },
    { id: "pos-reset", title: "pos.reset_title", summary: "help.pos_reset.summary", steps: ["help.pos_reset.step.1"], warnings: ["help.pos_reset.warning"], needs: [OWNER] },
    { id: "pc-approve", title: "shoppc.approve", summary: "help.pc_approve.summary", steps: ["help.pc_approve.step.1"], warnings: ["help.pc_approve.warning"], needs: [OWNER] },
    { id: "pc-approve-confirm", title: "shoppc.approve", summary: "help.pc_approve.summary", steps: ["help.pc_approve.step.1"], warnings: ["help.pc_approve.warning"], needs: [OWNER] },
    { id: "pc-reject", title: "shoppc.reject", summary: "help.pc_reject.summary", steps: ["help.pc_reject.step.1"], needs: [OWNER] },
    { id: "pc-switch", title: "shoppc.switch", summary: "help.pc_switch.summary", steps: ["help.pc_switch.step.1", "help.pc_switch.step.2"],
      warnings: ["help.pc_switch.warning"], needs: [OWNER] },
    { id: "pc-switch-confirm", title: "shoppc.switch", summary: "help.pc_switch.summary", steps: ["help.pc_switch.step.1", "help.pc_switch.step.2"],
      warnings: ["help.pc_switch.warning"], needs: [OWNER] },
    { id: "pc-update", title: "shoppc.update_now", summary: "help.pc_update.summary", steps: ["help.pc_update.step.1", "help.pc_update.step.2"],
      warnings: ["help.pc_update.warning"], needs: [OWNER] },
    { id: "pc-update-confirm", title: "shoppc.update_now", summary: "help.pc_update.summary", steps: ["help.pc_update.step.1", "help.pc_update.step.2"],
      warnings: ["help.pc_update.warning"], needs: [OWNER] },
    { id: "pc-move", title: "shoppc.move", summary: "help.pc_move.summary", steps: ["help.pc_move.step.1", "help.pc_move.step.2"],
      warnings: ["help.pc_move.warning"], needs: [OWNER] },
    { id: "pc-move-confirm", title: "shoppc.move", summary: "help.pc_move.summary", steps: ["help.pc_move.step.1", "help.pc_move.step.2"],
      warnings: ["help.pc_move.warning"], needs: [OWNER] },
    { id: "pc-cancel-move", title: "shoppc.cancel_move", summary: "help.pc_cancel_move.summary", steps: ["help.pc_cancel_move.step.1"], needs: [OWNER] },
    { id: "pc-back", title: "shoppc.back", summary: "help.pc_back.summary", steps: ["help.pc_back.step.1", "help.pc_back.step.2"],
      warnings: ["shoppc.back_lost"], needs: [OWNER] },
    { id: "pc-back-confirm", title: "shoppc.back", summary: "help.pc_back.summary", steps: ["help.pc_back.step.1", "help.pc_back.step.2"],
      warnings: ["shoppc.back_lost"], needs: [OWNER] },
    { id: "note-add", title: "note_short", summary: "help.note_add.summary", steps: ["help.note_add.step.1"], needs: ["manage_menu"] },
    { id: "note-save", title: "notes.add", summary: "help.note_save.summary", steps: ["help.note_save.step.1"], needs: ["manage_menu"] },
    { id: "note-remove", title: "notes.title", summary: "help.note_remove.summary", steps: ["help.note_remove.step.1"], needs: ["manage_menu"] },
    tableHelp,
    installHelp,
    sidebarHelp,
    signOutHelp,
];
const pick = (ids: string[]) => ids.map((id) => entries.find((e) => e.id === id)!);
/** A window's help: the title and one line of the page button that opens it, and only the buttons inside the window
 *  (owner, 2026-12-08: each window explains itself from its own "?"; plain buttons such as Save are not explained). */
const win = (name: string, opener: string, ids: string[]): PageHelp => {
  const o = entries.find((e) => e.id === opener)!;
  return { page: `settings/${name}`, title: o.title, purpose: o.summary, steps: [], notes: [], buttons: pick(ids) };
};
/** Buttons drawn only inside a window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["city-change", "city-pick", "close-confirm", "currency-delete-confirm", "locate", "location-save", "note-save", "pc-approve-confirm", "pc-back-confirm", "pc-move-confirm", "pc-switch-confirm", "pc-update-confirm", "pos-reset-save", "rate-way", "pay-save", "pay-mode", "pay-provider", "pay-apply"]);

export const settingsWindows = {
  windows: {
    currency: win("currency", "currency-edit", []),
    currency_remove: win("currency_remove", "currency-delete", ["currency-delete-confirm"]),
    rate: win("rate", "currency-rate", ["rate-way"]),
    close: win("close", "close-business", ["close-confirm"]),
    location: win("location", "location-change", ["city-change", "city-pick", "locate", "location-save"]),
    pos: win("pos", "pos-change", []),
    payment: win("payment", "pay-change", ["pay-provider", "pay-apply", "pay-mode", "pay-save"]),
    pos_reset: win("pos_reset", "pos-reset", ["pos-reset-save"]),
    note: win("note", "note-add", ["note-save"]),
    pc_approve: win("pc_approve", "pc-approve", ["pc-approve-confirm"]),
    pc_update: win("pc_update", "pc-update", ["pc-update-confirm"]),
    pc_move: win("pc_move", "pc-move", ["pc-move-confirm"]),
    pc_back: win("pc_back", "pc-back", ["pc-back-confirm"]),
    pc_switch: win("pc_switch", "pc-switch", ["pc-switch-confirm"]),
  },
};

export const settingsHelp: PageHelp = {
  page: "settings",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2"],
  notes: ["help.note.1", "help.note.2"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: settingsWindows.windows,
};

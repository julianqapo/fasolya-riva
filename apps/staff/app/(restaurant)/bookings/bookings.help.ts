// apps/staff/app/(restaurant)/bookings/bookings.help.ts — the help of the Bookings page and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS). Cancelling carries a warning.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type PageHelp } from "@fasolya/ui/help";

export const bookingsHelp: PageHelp = {
  page: "bookings",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: [
    { id: "day", title: "day.label", summary: "help.day.summary", steps: ["help.day.step.1"] },
    { id: "booking-add", title: "add_short", summary: "help.add.summary", steps: ["help.add.step.1", "help.add.step.2"] },
    { id: "booking", title: "help.booking.title", summary: "help.booking.summary", steps: ["help.booking.step.1"] },
    { id: "booking-edit", title: "edit", summary: "help.edit.summary", steps: ["help.edit.step.1"] },
    { id: "booking-people", title: "col.people", summary: "help.people.summary", steps: ["help.people.step.1"] },
    { id: "table-pick", title: "col.table", summary: "help.table.summary", steps: ["help.table.step.1"] },
    { id: "booking-save", title: "save", summary: "help.save.summary", steps: ["help.save.step.1"] },
    { id: "booking-deposit", title: "deposit", summary: "help.deposit.summary", steps: ["help.deposit.step.1"] },
    { id: "deposit-method", title: "paid_by", summary: "help.method.summary", steps: ["help.method.step.1"] },
    { id: "deposit-save", title: "take_deposit", summary: "help.deposit_save.summary", steps: ["help.deposit_save.step.1"] },
    { id: "booking-arrived", title: "arrived", summary: "help.arrived.summary", steps: ["help.arrived.step.1"] },
    { id: "arrived-save", title: "seat_them", summary: "help.arrived_save.summary", steps: ["help.arrived_save.step.1"] },
    { id: "booking-cancel", title: "cancel", summary: "help.cancel.summary", steps: ["help.cancel.step.1"], warnings: ["help.cancel.warning"] },
    { id: "cancel-kind", title: "what_happened", summary: "help.cancel_kind.summary", steps: ["help.cancel_kind.step.1"] },
    { id: "cancel-save", title: "cancel_title", summary: "help.cancel.summary", steps: ["help.cancel.step.1"], warnings: ["help.cancel.warning"] },
    { id: "back", title: "title", summary: "help.back.summary", steps: ["help.back.step.1"] },
    { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    tableHelp,
    installHelp,
    sidebarHelp,
    signOutHelp,
  ],
};

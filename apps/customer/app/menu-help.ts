// apps/customer/app/menu-help.ts — the help of the windows the menu and order parts draw (menu-parts.tsx): the note,
// the delivery's phone and address, the photos, each opened by its own "?" (owner, 2026-12-08: a window explains only itself).
import type { HelpEntry, PageHelp } from "@fasolya/ui/help";

const e = (id: string, title: string, key = id.replace(/-/g, "_")): HelpEntry =>
  ({ id, title, summary: `help.${key}.summary`, steps: [`help.${key}.step.1`] });

/** The menu's windows, each with its own help (menu-parts.tsx: NoteWindow, DeliverWindow, PhotoWindow). */
export const menuWindows: { windows: Record<string, PageHelp> } = {
  windows: {
    note: { page: "note", title: "help.win_note.title", purpose: "help.win_note.purpose", steps: ["help.win_note.step.1"], notes: [],
      buttons: [] },
    deliver: { page: "deliver", title: "help.win_deliver.title", purpose: "help.win_deliver.purpose",
      steps: ["help.win_deliver.step.1", "help.win_deliver.step.2"], notes: [],
      buttons: [e("order-add-phone", "add_phone"), e("order-add-address", "add_address")] },
    photos: { page: "photos", title: "help.win_photos.title", purpose: "help.win_photos.purpose", steps: ["help.win_photos.step.1"], notes: [],
      buttons: [] },   // its − and + are the menu's own, explained by the page's "?"
  },
};

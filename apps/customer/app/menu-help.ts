// apps/customer/app/menu-help.ts — the help of the buttons the menu and order parts draw (menu-parts.tsx), listed by
// every page that shows them (a place's page, the table page's Menu tab), so its help explains every button; and the
// help of their windows (the note, the delivery's phone and address, the photos), each opened by its own "?"
// (owner, 2026-12-08: a window explains only itself).
import type { HelpEntry, PageHelp } from "@fasolya/ui/help";

const e = (id: string, title: string, key = id.replace(/-/g, "_")): HelpEntry =>
  ({ id, title, summary: `help.${key}.summary`, steps: [`help.${key}.step.1`] });

export const menuHelp: HelpEntry[] = [
  e("kind", "help.kind.title"),
  e("section", "help.section.title"),
  e("menu-view", "help.menu_view.title"),
  e("dish", "help.dish.title"),
  e("dish-photo", "help.dish_photo.title"),
  e("qty", "help.qty.title"),
  e("note", "help.note.title"),
  e("pick-phone", "deliver.phone"),
  e("pick-address", "deliver.address"),
  e("view-order", "view_order", "view"),
  { ...e("place-order", "place_order"), warnings: ["help.place_order.warning"] },
];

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

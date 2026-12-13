// apps/staff/app/(shared)/menu/menu.help.ts — the help of the Menu page and of every button on it (CLAUDE.md section 7,
// ONLY WHAT MATTERS). Removing a product or a section cannot be undone, so those carry a warning.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type HelpEntry, type PageHelp } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
    { id: "back", title: "title", summary: "help.back.summary", steps: ["help.back.step.1"] },
    { id: "product-edit", title: "edit", summary: "help.edit.summary", steps: ["help.edit.step.1", "help.edit.step.2"], needs: ["manage_menu"] },
    { id: "section-pick", title: "help.section_pick.title", summary: "help.section_pick.summary", steps: ["help.section_pick.step.1"] },
    { id: "section-add", title: "section.add", summary: "help.section_add.summary", steps: ["help.section_add.step.1", "help.section_add.step.2"], needs: ["manage_menu"] },
    { id: "sections-manage", title: "sections.button", summary: "help.sections.summary", steps: ["help.sections.step.1"], needs: ["manage_menu"] },
    { id: "section-open", title: "section.edit", summary: "help.section_edit.summary", steps: ["help.section_edit.step.1", "help.section_edit.step.2"], needs: ["manage_menu"] },
    { id: "section-save", title: "help.section_save.title", summary: "help.section_save.summary", steps: ["help.section_save.step.1"], needs: ["manage_menu"] },
    { id: "section-remove", title: "help.section_remove.title", summary: "help.section_remove.summary", steps: ["help.section_remove.step.1"],
      warnings: ["help.section_remove.warning"], needs: ["manage_menu"] },
    { id: "photo-open", title: "help.photo_open.title", summary: "help.photo_open.summary", steps: ["help.photo_open.step.1"] },
    { id: "photo-add", title: "photo.add", summary: "help.photo_add.summary", steps: ["help.photo_add.step.1"], needs: ["manage_menu"] },
    { id: "photo-choose", title: "photo.choose", summary: "help.photo_choose.summary", steps: ["help.photo_choose.step.1"], needs: ["manage_menu"] },
    { id: "photo-save", title: "photo.save", summary: "help.photo_save.summary", steps: ["help.photo_save.step.1"], needs: ["manage_menu"] },
    { id: "photo-remove", title: "photo.remove", summary: "help.photo_remove.summary", steps: ["help.photo_remove.step.1"],
      warnings: ["help.photo_remove.warning"], needs: ["manage_menu"] },
    { id: "sale-filter", title: "help.sale.title", summary: "help.sale.summary", steps: ["help.sale.step.1"] },
    { id: "product-pick", title: "help.product_pick.title", summary: "help.product_pick.summary", steps: ["help.product_pick.step.1"] },
    { id: "product-active", title: "sold_now", summary: "help.active.summary", steps: ["help.active.step.1"], needs: ["manage_menu"] },
    { id: "product-add", title: "product.add", summary: "help.product_add.summary", steps: ["help.product_add.step.1", "help.product_add.step.2"], needs: ["manage_menu"] },
    { id: "description-languages", title: "field.description_languages", summary: "help.description.summary", steps: ["help.description.step.1"] },
    { id: "name-languages", title: "field.other_languages", summary: "help.languages.summary", steps: ["help.languages.step.1"] },
    { id: "kind-kitchen", title: "kind.kitchen", summary: "help.kitchen.summary", steps: ["help.kitchen.step.1"], needs: ["manage_menu"] },
    { id: "kind-stock", title: "kind.stock", summary: "help.stock.summary", steps: ["help.stock.step.1"], needs: ["manage_menu"] },
    { id: "product-remove", title: "help.product_remove.title", summary: "help.product_remove.summary", steps: ["help.product_remove.step.1"],
      warnings: ["help.product_remove.warning"], needs: ["manage_menu"] },
    { id: "remove-confirm", title: "help.remove_confirm.title", summary: "help.remove_confirm.summary", steps: ["help.remove_confirm.step.1"],
      warnings: ["help.remove_confirm.warning"], needs: ["manage_menu"] },
    { id: "menu-qr", title: "qr.button", summary: "help.menu_qr.summary", steps: ["help.menu_qr.step.1", "help.menu_qr.step.2"] },
    { id: "qr-download", title: "qr.download", summary: "help.qr_download.summary", steps: ["help.qr_download.step.1"] },
    { id: "menu-notes", title: "notes.title", summary: "help.notes.summary", steps: ["help.notes.step.1"] },
    { id: "note-save", title: "notes.add", summary: "help.note_save.summary", steps: ["help.note_save.step.1"], needs: ["manage_menu"] },
    { id: "note-remove", title: "help.note_remove.title", summary: "help.note_remove.summary", steps: ["help.note_remove.step.1"], needs: ["manage_menu"] },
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
  return { page: `menu/${name}`, title: o.title, purpose: o.summary, steps: [], notes: [], buttons: pick(ids) };
};
/** Buttons drawn only inside a window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["description-languages", "kind-kitchen", "kind-stock", "name-languages", "photo-choose", "photo-remove", "photo-save", "note-remove", "note-save", "qr-download", "remove-confirm", "section-add", "section-open", "section-remove", "section-save"]);

export const menuWindows = {
  windows: {
    photo_add: win("photo_add", "photo-add", ["photo-save", "photo-choose"]),
    photo: win("photo", "photo-open", ["photo-remove"]),
    product: win("product", "product-edit", ["description-languages", "name-languages", "kind-kitchen", "kind-stock", "product-active", "product-remove"]),
    sections: win("sections", "sections-manage", ["section-add", "section-open"]),
    section: win("section", "section-open", ["description-languages", "name-languages", "section-remove", "section-save"]),
    remove: win("remove", "product-remove", ["remove-confirm"]),
    qr: win("qr", "menu-qr", ["qr-download"]),
    notes: win("notes", "menu-notes", ["note-remove", "note-save"]),
  },
};

export const menuHelp: PageHelp = {
  page: "menu",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: menuWindows.windows,
};

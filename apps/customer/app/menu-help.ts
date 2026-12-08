// apps/customer/app/menu-help.ts — the help of the buttons the menu and order parts draw (menu-parts.tsx), listed by
// every page that shows them (a place's page, the table page's Menu tab), so its help explains every button.
import type { HelpEntry } from "@fasolya/ui/help";

export const menuHelp: HelpEntry[] = [
  { id: "kind", title: "help.kind.title", summary: "help.kind.summary", steps: ["help.kind.step.1"] },
  { id: "section", title: "help.section.title", summary: "help.section.summary", steps: ["help.section.step.1"] },
  { id: "menu-view", title: "help.menu_view.title", summary: "help.menu_view.summary", steps: ["help.menu_view.step.1"] },
  { id: "dish", title: "help.dish.title", summary: "help.dish.summary", steps: ["help.dish.step.1"] },
  { id: "dish-photo", title: "help.dish_photo.title", summary: "help.dish_photo.summary", steps: ["help.dish_photo.step.1"] },
  { id: "photo-nav", title: "help.photo_nav.title", summary: "help.photo_nav.summary", steps: ["help.photo_nav.step.1"] },
  { id: "qty", title: "help.qty.title", summary: "help.qty.summary", steps: ["help.qty.step.1"] },
  { id: "note", title: "help.note.title", summary: "help.note.summary", steps: ["help.note.step.1"] },
  { id: "save-note", title: "note.save", summary: "help.save_note.summary", steps: ["help.save_note.step.1"] },
  { id: "pick-phone", title: "deliver.phone", summary: "help.pick_phone.summary", steps: ["help.pick_phone.step.1"] },
  { id: "pick-address", title: "deliver.address", summary: "help.pick_address.summary", steps: ["help.pick_address.step.1"] },
  { id: "choose-phone", title: "deliver.phone_title", summary: "help.choose_phone.summary", steps: ["help.choose_phone.step.1"] },
  { id: "choose-address", title: "deliver.address_title", summary: "help.choose_address.summary", steps: ["help.choose_address.step.1"] },
  { id: "order-add-phone", title: "add_phone", summary: "help.order_add_phone.summary", steps: ["help.order_add_phone.step.1"] },
  { id: "order-add-address", title: "add_address", summary: "help.order_add_address.summary", steps: ["help.order_add_address.step.1"] },
  { id: "pick-city", title: "city", summary: "help.order_pick_city.summary", steps: ["help.order_pick_city.step.1"] },
  { id: "view-order", title: "view_order", summary: "help.view.summary", steps: ["help.view.step.1"] },
  { id: "place-order", title: "place_order", summary: "help.place_order.summary", steps: ["help.place_order.step.1"],
    warnings: ["help.place_order.warning"] },
];

// apps/customer/app/menu-help.ts — the help of the buttons the menu and order parts draw (menu-parts.tsx), listed by
// every page that shows them (a place's page, the table page's Menu tab), so its help explains every button.
import type { HelpEntry } from "@fasolya/ui/help";

export const menuHelp: HelpEntry[] = [
  { id: "kind", title: "help.kind.title", summary: "help.kind.summary", steps: ["help.kind.step.1"] },
  { id: "section", title: "help.section.title", summary: "help.section.summary", steps: ["help.section.step.1"] },
  { id: "dish", title: "help.dish.title", summary: "help.dish.summary", steps: ["help.dish.step.1"] },
  { id: "qty", title: "help.qty.title", summary: "help.qty.summary", steps: ["help.qty.step.1"] },
  { id: "note", title: "help.note.title", summary: "help.note.summary", steps: ["help.note.step.1"] },
  { id: "save-note", title: "note.save", summary: "help.save_note.summary", steps: ["help.save_note.step.1"] },
  { id: "view-order", title: "view_order", summary: "help.view.summary", steps: ["help.view.step.1"] },
  { id: "place-order", title: "place_order", summary: "help.place_order.summary", steps: ["help.place_order.step.1"],
    warnings: ["help.place_order.warning"] },
];

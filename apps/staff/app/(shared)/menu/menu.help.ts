// apps/staff/app/(shared)/menu/menu.help.ts — the help of this page (menu): how-to questions, each with its steps in
// order (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13). Its panel stays open while the person works
// (HelpPanel.tsx), so the page's own windows have no "?" of their own. Each button keeps only its mark: its id, and the
// permission it needs (allowed.ts).
import type { HelpMark, PageHelp } from "@fasolya/ui/help";

const marks: HelpMark[] = [
  { id: "back" },
  { id: "product-edit", needs: ["manage_menu"] },
  { id: "section-pick" },
  { id: "sections-manage", needs: ["manage_menu"] },
  { id: "photo-open" },
  { id: "photo-add", needs: ["manage_menu"] },
  { id: "sale-filter" },
  { id: "product-pick" },
  { id: "product-active", needs: ["manage_menu"] },
  { id: "product-add", needs: ["manage_menu"] },
  { id: "product-remove", needs: ["manage_menu"] },
  { id: "menu-qr" },
  { id: "menu-notes" },
  { id: "table-sort" },
  { id: "install-app" },
  { id: "sidebar-toggle" },
  { id: "sign-out" },
  { id: "photo-save", needs: ["manage_menu"] },
  { id: "photo-choose", needs: ["manage_menu"] },
  { id: "photo-turn", needs: ["manage_menu"] },
  { id: "photo-look", needs: ["manage_menu"] },
  { id: "photo-remove", needs: ["manage_menu"] },
  { id: "description-languages" },
  { id: "name-languages" },
  { id: "kind-kitchen", needs: ["manage_menu"] },
  { id: "kind-stock", needs: ["manage_menu"] },
  { id: "section-add", needs: ["manage_menu"] },
  { id: "section-open", needs: ["manage_menu"] },
  { id: "section-remove", needs: ["manage_menu"] },
  { id: "section-save", needs: ["manage_menu"] },
  { id: "remove-confirm", needs: ["manage_menu"] },
  { id: "qr-download" },
  { id: "note-remove", needs: ["manage_menu"] },
  { id: "note-save", needs: ["manage_menu"] },
];

const q = (name: string, steps: number, warning = false) => ({ q: `help.q.${name}`,
  steps: Array.from({ length: steps }, (_, i) => `help.q.${name}.${i + 1}`), ...(warning ? { warning: `help.q.${name}.warning` } : {}) });

export const menuHelp: PageHelp = {
  page: "menu",
  title: "help.title",
  purpose: "help.purpose",
  steps: [],
  notes: [],
  buttons: marks,
  questions: [q("add", 4), q("price", 3), q("out", 2, true), q("photo", 6), q("sections", 4, true), q("notsold", 2), q("extras", 2)],
};

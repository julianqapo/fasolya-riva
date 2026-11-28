// shared/ui/help.ts — the shape of every page's help (CLAUDE.md section 7; ui-instructions.txt section 7). Each page's
// <page>.help.ts fills a PageHelp with translation keys only; the words are in the page's i18n/ files, in all four
// languages. Every button on the page has a HelpEntry, and buttons that cannot be undone carry a warning.

/** One button's help: what it does, how to use it, and what to watch out for. Every field is a translation key. */
export type HelpEntry = {
  id: string;                 // the button's help id; the button carries the same id (data-help)
  title: string;              // the button's name
  summary: string;            // what it does, in one sentence
  steps: string[];            // how to use it: at most 2 steps
  warnings?: string[];        // shown in red: for buttons that cannot be undone (delete, void, refund, close day)
  relatedActions?: string[];  // other help ids worth reading next
};

/** A whole page's help: only what matters (owner, 2026-11-27: "do not overwhelm the user"): what the page is for in one
 *  line, how to use it in at most 3 steps, at most 2 things good to know, and every button (folded in the window until
 *  asked for). help-check.test.ts holds the limits. */
export type PageHelp = {
  page: string;               // the page's path ("design", "design/motion"): remembers on this device that its help was opened
  title: string;
  purpose: string;            // one line
  steps: string[];            // at most 3
  notes: string[];            // at most 2: what the person must know (a limit, what cannot be undone)
  buttons: HelpEntry[];
};

/** Every translation key a page's help uses, so the i18n check can make sure each one exists in all four languages. */
export function helpKeys(help: PageHelp): string[] {
  return [help.title, help.purpose, ...help.steps, ...help.notes,
    ...help.buttons.flatMap((b) => [b.title, b.summary, ...b.steps, ...(b.warnings ?? [])])];
}

/** Help for the buttons the shared parts put on every page; each page lists the ones it shows with its own buttons
 *  (words in shared/ui/i18n). help-check.test.ts makes sure it does. */
export const panelHelp: HelpEntry = { id: "panel-toggle", title: "help.panel.title", summary: "help.panel.summary",
  steps: ["help.panel.step.1", "help.panel.step.2"] };
// the user card at the bottom of the side menu: it opens the look, the language and Log out (id kept, so every page lists it)
export const signOutHelp: HelpEntry = { id: "sign-out", title: "help.you.title", summary: "help.sign_out.summary",
  steps: ["help.sign_out.step.1"] };
export const sidebarHelp: HelpEntry = { id: "sidebar-toggle", title: "help.sidebar.title", summary: "help.sidebar.summary",
  steps: ["help.sidebar.step.1"] };
// "Install app" in the menu (AppShell): the install window, with one tap or this browser's steps (CLAUDE.md section 6)
export const installHelp: HelpEntry = { id: "install-app", title: "help.install.title", summary: "help.install.summary",
  steps: ["help.install.step.1", "help.install.step.2"] };
// the headings of the shared Table (STRICT SCREEN RULES 18): tapped, they sort the whole table
export const tableHelp: HelpEntry = { id: "table-sort", title: "help.sort.title", summary: "help.sort.summary",
  steps: ["help.sort.step.1", "help.sort.step.2"] };

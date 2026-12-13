// shared/ui/help.ts — the shape of every page's help (CLAUDE.md section 7; ui-instructions.txt section 7). Each page's
// <page>.help.ts fills a PageHelp with translation keys only; the words are in the page's i18n/ files, in all four
// languages. Every button on the page has a HelpEntry, and buttons that cannot be undone carry a warning.
// A page whose help is QUESTIONS (owner, 2026-12-13; Expenses first) shows "How do I …?" with ordered steps instead, in a
// panel that stays open while the person works (HelpPanel.tsx); its buttons keep only their mark (id and needs), no words.

/** One button's help: what it does, how to use it, and what to watch out for. Every field is a translation key. */
export type HelpEntry = {
  id: string;                 // the button's help id; the button carries the same id (data-help)
  title: string;              // the button's name
  summary: string;            // what it does, in one sentence
  steps: string[];            // how to use it: at most 2 steps
  warnings?: string[];        // shown in red: for buttons that cannot be undone (delete, void, refund, close day)
  relatedActions?: string[];  // other help ids worth reading next
  /** The permission the button's database function needs (access_list.code), any one of them, or OWNER for what only the
   *  owner may do. A login without it sees the button faded and the page's line "Your login can't: …" (allowed.ts). */
  needs?: string[];
  /** Not listed in the help window (owner, 2026-12-13: "help explains only complicated buttons"): "window" when the button
   *  opens a window, which explains itself from its own "?"; "plain" when its meaning is plain but its entry must stay (its
   *  `needs` fades it for a login without the permission). The entry still names the window it opens (its title and line). */
  unlisted?: "window" | "plain";
};

/** A button of a page whose help is questions: only its mark, its help id and the permission it needs; no words
 *  (owner, 2026-12-13: "describing the button does not help much"). The question pages' steps name the buttons. */
export type HelpMark = { id: string; needs?: string[]; title?: undefined; summary?: undefined; steps?: undefined; warnings?: undefined; unlisted?: undefined };

/** A whole page's help: only what matters (owner, 2026-11-27: "do not overwhelm the user"): what the page is for in one
 *  line, how to use it in at most 3 steps, at most 2 things good to know, and every button (folded in the window until
 *  asked for). help-check.test.ts holds the limits. */
export type PageHelp = {
  page: string;               // the page's path ("settings", "inventory"): remembers on this device that its help was opened
  title: string;
  purpose: string;            // one line
  steps: string[];            // at most 3
  notes: string[];            // at most 2: what the person must know (a limit, what cannot be undone)
  buttons: (HelpEntry | HelpMark)[];   // marks only on a page with questions (help-check.test.ts)
  /** What the page itself needs to show its rows (Reports: view_reports), any one of them; said in the same line. */
  needs?: string[];
  /** Each window the page opens has its own "?" with its own help (owner, 2026-12-08: "one help that explains everything
   *  becomes overwhelming"): what the window is for, at most 2 steps, and only the buttons inside it. The page's help
   *  then lists only the buttons on the page itself. Keyed by the window's name; its Modal passes help={{ of: X.windows.name, t }}. */
  windows?: Record<string, PageHelp>;
  /** How-to questions (owner, 2026-12-13: "explain things that are complicated and how to do them, what to press and the
   *  right order"): each one opens its ordered steps. A page with questions shows only them (and its purpose); its buttons
   *  are marks without words, and its windows have no "?" of their own, since the steps walk through them. */
  questions?: HelpQuestion[];
};

/** One "How do I …?": the question, its steps in order (what to tap, which field), and a red warning when a step cannot
 *  be undone. Every field is a translation key. */
export type HelpQuestion = { q: string; steps: string[]; warning?: string };

/** A button whose meaning is plain (Cancel, Save, Close, Back, Copy link, Remove, picking one item from a list) carries
 *  data-help="obvious" and has no help entry (owner, 2026-12-08: "some buttons are obvious, they don't need to be
 *  explained; it makes it overwhelming"). It still carries the marker, so every button is a decision, never forgotten. */
export const OBVIOUS = "obvious";

/** In a `needs` list: only the owner (fn_staff_login's p_owner_only), never a permission someone can be given. */
export const OWNER = "owner";

/** Every button of a page and of its windows that needs a permission, by help id, and what the page itself needs: what
 *  the staff app checks against the login (apps/staff/app/allowed.tsx). */
export function gatesOf(help: PageHelp): { buttons: Map<string, string[]>; page: string[] } {
  const buttons = new Map<string, string[]>();
  const walk = (h: PageHelp) => {
    for (const b of h.buttons) if (b.needs?.length) buttons.set(b.id, b.needs);
    for (const w of Object.values(h.windows ?? {})) walk(w);
  };
  walk(help);
  return { buttons, page: help.needs ?? [] };
}

/** The shared frame's windows: the person's own choices (look, language, notifications, Log out) and the phone's More
 *  menu (pages, Install, the same choices). Every button in them is plain, so their help is only what they are for. */
export const shellWindows: { windows: Record<string, PageHelp> } = {
  windows: {
    you: { page: "you", title: "help.win_you.title", purpose: "help.win_you.purpose", steps: ["help.win_you.step.1"], notes: [], buttons: [] },
    menu: { page: "menu", title: "help.win_menu.title", purpose: "help.win_menu.purpose", steps: ["help.win_menu.step.1"], notes: [], buttons: [] },
    install: { page: "install", title: "help.win_install.title", purpose: "help.win_install.purpose", steps: ["help.win_install.step.1"], notes: [], buttons: [] },
  },
};

/** What a window hands the shared Modal for its "?": its own help, and the translate function that has its words. */
export type ModalHelp = { of: PageHelp; t: (key: string) => string };

/** Every translation key a page's help uses, so the i18n check can make sure each one exists in all four languages. */
export function helpKeys(help: PageHelp): string[] {
  return [help.title, help.purpose, ...help.steps, ...help.notes,
    ...help.buttons.flatMap((b) => [b.title, b.summary, ...(b.steps ?? []), ...(b.warnings ?? [])]).filter((k): k is string => !!k),
    ...(help.questions ?? []).flatMap((q) => [q.q, ...q.steps, ...(q.warning ? [q.warning] : [])]),
    ...Object.values(help.windows ?? {}).flatMap(helpKeys)];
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

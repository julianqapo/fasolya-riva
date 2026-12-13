// apps/staff/app/(shared)/corrections/corrections.help.ts — the help of the Corrections page and of every button on it
// (CLAUDE.md section 7, ONLY WHAT MATTERS). Every correction carries a warning: it cannot be undone.
import { installHelp, sidebarHelp, signOutHelp, tableHelp, type HelpEntry, type PageHelp } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
    { id: "period", title: "period.label", summary: "help.period.summary", steps: ["help.period.step.1"] },
    { id: "bill", title: "help.bill.title", summary: "help.bill.summary", steps: ["help.bill.step.1"] },
    { id: "fix-payment", title: "help.fix.title", summary: "help.fix.summary", steps: ["help.fix.step.1"], needs: ["corrections"] },
    { id: "money-back", title: "money_back", summary: "help.money_back.summary", steps: ["help.money_back.step.1"], needs: ["corrections"] },
    { id: "items-back", title: "items_back", summary: "help.items_back.summary", steps: ["help.items_back.step.1"], needs: ["corrections"] },
    { id: "items-count", title: "help.count.title", summary: "help.count.summary", steps: ["help.count.step.1"] },
    { id: "to-stock", title: "to_stock", summary: "help.to_stock.summary", steps: ["help.to_stock.step.1"] },
    { id: "todays-rate", title: "todays_rate", summary: "help.todays_rate.summary", steps: ["help.todays_rate.step.1"], warnings: ["help.todays_rate.warning"], needs: ["corrections"] },
    { id: "tab-person", title: "tab.title", summary: "help.tab.summary", steps: ["help.tab.step.1"] },
    { id: "method", title: "paid_by", summary: "help.method.summary", steps: ["help.method.step.1"] },
    { id: "back-currency", title: "back_in", summary: "help.back_currency.summary", steps: ["help.back_currency.step.1"] },
    { id: "money-back-save", title: "give_back", summary: "help.money_back.summary", steps: ["help.money_back.step.1"], warnings: ["help.warning"], needs: ["corrections"] },
    { id: "items-back-save", title: "take_back", summary: "help.items_back.summary", steps: ["help.items_back.step.1"], warnings: ["help.warning"], needs: ["corrections"] },
    { id: "fix-save", title: "fix_it", summary: "help.fix.summary", steps: ["help.fix.step.1"], warnings: ["help.warning"], needs: ["corrections"] },
    { id: "back", title: "title", summary: "help.back.summary", steps: ["help.back.step.1"] },
    // an online payment on no bill (0303): Give back on its row, then how it went back in its window
    { id: "late-give-back", title: "late.give_back", summary: "help.late.summary", steps: ["help.late.step.1"], needs: ["corrections"] },
    { id: "back-how", title: "late.how", summary: "help.back_how.summary", steps: ["help.back_how.step.1"] },
    { id: "give-back-save", title: "late.save", summary: "help.late.summary", steps: ["help.late.step.1"], warnings: ["help.late.warning"], needs: ["corrections"] },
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
  return { page: `corrections/${name}`, title: o.title, purpose: o.summary, steps: [], notes: [], buttons: pick(ids) };
};
/** Buttons drawn only inside a window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["back-currency", "back-how", "fix-save", "give-back-save", "items-back-save", "items-count", "method", "money-back-save", "tab-person", "to-stock", "todays-rate"]);

export const correctionsWindows = {
  windows: {
    money_back: win("money_back", "money-back", ["tab-person", "method", "back-currency", "money-back-save"]),
    items_back: win("items_back", "items-back", ["tab-person", "method", "back-currency", "items-back-save", "items-count", "to-stock"]),
    fix: win("fix", "fix-payment", ["tab-person", "method", "todays-rate", "fix-save"]),
    give_back: win("give_back", "late-give-back", ["back-how", "give-back-save"]),
  },
};

export const correctionsHelp: PageHelp = {
  page: "corrections",
  needs: ["corrections"],   // what the page needs to show its rows, any one (allowed.tsx)
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1", "help.note.2"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: correctionsWindows.windows,
};

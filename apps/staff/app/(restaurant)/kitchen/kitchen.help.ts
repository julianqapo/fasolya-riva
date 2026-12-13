// apps/staff/app/(restaurant)/kitchen/kitchen.help.ts — the help of the Kitchen page and of every button on it (CLAUDE.md
// section 7, ONLY WHAT MATTERS), and of the new-order alert's window (EVERY WINDOW EXPLAINS ITSELF).
import { installHelp, sidebarHelp, signOutHelp, type HelpEntry, type PageHelp } from "@fasolya/ui/help";

const entries: HelpEntry[] = [
  { id: "kitchen-filter", title: "filter.label", summary: "help.filter.summary", steps: ["help.filter.step.1"] },
  { id: "kitchen-sections", title: "sections.label", summary: "help.sections.summary", steps: ["help.sections.step.1"] },
  { id: "kitchen-alert", title: "alert.title", summary: "help.alert.summary", steps: ["help.alert.step.1"] },
  { id: "kitchen-sound-on", title: "sound.on", summary: "help.sound_on.summary", steps: ["help.sound_on.step.1"] },
  { id: "dish-ready", title: "help.dish.title", summary: "help.dish.summary", steps: ["help.dish.step.1"], needs: ["take_orders"] },
  { id: "ticket-ready", title: "all_ready", summary: "help.all.summary", steps: ["help.all.step.1"], needs: ["take_orders"] },
  { id: "retry", title: "retry", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
  // inside the alert's window only
  { id: "kitchen-alert-sound", title: "alert.sound", summary: "help.alert_sound.summary", steps: [] },
  { id: "kitchen-alert-flash", title: "alert.flash", summary: "help.alert_flash.summary", steps: [] },
  { id: "kitchen-alert-seconds", title: "alert.seconds", summary: "help.alert_seconds.summary", steps: [] },
  { id: "kitchen-alert-test", title: "alert.test", summary: "help.alert_test.summary", steps: [] },
  installHelp,
  sidebarHelp,
  signOutHelp,
];
const pick = (ids: string[]) => ids.map((id) => entries.find((e) => e.id === id)!);
/** A window's help: the title and line of the button that opens it, and only the buttons inside it. */
const win = (name: string, opener: string, ids: string[]): PageHelp => {
  const o = entries.find((e) => e.id === opener)!;
  return { page: `kitchen/${name}`, title: o.title, purpose: o.summary, steps: [], notes: [], buttons: pick(ids) };
};
/** Buttons drawn only inside a window: explained by that window's "?", not the page's. */
const onlyInWindows = new Set(["kitchen-alert-sound", "kitchen-alert-flash", "kitchen-alert-seconds", "kitchen-alert-test"]);

export const kitchenWindows = {
  windows: {
    alert: win("alert", "kitchen-alert", ["kitchen-alert-sound", "kitchen-alert-flash", "kitchen-alert-seconds", "kitchen-alert-test"]),
  },
};

export const kitchenHelp: PageHelp = {
  page: "kitchen",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2"],
  notes: ["help.note.1"],
  buttons: entries.filter((e) => !onlyInWindows.has(e.id)),
  windows: kitchenWindows.windows,
};

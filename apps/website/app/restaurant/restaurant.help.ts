// apps/website/app/restaurant/restaurant.help.ts — the help of fasolya.com's restaurant page and of every button and link
// on it (CLAUDE.md section 7).
import type { PageHelp } from "@fasolya/ui/help";

const b = (id: string, title: string, steps = 1) => ({ id, title, summary: `help.${id}.summary`,
  steps: Array.from({ length: steps }, (_, i) => `help.${id}.step.${i + 1}`) });

/** A window's help: the title and one line of the button that opens it (owner, 2026-12-08: each window explains itself
 *  from its own "?"); their buttons are the shared choices and the feature's own words, so none is listed. */
const win = (name: string, opener: ReturnType<typeof b>): PageHelp =>
  ({ page: `website-restaurant/${name}`, title: opener.title, purpose: opener.summary, steps: [], notes: [], buttons: [] });

export const restaurantWindows = {
  windows: { choices: win("choices", b("choices", "choices")), feature: win("feature", b("feature", "help.feature.title")),
    privacy: win("privacy", b("privacy", "privacy")) },
};

export const restaurantHelp: PageHelp = {
  page: "website-restaurant",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: ["help.note.1"],
  buttons: [
    b("section", "help.section.title"), b("start", "start"), b("customer-app", "apps.customer.open"),
    b("staff-app", "apps.staff.open"), b("see-features", "see_features"), b("feature-group", "help.feature-group.title"),
    b("feature", "help.feature.title"), b("choices", "choices"), b("privacy", "privacy"),
  ],
  windows: restaurantWindows.windows,
};

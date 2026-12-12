// apps/website/app/restaurant/restaurant.content.ts — what the restaurant page lists: its features in their groups, and
// the subscription's price. Plain data, apart from the page's logic (restaurant.logic.ts, which runs only in the browser),
// so the server can read it too, for what Google is told about the site (site.ts). The words are in the i18n files.

/** Every feature, in four groups of at most five, so each group's list fits a phone without scrolling (STRICT SCREEN
 *  RULES 15); each feature has `feature.<id>.title`, `.line`, `.1`–`.3` and `.note`, each group `group.<id>`, in the
 *  i18n files. Only what the app really does is listed (each is in sql/RULES.md or a staff page), except "supply",
 *  not built yet and shown as "Coming soon" (owner, 2026-12-06; future-features.md). */
export const FEATURE_GROUPS = {
  run: ["kitchen", "offline", "bookings", "staff", "languages"],
  money: ["profit", "currency", "suppliers", "debts", "reports"],
  grow: ["online", "table", "meet", "gift", "supply"],
  safe: ["backup", "history", "remote"],
} as const;
export type Group = keyof typeof FEATURE_GROUPS;
export const GROUPS = Object.keys(FEATURE_GROUPS) as Group[];
export type Feature = (typeof FEATURE_GROUPS)[Group][number];
export const FEATURES: Feature[] = GROUPS.flatMap((g) => [...FEATURE_GROUPS[g]]);

/** The subscription's price, in US dollars a month (SUBSCRIPTION RULE): shown on Price and told to Google (site.ts). */
export const MONTHLY_USD = 15;

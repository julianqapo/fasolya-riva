// apps/staff/app/(restaurant)/kitchen/kitchen.choice.ts — which menu sections a Kitchen screen shows, and what a tap on a
// section chip changes (its logic hook uses it; kept apart so its test runs without the page's styles).
// Owner, 2026-12-13: several sections at once (soft drinks, hot drinks and beers on the bar's tablet); All turns every
// section on, and from there one can be turned off. What this device remembers: "" = every section (sections the owner
// adds later included), "-" = none, else the chosen ids. (Replaced the same day: one section at a time, like tabs.)

/** The sections shown, from what this device remembers. A section removed since it was chosen no longer counts; if every
 *  chosen one was removed, all are shown again, so a screen never goes empty by itself. */
export function shownSections(stored: string, ids: number[]): Set<number> {
  if (stored === "") return new Set(ids);
  if (stored === "-") return new Set();
  const chosen = new Set(stored.split(",").map(Number).filter((id) => ids.includes(id)));
  return chosen.size ? chosen : new Set(ids);
}

/** What this device remembers after a tap: a section is turned on or off by itself; All turns every section on, or, when
 *  every one is already on, every one off. Every section on is "" again, so a new section shows too. */
export function tapSection(stored: string, ids: number[], tapped: number | null): string {
  const now = shownSections(stored, ids);
  if (tapped === null) return now.size === ids.length ? "-" : "";
  const next = new Set(now);
  if (next.has(tapped)) next.delete(tapped); else next.add(tapped);
  if (next.size === ids.length) return "";
  return next.size ? ids.filter((id) => next.has(id)).join(",") : "-";
}

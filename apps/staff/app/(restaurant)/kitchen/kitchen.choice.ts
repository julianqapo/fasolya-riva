// apps/staff/app/(restaurant)/kitchen/kitchen.choice.ts — what the Kitchen remembers when a section chip is tapped (its
// logic hook uses it; kept apart so its test runs without the page's styles).
/** What this device remembers after a chip is tapped: that one section, or "" for All sections. Never the sections chosen
 *  before (owner, 2026-12-13: Drinks, then Kitchen, must show Kitchen). */
export function sectionChoice(id: number | null): string {
  return id === null ? "" : String(id);
}

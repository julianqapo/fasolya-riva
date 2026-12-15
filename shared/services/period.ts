// shared/services/period.ts — where each period a report page offers starts (Reports and Insights): today, the last 7
// days, this month, this year, in the business's own day (its time zone, as fn_business_today counts it). Plain code, no
// React, so it is tested on its own. Used by two pages, so it lives here (CLAUDE.md section 1).
import { businessZone, zonedParts, zonedTime } from "./zone.ts";

export type Period = "today" | "week" | "month" | "year";
/** The start of a period: today, the last 7 days, this month (from the 1st), this year (from 1 January). */
export function periodStart(p: Period, now = new Date(), tz = businessZone()): Date {
  const d = zonedParts(now, tz);
  if (p === "week") return zonedTime(d.y, d.m, d.d - 6, 0, 0, tz);
  if (p === "month") return zonedTime(d.y, d.m, 1, 0, 0, tz);
  if (p === "year") return zonedTime(d.y, 1, 1, 0, 0, tz);
  return zonedTime(d.y, d.m, d.d, 0, 0, tz);
}

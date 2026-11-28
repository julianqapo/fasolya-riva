// apps/staff/app/(shared)/reports/reports.period.ts — where each Reports period starts (plain code, no React, so it is
// tested on its own).
import { businessZone, zonedParts, zonedTime } from "@fasolya/services/zone";

export type Period = "today" | "week" | "month" | "year";
/** The start of a period, in the business's own day (its time zone, as fn_business_today counts it): today, the last 7
 *  days, this month (from the 1st), this year (from 1 January). */
export function periodStart(p: Period, now = new Date(), tz = businessZone()): Date {
  const d = zonedParts(now, tz);
  if (p === "week") return zonedTime(d.y, d.m, d.d - 6, 0, 0, tz);
  if (p === "month") return zonedTime(d.y, d.m, 1, 0, 0, tz);
  if (p === "year") return zonedTime(d.y, 1, 1, 0, 0, tz);
  return zonedTime(d.y, d.m, d.d, 0, 0, tz);
}

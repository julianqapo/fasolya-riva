// apps/staff/app/(shared)/reports/reports.period.ts — where each Reports period starts (plain code, no React, so it is
// tested on its own).
export type Period = "today" | "week" | "month" | "year";
/** The start of a period, in the device's day: today, the last 7 days, this month (from the 1st), this year (from 1 January).
 *  shortcut: the device's time zone, not the business's (fn_business_today); upgrade when the session carries it. */
export function periodStart(p: Period, now = new Date()): Date {
  const d = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  if (p === "week") d.setDate(d.getDate() - 6);
  if (p === "month") d.setDate(1);
  if (p === "year") d.setMonth(0, 1);
  return d;
}

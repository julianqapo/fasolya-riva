// apps/staff/app/(shared)/reports/reports.logic.ts — the Reports page's state: the period picked (today, 7 days, 30 days,
// this year), the sales of the bills closed in it, the money now per currency, and the month-ends. Reads only, through
// useServices(). No JSX.
"use client";
import { useCallback, useEffect, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { ReportsData } from "@fasolya/services/reports";
import { periodStart, type Period } from "./reports.period.ts";

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type { Period } from "./reports.period.ts";

export function useReports() {
  const { db } = useServices();
  const [period, setPeriod] = useState<Period>("today");
  const [data, setData] = useState<ReportsData | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);

  const load = useCallback(async () => {
    setLoadError(null); setData(null);
    try { setData(await withTimeout(db.reports.load(periodStart(period)))); } catch (e) { setLoadError(errorKey(errorCode(e))); }
  }, [db, period]);
  useEffect(() => { void load(); }, [load]);

  return { period, setPeriod, data, loading: data === null && loadError === null, loadError, retry: () => void load() };
}
export type ReportsState = ReturnType<typeof useReports>;

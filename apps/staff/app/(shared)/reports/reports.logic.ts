// apps/staff/app/(shared)/reports/reports.logic.ts — the Reports page's state, as designed in parked/apple-design/studio.html:
// the period picked (today, 7 days, this month, this year), the sales of the bills closed in it, the money now, how many
// suppliers and customers are owed, and the month-ends as a table loaded 50 at a time and sorted by the column tapped,
// newest first at the start (the database does it: list_month_ends, TABLE READ RULE). Reads only, through useServices().
// No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { MonthPage, MonthSort, ReportsData } from "@fasolya/services/reports";
import type { Sort } from "@fasolya/ui/components/Table";
import { periodStart, type Period } from "./reports.period.ts";
import { reportsHelp } from "./reports.help.ts";
import { usePageAllowed } from "../../allowed.tsx";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type { Period } from "./reports.period.ts";

export function useReports(t: T) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(reportsHelp);
  const { db } = useServices();
  const [period, setPeriod] = useState<Period>("today");
  const [data, setData] = useState<ReportsData | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  // the month-end table
  const [page, setPage] = useState<MonthPage | null>(null);
  const [pageError, setPageError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [sort, setSort] = useState<Sort>({ by: "month", descending: true });   // newest first, its arrow from the first load
  const asked = useRef(0);

  // only the newest period tapped may answer: a slow Today, tapped just before 7 days, never shows under "7 days"
  const periodAsked = useRef(0);
  const load = useCallback(async () => {
    const n = ++periodAsked.current;
    setLoadError(null); setData(null);
    try { const d = await withTimeout(db.reports.load(periodStart(period))); if (n === periodAsked.current) setData(d); }
    catch (e) { if (n === periodAsked.current) setLoadError(errorKey(errorCode(e))); }
  }, [db, period]);
  useEffect(() => { void load(); }, [load]);

  const ask = useCallback((offset: number) => withTimeout(db.reports.months({ sort: sort.by as MonthSort, descending: sort.descending, offset })),
    [db, sort]);
  const loadMonths = useCallback(async () => {
    const n = ++asked.current;
    setPageError(null); setMoreError(null); setPage(null);
    try { const p = await ask(0); if (n === asked.current) setPage(p); }
    catch (e) { if (n === asked.current) setPageError(errorKey(errorCode(e))); }
  }, [ask]);
  useEffect(() => { void loadMonths(); }, [loadMonths]);
  const more = useCallback(async () => {
    if (!page || loadingMore || page.rows.length >= page.total) return;
    const n = asked.current;
    setLoadingMore(true); setMoreError(null);
    try {
      const next = await ask(page.rows.length);
      if (n === asked.current) setPage((p) => p && { ...next, rows: [...p.rows, ...next.rows] });
    } catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { setLoadingMore(false); }
  }, [page, loadingMore, ask]);
  const months = useMemo(() => page?.rows ?? [], [page]);

  return {
    period, setPeriod, data, loading: data === null && loadError === null, loadError, retry: () => void load(),
    months, monthsLoading: page === null && pageError === null, pageError, retryMonths: () => void loadMonths(),
    sort, setSort, paging: { loaded: months.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
  };
}
export type ReportsState = ReturnType<typeof useReports>;

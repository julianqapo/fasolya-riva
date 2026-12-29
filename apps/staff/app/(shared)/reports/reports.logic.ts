// apps/staff/app/(shared)/reports/reports.logic.ts — the Reports page's state, as designed in parked/apple-design/studio.html:
// the period picked (today, 7 days, this month, this year), the sales of the bills closed in it, the money now, how many
// suppliers and customers are owed, and the month-ends as a table loaded 50 at a time and sorted by the column tapped,
// newest first at the start (the database does it: list_month_ends, TABLE READ RULE). Reads only, through useServices().
// No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import type { MonthPage, MonthSort, ReportsData } from "@fasolya/services/reports";
import type { Sort } from "@fasolya/ui/components/Table";
import { periodStart, type Period } from "./reports.period.ts";
import { reportsHelp } from "./reports.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["INVALID_VALUE", "NOT_FOUND", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type { Period } from "./reports.period.ts";

const joinMonths = (prev: MonthPage["rows"], next: MonthPage): MonthPage => {
  const seen = new Set(prev.map((r) => r.month));
  return { ...next, rows: [...prev, ...next.rows.filter((r) => !seen.has(r.month))] };
};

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
  const moreSeq = useRef(0);
  const loadingMoreRef = useRef(false);
  const hasPage = useRef(false);

  // only the newest period tapped may answer: a slow Today, tapped just before 7 days, never shows under "7 days"
  const periodAsked = useRef(0);
  const hasData = useRef(false);
  // quiet: read again with the figures kept on screen until the new ones come (on-return.ts); a failed quiet read keeps them
  const load = useCallback(async (quiet = false) => {
    const n = ++periodAsked.current;
    if (!quiet) { setLoadError(null); setData(null); hasData.current = false; }
    try { const d = await withTimeout(db.reports.load(periodStart(period))); if (n === periodAsked.current) { setData(d); hasData.current = true; setLoadError(null); } }
    catch (e) { if (n === periodAsked.current && (!quiet || !hasData.current)) setLoadError(errorKey(errorCode(e))); }
  }, [db, period]);
  useEffect(() => { void load(); }, [load]);

  const ask = useCallback((offset: number) => withTimeout(db.reports.months({ sort: sort.by as MonthSort, descending: sort.descending, offset })),
    [db, sort]);
  // quiet: as many months as the screen holds, read again in place
  const loadMonths = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    if (!quiet) { moreSeq.current++; loadingMoreRef.current = false; setPageError(null); setMoreError(null); setLoadingMore(false); setPage(null); hasPage.current = false; }
    try {
      // months have no id to join on (one row per month): deduplicated by month key
      let p = await ask(0);
      const want = quiet ? page?.rows.length ?? 0 : 0;
      while (p.rows.length < Math.min(want, p.total)) {
        const next = await ask(p.rows.length);
        if (next.rows.length === 0) break;
        const merged = joinMonths(p.rows, next);
        if (merged.rows.length === p.rows.length) break;
        p = merged;
      }
      if (n === asked.current) { hasPage.current = true; setPage(p); setPageError(null); }
    }
    catch (e) { if (n === asked.current && (!quiet || !hasPage.current)) setPageError(errorKey(errorCode(e))); }
  }, [ask, page?.rows.length]);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- a new sort starts again from the top
  useEffect(() => { void loadMonths(); }, [ask]);
  const more = useCallback(async () => {
    if (!page || loadingMoreRef.current || page.rows.length >= page.total) return;
    const n = asked.current;
    const m = ++moreSeq.current;
    loadingMoreRef.current = true; setLoadingMore(true); setMoreError(null);
    try {
      const next = await ask(page.rows.length);
      if (n === asked.current) setPage((p) => p && joinMonths(p.rows, next));
    } catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { if (m === moreSeq.current) { loadingMoreRef.current = false; setLoadingMore(false); } }
  }, [page, ask]);
  const months = useMemo(() => page?.rows ?? [], [page]);

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void load(true); void loadMonths(true); });
  return {
    period, setPeriod, data, loading: data === null && loadError === null, loadError, retry: () => void load(),
    months, monthsLoading: page === null && pageError === null, pageError, retryMonths: () => void loadMonths(),
    sort, setSort, paging: { loaded: months.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
  };
}
export type ReportsState = ReturnType<typeof useReports>;

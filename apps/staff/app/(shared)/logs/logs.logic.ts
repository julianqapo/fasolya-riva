// apps/staff/app/(shared)/logs/logs.logic.ts — the Change history's state, as designed in parked/apple-design/studio.html:
// the period (today, 7 days, 30 days) and the person (everyone or one), the changes as a table loaded 50 at a time and sorted
// by the column tapped, newest first at the start (the database does it: list_logs, TABLE READ RULE), and the change picked
// (the first until one is tapped). Reads only, through useServices(): the database shows each login only the rows the LOG
// READ RULE allows. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import type { Currency } from "@fasolya/services/bills";
import type { LogPage, LogPeriod, LogPerson, LogSort } from "@fasolya/services/logs";
import type { Sort } from "@fasolya/ui/components/Table";
import { joinPage, keepJoined, readKeeping } from "@fasolya/ui/table-pages";
import { useOnReturn } from "../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["INVALID_VALUE", "NO_PERMISSION", "NOT_FOUND", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

export function useLogs(t: T) {
  const { db } = useServices();
  const [period, setPeriod] = useState<LogPeriod>("today");
  const [who, setWho] = useState<number | null>(null);
  const [sort, setSort] = useState<Sort>({ by: "when", descending: true });   // newest first, its arrow from the first load
  const [page, setPage] = useState<LogPage | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const asked = useRef(0);
  const moreSeq = useRef(0);
  const [people, setPeople] = useState<LogPerson[]>([]);
  const [currencies, setCurrencies] = useState<Currency[]>([]);
  const [picked, setPicked] = useState<number | null>(null);

  const ask = useCallback((offset: number) => withTimeout(db.logs.page({ period, who, sort: sort.by as LogSort, descending: sort.descending, offset })),
    [db, period, who, sort]);
  // a new period, person or sort starts again from the top
  const load = useCallback(async () => {
    const n = ++asked.current;
    moreSeq.current++;
    setLoadError(null); setMoreError(null); setLoadingMore(false); setPage(null); setPicked(null);
    try { const p = await ask(0); if (n === asked.current) setPage(p); }
    catch (e) { if (n === asked.current) setLoadError(errorKey(errorCode(e))); }
  }, [ask]);
  useEffect(() => { void load(); }, [load]);
  // read again quietly (on-return.ts), keeping the rows and the place on screen; a failed quiet read keeps them too
  const refresh = useCallback(async () => {
    if (!page) { if (loadError) void load(); return; }
    const n = ++asked.current;
    const had = page.rows.length;
    try { const p = await readKeeping(ask, had); if (n === asked.current) setPage((prev) => keepJoined(p, prev?.rows ?? [], had)); }
    catch { /* what is shown stays; the next look or tap reads again */ }
  }, [page, loadError, load, ask]);
  const more = useCallback(async () => {
    if (!page || loadingMore || page.rows.length >= page.total) return;
    const n = asked.current;
    const m = ++moreSeq.current;
    setLoadingMore(true); setMoreError(null);
    try {
      const next = await ask(page.rows.length);
      if (n !== asked.current) return;
      setPage((p) => p && joinPage(p.rows, next));
    } catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { if (m === moreSeq.current) setLoadingMore(false); }
  }, [page, loadingMore, ask]);
  // the names for the person chip and the currencies for amounts; a login that may not read them still sees the history
  const loadMeta = useCallback(() => {
    void withTimeout(db.logs.people()).then(setPeople, () => undefined);
    void withTimeout(db.customers.currencies(true)).then(setCurrencies, () => undefined);
  }, [db]);
  useEffect(() => { loadMeta(); }, [loadMeta]);

  const rows = useMemo(() => page?.rows ?? [], [page]);
  const current = rows.find((r) => r.id === picked) ?? rows[0] ?? null;
  const base = currencies.find((c) => c.isBase) ?? null;

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void refresh(); if (people.length === 0 || currencies.length === 0) loadMeta(); });
  return {
    period, setPeriod, who, setWho, people, currencies, base,
    rows, loading: page === null && loadError === null, loadError, retry: () => { void load(); if (people.length === 0 || currencies.length === 0) loadMeta(); },
    sort, setSort, paging: { loaded: rows.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    picked, pick: (id: number | null) => setPicked(id), current,
  };
}
export type LogsState = ReturnType<typeof useLogs>;

// apps/staff/app/(shared)/insights/insights.logic.ts — the Insights page's state (0355, ADVANCED REPORTS RULE): the tab
// picked (Forecast, Shopping list, Suppliers, Waste, Profit, Busy hours), the period of the three tabs that have one, the suppliers'
// filter, and each tab's table loaded 50 at a time and sorted by the column tapped (the database sorts, counts and pages:
// TABLE READ RULE). Reads only, through useServices(). No JSX.
"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import { periodStart, type Period } from "@fasolya/services/period";
import type { BusyHours, ForecastPage, Language, ProfitPage, ShoppingList, SupplierFilter, SupplierPage, WastePage } from "@fasolya/services/insights";
import type { Sort } from "@fasolya/ui/components/Table";
import { joinPage, keepJoined, readKeeping } from "@fasolya/ui/table-pages";
import { insightsHelp } from "./insights.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["INVALID_VALUE", "NOT_FOUND", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type Tab = "forecast" | "shopping" | "suppliers" | "waste" | "profit" | "busy";
export const TABS: Tab[] = ["forecast", "shopping", "suppliers", "waste", "profit", "busy"];
/** The tabs that are not a table: the shopping list (grouped by supplier) and the busy-hours grid. */
export const isTable = (t: Tab): t is TableTab => t !== "busy" && t !== "shopping";
/** The tabs that count a period; the forecast and the suppliers look at what the database holds now. */
export const hasPeriod = (t: Tab) => t === "waste" || t === "profit" || t === "busy";
/** Each table's first order, its arrow shown from the first load: what needs the owner's eye first. */
const FIRST: Record<TableTab, Sort> = {
  forecast: { by: "buy_week", descending: true }, suppliers: { by: "saving_month", descending: true },
  waste: { by: "cost", descending: true }, profit: { by: "profit", descending: true },
};
const TAB_KEY = "insights:tab";
const readTab = (): Tab => { try { const v = localStorage.getItem(TAB_KEY); return TABS.includes(v as Tab) ? (v as Tab) : "forecast"; } catch { return "forecast"; } };

type Pages = { forecast: ForecastPage; suppliers: SupplierPage; waste: WastePage; profit: ProfitPage };
type TableTab = keyof Pages;

export function useInsights(t: T, language: Language) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(insightsHelp);
  const { db } = useServices();
  const [tab, setTabState] = useState<Tab>("forecast");
  useEffect(() => { setTabState(readTab()); }, []);
  const setTab = useCallback((x: Tab) => { setTabState(x); try { localStorage.setItem(TAB_KEY, x); } catch { /* a private window keeps it for now only */ } }, []);
  const [period, setPeriod] = useState<Period>("month");
  const [filter, setFilter] = useState<SupplierFilter>("all");
  const [sorts, setSorts] = useState<Record<TableTab, Sort>>(FIRST);
  const [currency, setCurrency] = useState<string | null>(null);
  // the page loaded, with the tab it belongs to: for one moment after a tap the old tab's rows are still here, never shown
  const [held, setPage] = useState<{ tab: Tab; p: Pages[TableTab] } | null>(null);
  const page = held && held.tab === tab ? held.p : null;
  const [busy, setBusy] = useState<BusyHours | null>(null);
  const [days, setDays] = useState<7 | 30>(7);
  const [shopping, setShopping] = useState<ShoppingList | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const asked = useRef(0);
  const moreSeq = useRef(0);
  const loadedTab = useRef<Tab | null>(null);

  const loadCurrency = useCallback(() => {
    void withTimeout(db.insights.baseCurrency()).then(setCurrency, () => undefined);
  }, [db]);
  useEffect(() => { loadCurrency(); }, [loadCurrency]);

  const sort = isTable(tab) ? sorts[tab] : null;
  const ask = useCallback((offset: number): Promise<Pages[TableTab]> => {
    const from = periodStart(period);
    const q = { descending: sort?.descending ?? true, language, offset };
    if (tab === "forecast") return withTimeout(db.insights.forecast({ ...q, sort: sorts.forecast.by as never }));
    if (tab === "suppliers") return withTimeout(db.insights.suppliers(filter, { ...q, sort: sorts.suppliers.by as never }));
    if (tab === "waste") return withTimeout(db.insights.waste(from, { ...q, sort: sorts.waste.by as never }));
    return withTimeout(db.insights.profit(from, { ...q, sort: sorts.profit.by as never }));
  }, [db, tab, period, filter, sorts, sort?.descending, language]);

  // only the newest question may answer: a slow Waste, tapped just before Profit, never shows under Profit
  // quiet: read again with the rows kept on screen until the new ones come (on-return.ts); a failed quiet read keeps them
  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    if (!quiet) { moreSeq.current++; setLoadError(null); setMoreError(null); setLoadingMore(false); setPage(null); setBusy(null); setShopping(null); loadedTab.current = null; }
    const had = page?.rows.length ?? 0;
    try {
      if (tab === "busy") {
        const b = await withTimeout(db.insights.busyHours(periodStart(period)));
        if (n === asked.current) { loadedTab.current = tab; setBusy(b); setLoadError(null); }
        return;
      }
      if (tab === "shopping") {
        const l = await withTimeout(db.insights.shoppingList(days));
        if (n === asked.current) { loadedTab.current = tab; setShopping(l); setLoadError(null); }
        return;
      }
      // as many rows as the screen held, read again in place, each row once (readKeeping); the first read starts at 0
      const p = quiet ? await readKeeping(ask, had) : await ask(0);
      if (n === asked.current) {
        loadedTab.current = tab;
        setPage((h) => ({ tab, p: quiet && h?.tab === tab ? keepJoined<{ id: number }, typeof p>(p, h.p.rows, had) : p }));
        setLoadError(null);
      }
    } catch (e) { if (n === asked.current && (!quiet || loadedTab.current !== tab)) setLoadError(errorKey(errorCode(e))); }
  }, [db, tab, period, days, ask, page?.rows.length]);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- a new tab, period, filter or sort starts again from the top
  useEffect(() => { void load(); }, [ask, tab, days]);

  const more = useCallback(async () => {
    if (!page || loadingMore || page.rows.length >= page.total) return;
    const n = asked.current;
    const m = ++moreSeq.current;
    setLoadingMore(true); setMoreError(null);
    try {
      const next = await ask(page.rows.length);
      // a row that moved between two page reads shows once (joinPage)
      if (n === asked.current) setPage((h) => (h && h.tab === tab ? { tab, p: joinPage<{ id: number }, typeof h.p>(h.p.rows, next) } : h));
    } catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { if (m === moreSeq.current) setLoadingMore(false); }
  }, [page, loadingMore, ask, tab]);

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void load(true); if (currency === null) loadCurrency(); });
  const setSort = useCallback((s: Sort) => { if (isTable(tab)) setSorts((x) => ({ ...x, [tab]: s })); }, [tab]);
  return {
    tab, setTab, period, setPeriod, filter, setFilter, days, setDays, currency, sort, setSort,
    // each tab reads only its own page: the one loaded belongs to the tab on screen (a new tab clears it first)
    forecast: tab === "forecast" ? (page as ForecastPage | null) : null,
    suppliers: tab === "suppliers" ? (page as SupplierPage | null) : null,
    waste: tab === "waste" ? (page as WastePage | null) : null,
    profit: tab === "profit" ? (page as ProfitPage | null) : null,
    busy, shopping: tab === "shopping" ? shopping : null,
    loading: loadError === null && (tab === "busy" ? busy === null : tab === "shopping" ? shopping === null : page === null), loadError, retry: () => { void load(); if (currency === null) loadCurrency(); },
    paging: { loaded: page?.rows.length ?? 0, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
  };
}
export type InsightsState = ReturnType<typeof useInsights>;

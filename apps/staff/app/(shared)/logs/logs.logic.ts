// apps/staff/app/(shared)/logs/logs.logic.ts — the Activity log's state: the period (today, 7 days, 30 days, all), the
// person and the kind of record filtered on, the changes loaded a page of 60 at a time (Load older), and the one picked.
// Reads only, through useServices(): the database shows each login only the rows the LOG READ RULE allows. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { Currency } from "@fasolya/services/bills";
import type { LogEntry, LogPerson } from "@fasolya/services/logs";
import { useStored } from "@fasolya/ui/stored";
import { periodStart, type Period } from "./logs.period.ts";

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

const PAGE = 60;
export type { Period };

export function useLogs() {
  const { db } = useServices();
  const [period, setPeriod] = useState<Period>("today");
  const [who, setWho] = useState<number | "system" | null>(null);
  const [table, setTable] = useState<string | null>(null);
  const [rows, setRows] = useState<LogEntry[] | null>(null);
  const [more, setMore] = useState(false);
  const [loadingMore, setLoadingMore] = useState(false);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [people, setPeople] = useState<LogPerson[]>([]);
  const [currencies, setCurrencies] = useState<Currency[]>([]);
  const [picked, setPicked] = useState<number | null>(null);
  const [, setDetailPart] = useStored("fasolya:panel:logs/detail", "open");

  const query = useCallback((before: number | null) => ({ from: periodStart(period), who, table, before, limit: PAGE }), [period, who, table]);
  const load = useCallback(async () => {
    setLoadError(null); setRows(null); setPicked(null);
    try { const r = await withTimeout(db.logs.list(query(null))); setRows(r); setMore(r.length === PAGE); }
    catch (e) { setLoadError(errorKey(errorCode(e))); }
  }, [db, query]);
  useEffect(() => { void load(); }, [load]);
  // the names for the filter and the currencies for amounts; a login that may not read them still sees the history
  useEffect(() => {
    void withTimeout(db.logs.people()).then(setPeople).catch(() => setPeople([]));
    void withTimeout(db.customers.currencies()).then(setCurrencies).catch(() => setCurrencies([]));
  }, [db]);

  const loadOlder = useCallback(async () => {
    if (!rows?.length) return;
    setLoadingMore(true);
    try { const r = await withTimeout(db.logs.list(query(rows[rows.length - 1].id))); setRows([...rows, ...r]); setMore(r.length === PAGE); }
    catch (e) { setLoadError(errorKey(errorCode(e))); }
    finally { setLoadingMore(false); }
  }, [db, rows, query]);

  const tables = useMemo(() => [...new Set((rows ?? []).map((r) => r.table))].sort(), [rows]);
  const current = rows?.find((r) => r.id === picked) ?? null;
  const base = currencies.find((c) => c.isBase) ?? null;

  return {
    period, setPeriod, who, setWho, table, setTable, tables, people, currencies, base,
    rows, loading: rows === null && loadError === null, loadError, retry: () => void load(), more, loadingMore, loadOlder,
    picked, pick: (id: number) => { setPicked(id); setDetailPart("open"); }, close: () => setPicked(null), current,
  };
}
export type LogsState = ReturnType<typeof useLogs>;

// apps/staff/app/(restaurant)/dashboard/dashboard.logic.ts — the Dashboard's state: today's summary, one card per area,
// each loaded on its own through the existing services (sales, what is owed, tables, kitchen, app orders, latest changes), so a
// card this login may not read shows why and never stops the others. Tables, kitchen and app orders stay live (Realtime). Reads only. No JSX.
"use client";
import { businessZone, startOfDay } from "@fasolya/services/zone";
import { useCallback, useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import type { FloorData, KitchenLine } from "@fasolya/services/bills";
import type { WaitingOrders } from "@fasolya/services/online-orders";
import type { Owed, ReportsData } from "@fasolya/services/reports";
import type { LogEntry } from "@fasolya/services/logs";
import { useOnReturn } from "../../on-return.ts";

/** A card's data: loading (undefined), loaded, or the reason it could not be (error.<CODE>). */
export type Part<T> = { data?: T; error?: string };
const KNOWN = ["NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "EMERGENCY_CLOSED",
  // the online orders card on the shop PC, when it cannot reach the cloud (shop-pc/server/src/cloud/cloud.ts)
  "CLOUD_NOT_PAIRED", "CLOUD_LOGIN_REFUSED", "CLOUD_UNREACHABLE", "SERVER_REPLACED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

/** How many latest changes: the twenty newest fill the rest of the screen and scroll inside. One number for the first load
 *  and the refresh every minute (2026-12-07: the refresh asked for 4, so the card shrank from 20 to 4 after a minute). */
export const LATEST = 20;
/** Midnight today, in the business's own day (its time zone). */
const today = () => startOfDay(new Date(), businessZone());

export function useDashboard() {
  const { db } = useServices();
  const router = useRouter();
  const [sales, setSales] = useState<Part<ReportsData>>({});
  const [owed, setOwed] = useState<Part<Owed>>({});
  const [floor, setFloor] = useState<Part<FloorData>>({});
  const [kitchen, setKitchen] = useState<Part<KitchenLine[]>>({});
  const [orders, setOrders] = useState<Part<WaitingOrders>>({});
  const [latest, setLatest] = useState<Part<LogEntry[]>>({});
  const [now, setNow] = useState(() => Date.now());

  // each card on its own: one that fails keeps its reason, the rest still show
  const part = useCallback(<T,>(load: () => Promise<T>, set: (p: Part<T>) => void, quiet = false) => {
    if (!quiet) set({});
    // a quiet read that fails keeps the card as it was (the next look reads again): a PC restarting for a moment never
    // turns every card into an error
    void withTimeout(load()).then((data) => set({ data })).catch((e) => { if (!quiet) set({ error: errorKey(errorCode(e)) }); });
  }, []);
  const loadLive = useCallback((quiet = false) => {
    part(() => db.bills.floor(), setFloor, quiet);
    part(() => db.bills.kitchen(), setKitchen, quiet);
    part(() => db.onlineOrders.listWaiting(), setOrders, quiet);
  }, [db, part]);
  const loadAll = useCallback(() => {
    loadLive();
    part(() => db.reports.load(today()), setSales);
    part(() => db.reports.owed(), setOwed);
    part(() => db.logs.list({ from: today(), who: null, table: null, before: null, limit: LATEST }), setLatest);
  }, [db, part, loadLive]);
  useEffect(() => { loadAll(); }, [loadAll]);
  useEffect(() => db.bills.watch(() => loadLive(true)), [db, loadLive]);
  useEffect(() => db.onlineOrders.watch(() => part(() => db.onlineOrders.listWaiting(), setOrders, true)), [db, part]);
  useEffect(() => { const h = setInterval(() => setNow(Date.now()), 30_000); return () => clearInterval(h); }, []);
  // sales, what is owed and the latest changes have no live updates: they refresh by themselves every minute, quietly (the
  // design has no Refresh button)
  const loadSlow = useCallback(() => {
    part(() => db.reports.load(today()), setSales, true);
    part(() => db.reports.owed(), setOwed, true);
    part(() => db.logs.list({ from: today(), who: null, table: null, before: null, limit: LATEST }), setLatest, true);
  }, [db, part]);
  useEffect(() => { const h = setInterval(loadSlow, 60_000); return () => clearInterval(h); }, [loadSlow]);

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { loadLive(true); loadSlow(); });
  // one read for both cards: a part this login may not see (null) says so on its own card, and the other still shows
  const owedPart = <K extends "suppliers" | "customers">(k: K): Part<{ base: Owed["base"]; x: NonNullable<Owed[K]> }> => {
    if (!owed.data) return { error: owed.error };
    const x = owed.data[k];
    return x ? { data: { base: owed.data.base, x: x as NonNullable<Owed[K]> } } : { error: errorKey("NO_PERMISSION") };
  };
  return { sales, suppliers: owedPart("suppliers"), customers: owedPart("customers"), floor, kitchen, orders, latest, now, go: (href: string) => router.push(href) };
}
export type DashboardState = ReturnType<typeof useDashboard>;

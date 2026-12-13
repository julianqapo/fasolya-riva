// apps/staff/app/(restaurant)/kitchen/kitchen.logic.ts — the Kitchen page's state and actions: every dish still to cook,
// grouped by bill (one ticket per table or takeaway order, oldest first), live; which tickets are shown (all, tables,
// takeaway); which menu sections this screen shows (owner, 2026-12-13: the bar sees only the bar's dishes; the sections are
// the ones the owner made on the Menu page, chosen on each device and remembered there); marking one dish or a whole ticket
// ready (set_line_done). Data only through useServices(). No JSX.
"use client";
import { isTakeaway } from "@fasolya/services/bills";
import { useCallback, useEffect, useMemo, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { KitchenLine } from "@fasolya/services/bills";
import type { MenuSection } from "@fasolya/services/menu";
import { sectionChoice } from "./kitchen.choice.ts";
import { useStored } from "@fasolya/ui/stored";
import { useToast } from "@fasolya/ui/components/Toast";
import { kitchenHelp } from "./kitchen.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["BILL_CLOSED", "NOT_FOUND", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type Filter = "all" | "tables" | "takeaway";
/** One ticket: a bill's dishes still to cook, and when its oldest one came in. */
export type Ticket = { idBill: number; placeNumber: number | null; takeaway: boolean; since: Date; lines: KitchenLine[] };

/** After this many minutes a ticket is late and turns orange. */
export const LATE_MINUTES = 15;

export function useKitchen(t: T) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(kitchenHelp);
  const { db } = useServices();
  const toast = useToast();
  const [lines, setLines] = useState<KitchenLine[] | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [filter, setFilter] = useState<Filter>("all");
  const [doing, setDoing] = useState<Set<number>>(new Set());   // the dishes being marked now: one tap = one request
  const [now, setNow] = useState(() => Date.now());
  // the business's menu sections, and the ones this screen shows ("" = all), remembered on this device
  const [sections, setSections] = useState<MenuSection[]>([]);
  const [shownText, setShown] = useStored("fasolya:kitchen-sections", "");
  const shown = useMemo(() => new Set(shownText.split(",").filter(Boolean).map(Number)), [shownText]);
  // a section removed since it was chosen no longer hides everything: only sections that still exist count
  const picked = useMemo(() => new Set([...shown].filter((id) => sections.some((x) => x.id === id))), [shown, sections]);

  const load = useCallback(async (quiet = false) => {
    if (!quiet) { setLoadError(null); setLines(null); }
    try { setLines(await withTimeout(db.bills.kitchen())); setLoadError(null); }
    catch (e) { if (!quiet) setLoadError(errorKey(errorCode(e))); }
  }, [db]);
  useEffect(() => { void load(); }, [load]);
  useEffect(() => { void withTimeout(db.menu.sections()).then((r) => setSections(r.sections), () => setSections([])); }, [db]);
  useEffect(() => db.bills.watch(() => { void load(true); }), [db, load]);
  useEffect(() => { const h = setInterval(() => setNow(Date.now()), 30_000); return () => clearInterval(h); }, []);

  const all = useMemo((): Ticket[] => {
    const by = new Map<number, Ticket>();
    for (const l of (lines ?? []).filter((x) => picked.size === 0 || (x.idMenu !== null && picked.has(x.idMenu)))) {
      const tk = by.get(l.idBill) ?? { idBill: l.idBill, placeNumber: l.placeNumber, takeaway: isTakeaway(l), since: l.createdAt, lines: [] };
      tk.lines.push(l);
      if (l.createdAt < tk.since) tk.since = l.createdAt;
      by.set(l.idBill, tk);
    }
    return [...by.values()].sort((a, b) => a.since.getTime() - b.since.getTime());
  }, [lines, picked]);
  const tickets = useMemo(() => all.filter((x) => filter === "all" || (filter === "takeaway") === x.takeaway), [all, filter]);
  const counts = useMemo(() => ({ all: all.length, tables: all.filter((x) => !x.takeaway).length, takeaway: all.filter((x) => x.takeaway).length }), [all]);
  const minutes = (d: Date) => Math.max(0, Math.floor((now - d.getTime()) / 60_000));

  // marks dishes ready; each one is its own request (set_line_done), and one that fails stays on the ticket
  const done = useCallback(async (ids: number[]) => {
    const todo = ids.filter((id) => !doing.has(id));
    if (!todo.length) return;
    setDoing((d) => new Set([...d, ...todo]));
    const results = await Promise.allSettled(todo.map((id) => withTimeout(db.bills.setDone(id, true))));
    const failed = results.find((r): r is PromiseRejectedResult => r.status === "rejected");
    setDoing((d) => { const n = new Set(d); todo.forEach((id) => n.delete(id)); return n; });
    if (failed) toast(t(errorKey(errorCode(failed.reason))), "danger");
    else toast(t("toast.ready", { n: todo.length }));
    await load(true);
  }, [db, doing, toast, t, load]);

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void load(true); });
  return {
    loading: lines === null && loadError === null, loadError, retry: () => void load(),
    tickets, counts, filter, setFilter, minutes, done, doing,
    sections, picked,
    /** One choice, like tabs (owner, 2026-12-13): a section shows only that section; All sections (null) shows every one.
     *  (Replaced: each tap added or removed a section, so Drinks then Kitchen meant both, which is every section: All.) */
    pickSection: (id: number | null) => setShown(sectionChoice(id)),
  };
}
export type KitchenState = ReturnType<typeof useKitchen>;


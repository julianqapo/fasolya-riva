// apps/staff/app/(restaurant)/kitchen/kitchen.logic.ts — the Kitchen page's state and actions: every dish still to cook,
// grouped by bill (one ticket per table or takeaway order, oldest first), live; which tickets are shown (all, tables,
// takeaway); which menu sections this screen shows (owner, 2026-12-13: the bar sees only the bar's dishes; the sections are
// the ones the owner made on the Menu page, chosen on each device and remembered there); marking one dish or a whole ticket
// ready (set_line_done); the new-order alert, a soft flash and a chime (kitchen.alert.ts). Data only through useServices(). No JSX.
"use client";
import { isTakeaway } from "@fasolya/services/bills";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import type { KitchenLine } from "@fasolya/services/bills";
import type { MenuSection } from "@fasolya/services/menu";
import { shownSections, tapSection } from "./kitchen.choice.ts";
import { chime, newDishes, readAlert, soundReady, unlockSound, type AlertSettings } from "./kitchen.alert.ts";
import { useStored } from "@fasolya/ui/stored";
import { useToast } from "@fasolya/ui/components/Toast";
import { kitchenHelp } from "./kitchen.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["BILL_CLOSED", "NOT_FOUND", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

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
  const doingRef = useRef<Set<number>>(new Set());
  const asked = useRef(0);
  const hasLines = useRef(false);
  const [now, setNow] = useState(() => Date.now());
  // the business's menu sections, and the ones this screen shows, remembered on this device (kitchen.choice.ts)
  const [sections, setSections] = useState<MenuSection[]>([]);
  const [sectionsError, setSectionsError] = useState<string | null>(null);
  const sectionsAsked = useRef(0);
  const sectionsLoaded = useRef(false);
  const [shownText, setShown] = useStored("fasolya:kitchen-sections", "");
  const savedIds = useMemo(() => (shownText === "" || shownText === "-" ? [] : shownText.split(",").map(Number).filter((id) => Number.isInteger(id) && id > 0)), [shownText]);
  const ids = useMemo(() => sections.map((x) => x.id), [sections]);
  // while sections are still loading or failed to load, honor any explicit saved filter instead of dumping every section
  const picked = useMemo(() => (sections.length > 0 ? shownSections(shownText, ids) : new Set(savedIds)), [sections.length, shownText, ids, savedIds]);
  const allShown = sections.length > 0 ? picked.size === ids.length : shownText === "";
  const noSection = sections.length > 0 ? picked.size === 0 : shownText === "-";

  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    if (!quiet) { setLoadError(null); setLines(null); hasLines.current = false; }
    try {
      const next = await withTimeout(db.bills.kitchen());
      if (n !== asked.current) return;
      hasLines.current = true; setLines(next); setLoadError(null);
    } catch (e) {
      if (n === asked.current && (!quiet || !hasLines.current)) setLoadError(errorKey(errorCode(e)));
    }
  }, [db]);
  const loadSections = useCallback((quiet = false) => {
    const n = ++sectionsAsked.current;
    if (!quiet) setSectionsError(null);
    void withTimeout(db.menu.sections()).then(
      (r) => { if (n === sectionsAsked.current) { sectionsLoaded.current = true; setSections(r.sections); setSectionsError(null); } },
      (e) => { if (n === sectionsAsked.current && (!quiet || !sectionsLoaded.current)) setSectionsError(errorKey(errorCode(e))); },
    );
  }, [db]);
  useEffect(() => { void load(); }, [load]);
  useEffect(() => { loadSections(); }, [loadSections]);
  useEffect(() => db.bills.watch(() => { void load(true); if (!sectionsLoaded.current) loadSections(true); }), [db, load, loadSections]);
  useEffect(() => { const h = setInterval(() => setNow(Date.now()), 30_000); return () => clearInterval(h); }, []);

  const all = useMemo((): Ticket[] => {
    const by = new Map<number, Ticket>();
    for (const l of (lines ?? []).filter((x) => allShown || (x.idMenu !== null && picked.has(x.idMenu)))) {
      const tk = by.get(l.idBill) ?? { idBill: l.idBill, placeNumber: l.placeNumber, takeaway: isTakeaway(l), since: l.createdAt, lines: [] };
      tk.lines.push(l);
      if (l.createdAt < tk.since) tk.since = l.createdAt;
      by.set(l.idBill, tk);
    }
    return [...by.values()].sort((a, b) => a.since.getTime() - b.since.getTime());
  }, [lines, picked, allShown]);
  const tickets = useMemo(() => all.filter((x) => filter === "all" || (filter === "takeaway") === x.takeaway), [all, filter]);
  const counts = useMemo(() => ({ all: all.length, tables: all.filter((x) => !x.takeaway).length, takeaway: all.filter((x) => x.takeaway).length }), [all]);
  const minutes = (d: Date) => Math.max(0, Math.floor((now - d.getTime()) / 60_000));

  // marks dishes ready; each one is its own request (set_line_done), and one that fails stays on the ticket
  const done = useCallback(async (ids: number[]) => {
    const todo = ids.filter((id) => !doingRef.current.has(id));
    if (!todo.length) return;
    todo.forEach((id) => doingRef.current.add(id));
    setDoing(new Set(doingRef.current));
    const results = await Promise.allSettled(todo.map((id) => withTimeout(db.bills.setDone(id, true))));
    const failed = results.find((r): r is PromiseRejectedResult => r.status === "rejected");
    todo.forEach((id) => doingRef.current.delete(id));
    setDoing(new Set(doingRef.current));
    if (failed) toast(t(errorKey(errorCode(failed.reason))), "danger");
    else toast(t("toast.ready", { n: todo.length }));
    await load(true);
  }, [db, toast, t, load]);

  // ---- the new-order alert (kitchen.alert.ts): what this device chose, the flash on screen now, and whether the browser
  // still needs a tap before it plays sound ----
  const [alertText, setAlertText] = useStored("fasolya:kitchen-alert", "");
  const alert = useMemo(() => readAlert(alertText), [alertText]);
  const [flashing, setFlashing] = useState(0);            // > 0 while the screen flashes; a new number restarts the flash
  const flashTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const [soundBlocked, setSoundBlocked] = useState(false);
  const [alertWindow, setAlertWindow] = useState<DOMRect | null | false>(false);
  const seen = useRef<Set<number> | null>(null);

  const ring = useCallback((a: AlertSettings) => {
    if (a.flash) {
      setFlashing((n) => n + 1);
      if (flashTimer.current) clearTimeout(flashTimer.current);
      flashTimer.current = setTimeout(() => setFlashing(0), a.seconds * 1000);
    }
    if (a.sound && !chime()) setSoundBlocked(true);
  }, []);
  useEffect(() => () => { if (flashTimer.current) clearTimeout(flashTimer.current); }, []);
  // a dish never seen before, of a section this screen shows: the alert. The first read of the page only learns the list.
  useEffect(() => {
    if (lines === null) return;
    const fresh = new Set(newDishes(seen.current, lines.map((l) => l.id)));
    seen.current = new Set([...(seen.current ?? []), ...lines.map((l) => l.id)]);
    if (lines.some((l) => fresh.has(l.id) && (allShown || (l.idMenu !== null && picked.has(l.idMenu))))) ring(alert);
  }, [lines]); // eslint-disable-line react-hooks/exhaustive-deps -- only a new list rings, never a changed choice
  // until the browser allows sound, the page says so; any tap on the page allows it (unlockSound)
  useEffect(() => {
    if (!alert.sound) { setSoundBlocked(false); return; }
    setSoundBlocked(!soundReady());
    const tap = () => { void unlockSound().then((ok) => { if (ok) setSoundBlocked(false); }); };
    window.addEventListener("pointerdown", tap);
    return () => window.removeEventListener("pointerdown", tap);
  }, [alert.sound]);
  const setAlert = (change: Partial<AlertSettings>) => setAlertText(JSON.stringify({ ...alert, ...change }));

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void load(true); loadSections(true); });
  return {
    loading: lines === null && loadError === null, loadError, retry: () => { void load(); loadSections(); },
    tickets, counts, filter, setFilter, minutes, done, doing,
    sections, sectionsError, retrySections: () => loadSections(false), picked, allShown, noSection,
    /** A section turned on or off on this screen, or All (null): every one on, or off when all are on (kitchen.choice.ts). */
    pickSection: (id: number | null) => setShown(tapSection(shownText, ids, id)),
    alert, flashing, soundBlocked, alertWindow,
    openAlert: (from: DOMRect | null) => setAlertWindow(from),
    closeAlert: () => setAlertWindow(false),
    setAlert,
    /** Plays the alert now, from the window (a tap: the browser allows the sound). */
    tryAlert: async () => { if (alert.sound) await unlockSound(); ring(alert); },
    /** "Turn on sound": the tap the browser waits for. */
    turnOnSound: async () => { if (await unlockSound()) setSoundBlocked(false); },
  };
}
export type KitchenState = ReturnType<typeof useKitchen>;


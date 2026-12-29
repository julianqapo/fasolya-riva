// apps/staff/app/(restaurant)/bookings/bookings.logic.ts — the Bookings page's state and actions, as designed in
// parked/apple-design/studio.html: a day's bookings (today, tomorrow, later) as a table sorted by the column tapped, the
// earliest first at the start (the database does it: list_bookings, TABLE READ RULE), the booking picked (the first until
// one is tapped), and the windows (ADD AND CHANGE IN A WINDOW): a booking (new or edit), its deposit, they arrived (the
// table), cancel (cancelled or no-show). Data only through useServices(); every add carries a request key. No JSX.
"use client";
import { businessZone, dateField, fromFields, timeField, zonedParts, zonedTime } from "@fasolya/services/zone";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import type { Currency, PaymentMethod, Place } from "@fasolya/services/bills";
import type { Booking, BookingDay, BookingPage, BookingSort } from "@fasolya/services/bookings";
import type { Sort } from "@fasolya/ui/components/Table";
import { checkAmount, latinDigits } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";
import { RequestKeys } from "@fasolya/services/request-key";
import { joinPage, keepJoined } from "@fasolya/ui/table-pages";
import { bookingsHelp } from "./bookings.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["AMOUNT_DECIMALS", "NUMBER_TOO_BIG", "REQUEST_KEY_REUSED", "SAVED_WITH_EARLIER", "INVALID_VALUE", "NOT_FOUND", "BOOKING_OVERLAP", "BOOKING_NOT_PENDING", "BOOKING_BILL_OPEN", "PLACE_UNAVAILABLE", "PLACE_TAKEN",
  "NEGATIVE_VALUE", "BILL_CLOSED", "BILL_CHANGED", "RATE_MISSING", "CHANGE_NEEDS_CASH", "TIME_REQUIRED", "WHO_REQUIRED", "PEOPLE_REQUIRED", "AMOUNT_REQUIRED", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE",
  "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

type Win = { kind: "booking"; booking: Booking | null } | { kind: "deposit"; booking: Booking } | { kind: "arrived"; booking: Booking }
  | { kind: "cancel"; booking: Booking };
// the date and time fields read and write in the business's own time zone (zone.ts): a booking for 21:00 is 21:00 there
const dateText = (d: Date) => dateField(d, businessZone());
const timeText = (d: Date) => timeField(d, businessZone());
/** A new booking's suggested time: the next whole hour, today or tomorrow, on the business's clock. */
function nextHour(tomorrow: boolean) {
  const tz = businessZone(), p = zonedParts(new Date(), tz);
  return zonedTime(p.y, p.m, p.d + (tomorrow ? 1 : 0), p.h + 1, 0, tz);
}

export function useBookings(t: T) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(bookingsHelp);
  const { db } = useServices();
  const toast = useToast();
  const [day, setDay] = useState<BookingDay>("today");
  const [page, setPage] = useState<BookingPage | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [sort, setSort] = useState<Sort>({ by: "when", descending: false });   // the earliest first, its arrow from the first load
  const asked = useRef(0);
  const moreSeq = useRef(0);
  const hasPage = useRef(false);
  const [setup, setSetup] = useState<{ places: Place[]; base: Currency } | null>(null);
  const [setupError, setSetupError] = useState<string | null>(null);
  const setupAsked = useRef(0);
  const hasSetup = useRef(false);
  const [picked, setPicked] = useState<number | null>(null);
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const setBusyNow = useCallback((v: boolean) => { busyRef.current = v; setBusy(v); }, []);
  const [problem, setProblem] = useState<string | null>(null);
  const [form, setForm] = useState({ date: "", time: "", people: 2, morePeople: "", idPlace: null as number | null, name: "", phone: "", note: "",
    amount: "", method: "cash" as PaymentMethod, status: "cancelled" as "cancelled" | "no_show" });
  // REQUEST KEY RULE: one key per action on one thing (a new booking, a booking's deposit), kept in memory until that
  // action is saved, also when its window is closed and opened again; "Try again" reuses it. Why one per thing (2026-12-15): one
  // key for the whole page was cleared by any other save. Example: Sara's 20,000
  // deposit (reservation_transaction.amount) is saved, its reply lost; Ali is marked arrived, which cleared the key, and the
  // 20,000 saved again made reservation.paid 40,000
  // A key kept through a closed window may meet a new action with the same values: the save then says so (RequestKeys, 2026-12-15)
  const keys = useRef(new RequestKeys());
  const keyFor = (what: string) => keys.current.key(what);
  const [frozen, setFrozen] = useState(false);   // FREEZE RULE (owner, 2026-12-16): a failed save froze the fields; Try again sends the same request, Close cancels with a fresh key

  const ask = useCallback((offset: number) => withTimeout(db.bookings.page({ day, sort: sort.by as BookingSort, descending: sort.descending, offset })),
    [db, day, sort]);
  // the first 50, or (quiet, after a change) as many as the screen had
  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    if (!quiet) { moreSeq.current++; setLoadError(null); setMoreError(null); setLoadingMore(false); setPage(null); hasPage.current = false; }
    const had = page?.rows.length ?? 0;
    try {
      let p = await ask(0);
      const want = quiet ? Math.max(had, p.rows.length) : p.rows.length;
      while (p.rows.length < Math.min(want, p.total)) {
        const next = await ask(p.rows.length);
        if (next.rows.length === 0) break;
        p = joinPage(p.rows, next);
      }
      if (n === asked.current) { hasPage.current = true; setPage((prev) => (quiet ? keepJoined(p, prev?.rows ?? [], had) : p)); setLoadError(null); }
    } catch (e) { if (n === asked.current && (!quiet || !hasPage.current)) setLoadError(errorKey(errorCode(e))); }
  }, [ask, page?.rows.length]);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- a new day or sort starts again from the top
  useEffect(() => { void load(); setPicked(null); }, [ask]);
  const more = useCallback(async () => {
    if (!page || loadingMore || page.rows.length >= page.total) return;
    const n = asked.current;   // a filter, period or sort changed meanwhile: these 50 belong to the old list
    const m = ++moreSeq.current;
    setLoadingMore(true); setMoreError(null);
    try { const next = await ask(page.rows.length); if (n === asked.current) setPage((p) => p && joinPage(p.rows, next)); }
    catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { if (m === moreSeq.current) setLoadingMore(false); }
  }, [page, loadingMore, ask]);
  const loadSetup = useCallback((quiet = false) => {
    const n = ++setupAsked.current;
    if (!quiet) setSetupError(null);
    void withTimeout(db.bookings.setup()).then(
      (s) => { if (n === setupAsked.current) { hasSetup.current = true; setSetup(s); setSetupError(null); } },
      (e) => { if (n === setupAsked.current && (!quiet || !hasSetup.current)) setSetupError(errorKey(errorCode(e))); },
    );
  }, [db]);
  useEffect(() => { loadSetup(); }, [loadSetup]);

  const rows = useMemo(() => page?.rows ?? [], [page]);
  const current = rows.find((b) => b.id === picked) ?? rows[0] ?? null;

  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w);
    if (!setup) loadSetup();
    const b = w.booking;
    const when = b?.at ?? nextHour(day === "tomorrow");
    const people = b?.people ?? 2;
    setForm({ date: dateText(when), time: timeText(when), people: Math.min(people, 8), morePeople: people >= 8 ? String(people) : "",
      idPlace: b?.idPlace ?? null, name: b?.name ?? "", phone: b?.phone ?? "", note: w.kind === "cancel" ? "" : b?.note ?? "",
      amount: "", method: "cash", status: "cancelled" });
  }, [day, setup, loadSetup]);
  const close = useCallback(() => { if (busyRef.current) return; keys.current.cancel(); setFrozen(false); setWin(null); }, []);   // FREEZE RULE: Close cancels a frozen try, fresh key next time
  useEffect(() => { if (!win) keys.current.leave(); }, [win]);   // a key still kept now belongs to a try whose window was closed
  // `what`: the action's key name (keyFor), forgotten only when that action is saved or refused as REUSED; a save with no key
  // (a booking changed, arrived or cancelled) leaves every other action's key alone
  // `again`: the key was kept through a closed window, so the database counted this save as that earlier try: the window
  // stays open saying so (SAVED_WITH_EARLIER) and the next tap is a new action. Example: a second 20,000 deposit for Sara
  const run = useCallback(async (work: () => Promise<unknown>, message: string, what?: string) => {
    if (busyRef.current) return;
    setBusyNow(true); setProblem(null);
    const again = !!what && keys.current.left(what);
    try {
      await withTimeout(work());
      if (again) setProblem("SAVED_WITH_EARLIER"); else { toast(message); setWin(null); }
      if (what) keys.current.delete(what); setFrozen(keys.current.frozen()); await load(true);   // saved: the fields unlock
    }
    catch (e) {
      const c = errorCode(e); setProblem(c);
      // FREEZE RULE only when no answer came (failed, owner 2026-12-18): a refusal saved nothing, so the fields stay open
      if (c === "REQUEST_KEY_REUSED" && what) keys.current.delete(what); else if (what) keys.current.failed(what, c); setFrozen(keys.current.frozen());   // REQUEST KEY RULE: the first try was saved; the next tap gets a new key
      await load(true);   // a lost reply may have been saved, or the booking changed elsewhere: show the day as it is now
    }
    finally { setBusyNow(false); }
  }, [toast, load, setBusyNow]);

  const saveBooking = useCallback(async () => {
    if (win?.kind !== "booking") return;
    const at = fromFields(form.date, form.time, businessZone());
    if (!at) return setProblem("TIME_REQUIRED");
    if (!form.name.trim() && !form.phone.trim()) return setProblem("WHO_REQUIRED");
    const rawMore = latinDigits(form.morePeople).trim();
    const people = form.people >= 8 ? (/^\d+$/.test(rawMore) ? Number(rawMore) : NaN) : form.people;
    if (!Number.isInteger(people) || people < 1) return setProblem("PEOPLE_REQUIRED");
    if (people > 2_147_483_647) return setProblem("NUMBER_TOO_BIG");
    const input = { idPlace: form.idPlace, at, people, name: form.name, phone: form.phone, note: form.note };
    const b = win.booking;
    if (b) return run(() => db.bookings.update(b.id, input), t("toast.saved", { name: form.name || form.phone }));
    return run(async () => setPicked(await db.bookings.create(keyFor("booking"), input)), t("toast.added", { name: form.name || form.phone }), "booking");
  }, [win, form, run, db, t]);
  const saveDeposit = useCallback(async () => {
    if (win?.kind !== "deposit" || !setup) return;
    const r = checkAmount(form.amount);
    if (!r.ok) return setProblem(r.code === "EMPTY" || r.code === "INVALID" ? "AMOUNT_REQUIRED" : r.code);
    if (r.value <= 0) return setProblem("NEGATIVE_VALUE");
    const amount = r.value;
    const b = win.booking, what = `deposit:${b.id}`;
    await run(async () => {
      const idBill = await db.bookings.depositBill(b.id);
      await db.bills.pay(keyFor(what), idBill, { amount, idCurrency: setup.base.id, method: form.method, change: 0 });
    }, t("toast.deposit", { name: b.name || b.phone || "" }), what);
  }, [win, form, setup, run, db, t]);
  const saveArrived = useCallback(async () => {
    if (win?.kind !== "arrived") return;
    const b = win.booking;
    await run(() => db.bookings.arrived(b.id, form.idPlace), t("toast.arrived", { name: b.name || b.phone || "" }));
  }, [win, form.idPlace, run, db, t]);
  const saveCancel = useCallback(async () => {
    if (win?.kind !== "cancel") return;
    const b = win.booking;
    await run(() => db.bookings.cancel(b.id, form.status, form.note), t(form.status === "no_show" ? "toast.no_show" : "toast.cancelled", { name: b.name || b.phone || "" }));
  }, [win, form.status, form.note, run, db, t]);

  // a booking made or changed on another tablet shows at once (REALTIME RULE: booking); held in a ref so scrolling or
  // switching days never tears down and rejoins the channel
  const loadRef = useRef(load);
  loadRef.current = load;
  useEffect(() => db.bookings.watch(() => { void loadRef.current(true); }), [db]);
  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void load(true); loadSetup(true); });
  return {
    day, setDay, loading: page === null && loadError === null, loadError, retry: () => { void load(); if (!setup) loadSetup(); }, rows, current, picked, pick: setPicked,
    toCome: page?.toCome ?? 0, places: setup?.places ?? [], base: setup?.base ?? null, setupError, retrySetup: () => loadSetup(false),
    sort, setSort, paging: { loaded: rows.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    win, origin, open, close, busy, problem, frozen,
    form, setForm: <K extends keyof typeof form>(k: K, v: (typeof form)[K]) => { setForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    saveBooking, saveDeposit, saveArrived, saveCancel,
  };
}
export type BookingsState = ReturnType<typeof useBookings>;

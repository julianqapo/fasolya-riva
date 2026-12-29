// apps/customer/app/orders/history/history.logic.ts — History: every closed bill the customer was on, one list, newest first
// (owner, 2026-12-13; replaced: grouped by place), 20 a page, the next 20 when asked (list_my_visits). Filtered by All / Unpaid /
// Paid (unpaid: a debt put on THIS customer still owed; another guest's debt never counts) and by the days the bill closed. The
// chosen bill beside the list (its own screen on a phone) with the customer's own debt, its QR code (staff scan it to find the
// bill) and Order again. Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { errorCode } from "@fasolya/services/errors";
import type { Visit, VisitFilter } from "@fasolya/services/customer";
import { addPage, oneAtATime } from "./history.places.ts";
import { useWhenOnline } from "../../online.ts";
import { useOnReturn } from "../../on-return.ts";

const KNOWN = ["OFFLINE", "TIMEOUT", "LOGIN_AGAIN", "INVALID_VALUE", "NO_PERMISSION", "CUSTOMER_INACTIVE", "DAYS_ORDER"];
export const historyErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");
/** A visit is known by its place and its bill: bill numbers repeat across businesses. */
export const visitKey = (v: Visit) => `${v.place.id}:${v.idReservation}`;
const NONE: VisitFilter = { status: "all", from: null, to: null };

export function useHistory() {
  const { orders } = useCustomerServices();
  const router = useRouter();
  const [filter, setFilter] = useState<VisitFilter>(NONE);
  const [visits, setVisits] = useState<Visit[] | null>(null);
  const [hasMore, setHasMore] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // the next 20 did not come: said under the visits shown, with Try again, never silent (owner, 2026-12-07)
  const [moreError, setMoreError] = useState<string | null>(null);
  const [moreBusy, setMoreBusy] = useState(false);   // More shows it is loading
  const shown = useRef<Visit[]>([]);   // the visits shown, read by More without waiting for the next render
  const asked = useRef(0);   // only the newest list may answer: a slow Paid never fills Unpaid's list
  const moreSeq = useRef(0);   // loud reloads invalidate an in-flight More; quiet refreshes do not wedge moreBusy
  const [chosen, setChosen] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  // the windows: the bill's QR code, and the days (typed there before Show)
  const [win, setWin] = useState<"qr" | "days" | null>(null);
  const [days, setDays] = useState({ from: "", to: "" });
  const [daysProblem, setDaysProblem] = useState<string | null>(null);

  const first = useCallback(async () => {
    const n = ++asked.current;
    moreSeq.current++;
    shown.current = []; setVisits(null); setError(null); setMoreError(null); setMoreBusy(false); setHasMore(false);   // a new filter: its placeholders, never the old rows
    try {
      const r = await orders.visits(0, filter);
      if (n !== asked.current) return;
      shown.current = r.visits; setVisits(r.visits); setHasMore(r.hasMore);
    } catch (e) { if (n === asked.current) setError(historyErrorKey(errorCode(e))); }
  }, [orders, filter]);
  useEffect(() => { void first(); }, [first]);
  const refresh = useCallback(async () => {
    if (visits === null) { if (error) void first(); return; }
    const n = ++asked.current;
    const want = Math.max(shown.current.length, 20);
    try {
      let r = await orders.visits(0, filter);
      let merged = r.visits;
      let moreLeft = r.hasMore;
      while (merged.length < want && moreLeft && r.visits.length > 0) {
        r = await orders.visits(merged.length, filter);
        const next = addPage(merged, r.visits);
        if (next.length === merged.length) { moreLeft = false; break; }
        merged = next;
        moreLeft = r.hasMore;
      }
      if (n !== asked.current) return;
      shown.current = merged; setVisits(merged); setHasMore(moreLeft);
    } catch { /* keep visits on screen */ }
  }, [visits, error, first, orders, filter]);
  useWhenOnline(!!error, () => void first());
  useOnReturn(() => { void refresh(); });

  // the next 20, one load at a time: a second tap while it runs does nothing
  const more = useMemo(() => oneAtATime(async () => {
    const n = asked.current;
    const m = ++moreSeq.current;
    setMoreBusy(true); setMoreError(null);
    try {
      const r = await orders.visits(shown.current.length, filter);
      if (n !== asked.current) return;   // the filter changed meanwhile: these 20 belong to the old list
      shown.current = addPage(shown.current, r.visits); setVisits(shown.current); setHasMore(r.hasMore);
    } catch (e) { if (n === asked.current) setMoreError(historyErrorKey(errorCode(e))); }
    finally { if (m === moreSeq.current) setMoreBusy(false); }
  }), [orders, filter]);

  const list = useMemo(() => visits ?? [], [visits]);
  const visit = list.find((v) => visitKey(v) === chosen) ?? list[0] ?? null;
  const filtered = filter.status !== "all" || !!filter.from || !!filter.to;
  return {
    loading: visits === null && !error, error, retry: () => void first(), visits: list, visit, filtered, hasMore, moreBusy, moreError,
    more: () => void more(), choose: (v: Visit) => { setChosen(visitKey(v)); setOpen(true); }, open, close: () => setOpen(false),
    again: (slug: string) => router.push(`/${slug}`),
    status: filter.status, setStatus: (status: VisitFilter["status"]) => setFilter((f) => ({ ...f, status })),
    from: filter.from, to: filter.to,
    win, closeWin: () => setWin(null), openQr: () => setWin("qr"),
    openDays: () => { setDays({ from: filter.from ?? "", to: filter.to ?? "" }); setDaysProblem(null); setWin("days"); },
    days, setDay: (k: "from" | "to", v: string) => { setDays((d) => ({ ...d, [k]: v })); setDaysProblem(null); }, daysProblem,
    clearDays: () => { setDays({ from: "", to: "" }); setDaysProblem(null); },
    showDays: () => {
      if (days.from && days.to && days.from > days.to) return setDaysProblem("error.DAYS_ORDER");
      setFilter((f) => ({ ...f, from: days.from || null, to: days.to || null })); setWin(null);
    },
  };
}
export type HistoryState = ReturnType<typeof useHistory>;

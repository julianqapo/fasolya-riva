// apps/customer/app/orders/history/history.logic.ts — History: every place the customer ordered from or sat at, and what
// they had each time (list_my_visits: closed bills, 20 a page, the next 20 when asked). Grouped by place, newest first;
// the chosen place's visits beside the list. Order again opens its menu. Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { errorCode } from "@fasolya/services/errors";
import type { Visit } from "@fasolya/services/customer";
import { addPage, oneAtATime, placesOf } from "./history.places.ts";

const KNOWN = ["OFFLINE", "TIMEOUT", "INVALID_VALUE", "NO_PERMISSION", "CUSTOMER_INACTIVE"];
export const historyErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export function useHistory() {
  const { orders } = useCustomerServices();
  const router = useRouter();
  const [visits, setVisits] = useState<Visit[] | null>(null);
  const [hasMore, setHasMore] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // the next 20 did not come: said under the visits shown, with Try again, never silent (owner, 2026-12-07)
  const [moreError, setMoreError] = useState<string | null>(null);
  const [moreBusy, setMoreBusy] = useState(false);   // More shows it is loading
  const shown = useRef<Visit[]>([]);   // the visits shown, read by More without waiting for the next render
  const [chosen, setChosen] = useState<number | null>(null);
  const [open, setOpen] = useState(false);

  const first = useCallback(async () => {
    try {
      const r = await orders.visits(0);
      shown.current = r.visits; setVisits(r.visits); setHasMore(r.hasMore); setError(null); setMoreError(null);
    } catch (e) { setError(historyErrorKey(errorCode(e))); }
  }, [orders]);
  useEffect(() => { void first(); }, [first]);

  // the next 20, one load at a time: a second tap while it runs does nothing
  const more = useMemo(() => oneAtATime(async () => {
    setMoreBusy(true); setMoreError(null);
    try {
      const r = await orders.visits(shown.current.length);
      shown.current = addPage(shown.current, r.visits); setVisits(shown.current); setHasMore(r.hasMore);
    } catch (e) { setMoreError(historyErrorKey(errorCode(e))); }
    finally { setMoreBusy(false); }
  }), [orders]);

  const places = useMemo(() => placesOf(visits ?? []), [visits]);
  const place = places.find((p) => p.place.id === chosen) ?? places[0] ?? null;
  return { loading: visits === null && !error, error, retry: () => void first(), places, place, hasMore, moreBusy, moreError,
    more: () => void more(), choose: (id: number) => { setChosen(id); setOpen(true); }, open, close: () => setOpen(false),
    again: (slug: string) => router.push(`/${slug}`) };
}
export type HistoryState = ReturnType<typeof useHistory>;

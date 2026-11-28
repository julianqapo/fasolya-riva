// apps/customer/app/orders/history/history.logic.ts — History: every place the customer ordered from or sat at, and what
// they had each time (list_my_visits: closed bills, 20 a page, the next 20 when asked). Grouped by place, newest first;
// the chosen place's visits beside the list. Order again opens its menu. Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { errorCode } from "@fasolya/services/errors";
import type { Visit } from "@fasolya/services/customer";
import { placesOf } from "./history.places.ts";

const KNOWN = ["OFFLINE", "TIMEOUT", "INVALID_VALUE", "NO_PERMISSION", "CUSTOMER_INACTIVE"];
export const historyErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export function useHistory() {
  const { orders } = useCustomerServices();
  const router = useRouter();
  const [visits, setVisits] = useState<Visit[] | null>(null);
  const [hasMore, setHasMore] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [chosen, setChosen] = useState<number | null>(null);
  const [open, setOpen] = useState(false);

  const load = useCallback(async (offset: number) => {
    try {
      const r = await orders.visits(offset);
      setVisits((v) => (offset ? [...(v ?? []), ...r.visits] : r.visits)); setHasMore(r.hasMore); setError(null);
    } catch (e) { setError(historyErrorKey(errorCode(e))); }
  }, [orders]);
  useEffect(() => { void load(0); }, [load]);

  const places = useMemo(() => placesOf(visits ?? []), [visits]);
  const place = places.find((p) => p.place.id === chosen) ?? places[0] ?? null;
  return { loading: visits === null && !error, error, retry: () => void load(0), places, place, hasMore,
    more: () => void load(visits?.length ?? 0), choose: (id: number) => { setChosen(id); setOpen(true); }, open, close: () => setOpen(false),
    again: (slug: string) => router.push(`/${slug}`) };
}
export type HistoryState = ReturnType<typeof useHistory>;

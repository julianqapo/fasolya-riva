// apps/customer/app/now.logic.ts — what is happening now for the signed-in customer, for Places and a place's page: the
// table they sit at (get_my_seat), their orders still on their way (list_my_orders, the same list as Orders: itemsOf, without the ended ones), and the
// places of their finished orders and table visits (Order again, list_my_visits). Read when the page opens and every 30 seconds after. A visitor who is
// not signed in has none of these. Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useCustomerServices } from "@fasolya/services/customer-services";
import type { MyOrders, PlaceRef, Seat, Visit } from "@fasolya/services/customer";
import { itemsOf } from "./orders/orders.items.ts";
import { againOf } from "./orders/history/history.places.ts";
import { useSession } from "./session.tsx";
import { profileComplete } from "@fasolya/services/customer";
import { useOnReturn } from "./on-return.ts";

export function useNow() {
  const { place, orders } = useCustomerServices();
  const { session } = useSession();
  const signedIn = profileComplete(session?.profile);
  const [seat, setSeat] = useState<Seat | null>(null);
  const [mine, setMine] = useState<MyOrders | null>(null);
  const [visits, setVisits] = useState<Visit[]>([]);   // the newest 20 table visits and bills, for Order again
  const asked = useRef(0);

  const load = useCallback(async () => {
    const n = ++asked.current;
    if (!signedIn) { setSeat(null); setMine(null); setVisits([]); return; }
    // undefined = read failed (keep what was shown); null = server answered "not seated"
    const [s, m, v] = await Promise.all([
      place.seat().catch(() => undefined),
      orders.mine().catch(() => null),
      orders.visits(0).catch(() => null),
    ]);
    if (n !== asked.current) return;
    if (s !== undefined) setSeat(s);
    if (m) setMine(m);
    if (v) setVisits(v.visits);   // a failed read keeps what was shown; the next try comes in 30 seconds
  }, [signedIn, place, orders]);
  useEffect(() => { void load(); const h = setInterval(() => void load(), 30_000); return () => clearInterval(h); }, [load]);
  useOnReturn(() => { void load(); });

  // Right now shows only what is still on its way (as designed); a cancelled or refused one stays on Orders for a day
  const items = useMemo(() => (mine ? itemsOf(mine).filter((i) => !i.ended) : []), [mine]);
  // Order again: the places of every finished order, table visits included, newest first, each once (as designed)
  const again = useMemo<PlaceRef[]>(() => againOf(mine, visits), [mine, visits]);
  return { seat, items, again };
}
export type NowState = ReturnType<typeof useNow>;

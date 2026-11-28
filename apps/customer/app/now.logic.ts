// apps/customer/app/now.logic.ts — what is happening now for the signed-in customer, for Places and a place's page: the
// table they sit at (get_my_seat), their orders still on their way (list_my_orders, the same list as Orders: itemsOf, without the ended ones), and the
// places of their finished orders (Order again). Read when the page opens and every 30 seconds after. A visitor who is
// not signed in has none of these. Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useMemo, useState } from "react";
import { useCustomerServices } from "@fasolya/services/customer-services";
import type { MyOrders, PlaceRef, Seat } from "@fasolya/services/customer";
import { itemsOf } from "./orders/orders.items.ts";
import { useSession } from "./session.tsx";

export function useNow() {
  const { place, orders } = useCustomerServices();
  const { session } = useSession();
  const signedIn = !!session?.profile;
  const [seat, setSeat] = useState<Seat | null>(null);
  const [mine, setMine] = useState<MyOrders | null>(null);

  const load = useCallback(async () => {
    if (!signedIn) { setSeat(null); setMine(null); return; }
    const [s, m] = await Promise.all([place.seat().catch(() => null), orders.mine().catch(() => null)]);
    setSeat(s); if (m) setMine(m);   // a failed read keeps what was shown; the next try comes in 30 seconds
  }, [signedIn, place, orders]);
  useEffect(() => { void load(); const h = setInterval(() => void load(), 30_000); return () => clearInterval(h); }, [load]);

  // Right now shows only what is still on its way (as designed); a cancelled or refused one stays on Orders for a day
  const items = useMemo(() => (mine ? itemsOf(mine).filter((i) => !i.ended) : []), [mine]);
  // Order again: the places of finished takeaways and deliveries, newest first, each once
  const again = useMemo<PlaceRef[]>(() => {
    if (!mine) return [];
    const ids = [...new Set(mine.tracking.filter((x) => ["delivered", "picked_up"].includes(x.status))
      .sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt)).map((x) => x.idBusiness))];
    return ids.map((id) => mine.places.find((p) => p.id === id)).filter((p): p is PlaceRef => !!p);
  }, [mine]);
  return { seat, items, again };
}
export type NowState = ReturnType<typeof useNow>;

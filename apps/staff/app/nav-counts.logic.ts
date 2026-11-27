// apps/staff/app/nav-counts.logic.ts — the counts beside Kitchen and Online orders in the side menu, as designed in
// parked/apple-design/ (owner, 2026-11-27): how many tickets the kitchen has open, and how many app orders wait for an
// answer. Read through the services (CLAUDE.md section 5) and refreshed when a bill or an order changes (Realtime), and
// once a minute in case a change was missed. A count that cannot be read is left out, never shown wrong. No JSX.
import { useEffect, useState } from "react";
import { useServices } from "@fasolya/services/services";

/** The counts by page address ("/kitchen/": 6); a page with nothing waiting has no count. */
export function useNavCounts(): Record<string, number> {
  const { db } = useServices();
  const [counts, setCounts] = useState<Record<string, number>>({});
  useEffect(() => {
    let alive = true;
    const load = async () => {
      const [kitchen, orders] = await Promise.allSettled([db.bills.kitchen(), db.onlineOrders.listWaiting()]);
      if (!alive) return;
      setCounts((c) => ({
        ...c,
        ...(kitchen.status === "fulfilled" ? { "/kitchen/": new Set(kitchen.value.map((l) => l.idBill)).size } : {}),
        ...(orders.status === "fulfilled" ? { "/online-orders/": orders.value.orders.length } : {}),
      }));
    };
    void load();
    const offBills = db.bills.watch(() => { void load(); });
    const offOrders = db.onlineOrders.watch(() => { void load(); });
    const every = setInterval(() => { void load(); }, 60_000);
    return () => { alive = false; offBills(); offOrders(); clearInterval(every); };
  }, [db]);
  return counts;
}

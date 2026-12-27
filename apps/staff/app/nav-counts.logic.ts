// apps/staff/app/nav-counts.logic.ts — the counts beside Kitchen, Online orders and Corrections in the side menu, as designed
// in parked/apple-design/ (owner, 2026-11-27): how many tickets the kitchen has open, how many app orders wait for an answer,
// and how many online payments reached no bill and wait to be given back (0303). Read through the services (CLAUDE.md section
// 5) and refreshed when a bill or an order changes (Realtime), when a page says it changed one (countsChanged), and once a
// minute in case a change was missed. A count that cannot be read is left out, never shown wrong. No JSX.
import { useEffect, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode } from "@fasolya/services/errors";

const CHANGED = "fasolya:counts";
/** A page changed what a count counts (Corrections gave a payment back): the menu reads its counts again at once. */
export const countsChanged = () => window.dispatchEvent(new Event(CHANGED));

/** The counts by page address ("/kitchen/": 6); a page with nothing waiting has no count. */
export function useNavCounts(): Record<string, number> {
  const { db } = useServices();
  const [counts, setCounts] = useState<Record<string, number>>({});
  const noCorrections = useRef(false);   // a login that may not make corrections: asked once, never again
  useEffect(() => {
    let alive = true;
    const load = async () => {
      const [kitchen, orders, overpaid, late] = await Promise.allSettled([db.bills.kitchen(), db.onlineOrders.listWaiting(),
        noCorrections.current ? Promise.reject(new Error("not asked")) : db.corrections.overpaidBills(),
        noCorrections.current ? Promise.reject(new Error("not asked")) : db.corrections.latePayments()]);
      if (!alive) return;
      if ((overpaid.status === "rejected" && errorCode(overpaid.reason) === "NO_PERMISSION")
          || (late.status === "rejected" && errorCode(late.reason) === "NO_PERMISSION")) noCorrections.current = true;
      const corr = (overpaid.status === "fulfilled" ? overpaid.value.length : 0) + (late.status === "fulfilled" ? late.value.length : 0);
      setCounts((c) => ({
        ...c,
        ...(kitchen.status === "fulfilled" ? { "/kitchen/": new Set(kitchen.value.map((l) => l.idBill)).size } : {}),
        ...(orders.status === "fulfilled" ? { "/online-orders/": orders.value.orders.length } : {}),
        ...(overpaid.status === "fulfilled" || late.status === "fulfilled" ? { "/corrections/": corr } : {}),
      }));
    };
    void load();
    const offBills = db.bills.watch(() => { void load(); });
    const offOrders = db.onlineOrders.watch(() => { void load(); });
    const every = setInterval(() => { void load(); }, 60_000);
    const changed = () => { void load(); };
    window.addEventListener(CHANGED, changed);
    return () => { alive = false; offBills(); offOrders(); clearInterval(every); window.removeEventListener(CHANGED, changed); };
  }, [db]);
  return counts;
}

// apps/staff/app/nav-counts.logic.ts — the counts beside Kitchen, Online orders and Corrections in the side menu, as designed
// in parked/apple-design/ (owner, 2026-11-27): how many tickets the kitchen has open, how many app orders wait for an answer,
// and how many overpaid bills wait to be returned (list_overpaid_bills, 0424). Read through the services (CLAUDE.md section
// 5) and refreshed when a bill or an order changes (Realtime), when a page says it changed one (countsChanged), and once a
// minute in case a change was missed. A count that cannot be read is left out, never shown wrong. No JSX.
import { useCallback, useEffect, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode } from "@fasolya/services/errors";
import { useSession } from "./session.tsx";
import { useOnReturn } from "./on-return.ts";

const CHANGED = "fasolya:counts";
/** A page changed what a count counts (Corrections returned an overpayment): the menu reads its counts again at once. */
export const countsChanged = () => window.dispatchEvent(new Event(CHANGED));

/** The counts by page address ("/kitchen/": 6); a page with nothing waiting has no count. */
export function useNavCounts(): Record<string, number> {
  const { db } = useServices();
  const { session } = useSession();
  const who = session ? `${session.idBusiness}:${session.idStaff}` : null;
  const [counts, setCounts] = useState<Record<string, number>>({});
  const noCorrections = useRef(false);   // a login that may not make corrections: asked once per login, never again
  const asked = useRef(0);
  const alive = useRef(true);
  useEffect(() => { alive.current = true; return () => { alive.current = false; }; }, []);
  useEffect(() => { asked.current++; noCorrections.current = false; setCounts({}); }, [who]);

  const load = useCallback(async () => {
    if (!who) return;
    const n = ++asked.current;
    const [kitchen, orders, overpaid] = await Promise.allSettled([db.bills.kitchen(), db.onlineOrders.listWaiting(),
      noCorrections.current ? Promise.resolve(null) : db.corrections.overpaidBills()]);
    if (!alive.current || n !== asked.current) return;
    const deniedCorrections = overpaid.status === "rejected" && errorCode(overpaid.reason) === "NO_PERMISSION";
    if (deniedCorrections) noCorrections.current = true;
    setCounts((c) => {
      const next = { ...c };
      if (kitchen.status === "fulfilled") next["/kitchen/"] = new Set(kitchen.value.map((l) => l.idBill)).size;
      if (orders.status === "fulfilled") next["/online-orders/"] = orders.value.orders.length;
      if (deniedCorrections) delete next["/corrections/"];
      else if (overpaid.status === "fulfilled" && overpaid.value !== null) next["/corrections/"] = overpaid.value.length;
      return next;
    });
  }, [db, who]);

  useEffect(() => {
    if (!who) return;
    void load();
    const offBills = db.bills.watch(() => { void load(); });
    const offOrders = db.onlineOrders.watch(() => { void load(); });
    const every = setInterval(() => { void load(); }, 60_000);
    const changed = () => { void load(); };
    window.addEventListener(CHANGED, changed);
    return () => { offBills(); offOrders(); clearInterval(every); window.removeEventListener(CHANGED, changed); };
  }, [db, who, load]);
  useOnReturn(() => { noCorrections.current = false; void load(); });
  return counts;
}

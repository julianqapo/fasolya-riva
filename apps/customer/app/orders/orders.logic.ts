// apps/customer/app/orders/orders.logic.ts — Orders: what the customer ordered from the app and where each order is now
// (list_my_orders), refreshed every 20 seconds while the page is open (the step changes in the kitchen). An order still
// waiting for the place can be cancelled (cancel_pending_order); one the place refused shows why. Finished orders live in
// History. Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useMemo, useState } from "react";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { errorCode } from "@fasolya/services/errors";
import type { MyOrders } from "@fasolya/services/customer";
import { itemsOf, pick } from "./orders.items.ts";
export type { OrderItem } from "./orders.items.ts";
import { useRouter } from "next/navigation";
import { useToast } from "@fasolya/ui/components/Toast";

const KNOWN = ["OFFLINE", "TIMEOUT", "ORDER_NOT_PENDING", "TOO_MANY_ORDERS", "WISH_ALREADY_GIFTED", "NO_PERMISSION", "CUSTOMER_INACTIVE"];
export const ordersErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export function useOrders(t: (k: string) => string) {
  const { orders } = useCustomerServices();
  const toast = useToast();
  const router = useRouter();
  const [data, setData] = useState<MyOrders | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [chosen, setChosen] = useState<string | null>(null);
  const [open, setOpen] = useState(false);   // the phone's full-screen order
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    try { setData(await orders.mine()); setError(null); } catch (e) { setError(ordersErrorKey(errorCode(e))); }
  }, [orders]);
  useEffect(() => { void load(); const h = setInterval(() => void load(), 20_000); return () => clearInterval(h); }, [load]);

  // opened from a card on Places (/orders?order=<key>): that order is chosen and, on the phone, opened
  useEffect(() => { const k = new URLSearchParams(window.location.search).get("order"); if (k) { setChosen(k); setOpen(true); } }, []);

  const items = useMemo(() => (data ? itemsOf(data) : []), [data]);
  const item = pick(items, chosen);
  useEffect(() => { if (chosen === null && items[0]) setChosen(items[0].key); }, [chosen, items]);   // shown = chosen: a newer order never takes its place

  const cancel = useCallback(async () => {
    if (!item?.cancel || busy) return;
    setBusy(true);
    try { await orders.cancel(item.cancel.idBusiness, item.cancel.group); toast(t("cancelled")); await load(); }
    catch (e) { toast(t(ordersErrorKey(errorCode(e))), "danger"); await load(); }
    finally { setBusy(false); }
  }, [item, busy, orders, toast, t, load]);

  /** The customer still wants an order they cancelled. Staff accept it again. Staff cannot do this themselves. */
  const restore = useCallback(async () => {
    if (!item?.restore || busy) return;
    setBusy(true);
    try { await orders.restore(item.restore.idBusiness, item.restore.group); toast(t("still_want_done")); await load(); }
    catch (e) { toast(t(errorCode(e) === "ORDER_NOT_PENDING" ? "error.restore" : ordersErrorKey(errorCode(e))), "danger"); await load(); }
    finally { setBusy(false); }
  }, [item, busy, orders, toast, t, load]);

  return { loading: !data && !error, error, retry: load, items, item, busy, cancel, restore,
    choose: (k: string) => { setChosen(k); setOpen(true); }, open, close: () => setOpen(false), again: (slug: string) => router.push(`/${slug}`) };
}
export type OrdersState = ReturnType<typeof useOrders>;

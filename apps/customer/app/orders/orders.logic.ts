// apps/customer/app/orders/orders.logic.ts — Orders: what the customer ordered from the app and where each order is now
// (list_my_orders), refreshed every 20 seconds while the page is open (the step changes in the kitchen). An order still
// waiting for the place can be cancelled (cancel_pending_order); one the place refused shows why. Finished orders live in
// History. Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { errorCode } from "@fasolya/services/errors";
import type { MyOrders } from "@fasolya/services/customer";
import { itemsOf, pick } from "./orders.items.ts";
export type { OrderItem } from "./orders.items.ts";
import { useRouter, useSearchParams } from "next/navigation";
import { useToast } from "@fasolya/ui/components/Toast";
import { useWhenOnline } from "../online.ts";
import { useOnReturn } from "../on-return.ts";

const KNOWN = ["OFFLINE", "TIMEOUT", "LOGIN_AGAIN", "ORDER_NOT_PENDING", "TOO_MANY_ORDERS", "WISH_ALREADY_GIFTED", "NO_PERMISSION", "CUSTOMER_INACTIVE"];
export const ordersErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export function useOrders(t: (k: string) => string) {
  const { orders } = useCustomerServices();
  const toast = useToast();
  const router = useRouter();
  const params = useSearchParams();
  const askedOrder = params.get("order");
  const [data, setData] = useState<MyOrders | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [chosen, setChosen] = useState<string | null>(null);
  const [open, setOpen] = useState(false);   // the phone's full-screen order
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const asked = useRef(0);
  const hasData = useRef(false);

  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    if (!quiet) setError(null);
    try {
      const next = await orders.mine();
      if (n !== asked.current) return;
      hasData.current = true; setData(next); setError(null);
    } catch (e) { if (n === asked.current && (!quiet || !hasData.current)) setError(ordersErrorKey(errorCode(e))); }
  }, [orders]);
  useEffect(() => { void load(false); const h = setInterval(() => void load(true), 20_000); return () => clearInterval(h); }, [load]);
  useWhenOnline(!!error, () => void load(false));
  useOnReturn(() => { void load(true); });

  // opened from a card on Places (/orders?order=<key>): that order is chosen and, on the phone, opened (also on later links)
  useEffect(() => { if (askedOrder) { setChosen(askedOrder); setOpen(true); } }, [askedOrder]);

  const items = useMemo(() => (data ? itemsOf(data) : []), [data]);
  const item = pick(items, chosen);
  useEffect(() => { if (chosen === null && items[0]) setChosen(items[0].key); }, [chosen, items]);   // shown = chosen: a newer order never takes its place

  const cancel = useCallback(async () => {
    if (!item?.cancel || busyRef.current) return;
    busyRef.current = true; setBusy(true);
    try { await orders.cancel(item.cancel.idBusiness, item.cancel.group); toast(t("cancelled")); await load(true); }
    catch (e) { toast(t(ordersErrorKey(errorCode(e))), "danger"); await load(true); }
    finally { busyRef.current = false; setBusy(false); }
  }, [item, orders, toast, t, load]);

  /** The customer still wants an order they cancelled. Staff accept it again. Staff cannot do this themselves. */
  const restore = useCallback(async () => {
    if (!item?.restore || busyRef.current) return;
    busyRef.current = true; setBusy(true);
    try { await orders.restore(item.restore.idBusiness, item.restore.group); toast(t("still_want_done")); await load(true); }
    catch (e) { toast(t(errorCode(e) === "ORDER_NOT_PENDING" ? "error.restore" : ordersErrorKey(errorCode(e))), "danger"); await load(true); }
    finally { busyRef.current = false; setBusy(false); }
  }, [item, orders, toast, t, load]);

  return { loading: !data && !error, error, retry: () => void load(false), items, item, busy, cancel, restore,
    choose: (k: string) => { setChosen(k); setOpen(true); }, open, close: () => setOpen(false), again: (slug: string) => router.push(`/${slug}`) };
}
export type OrdersState = ReturnType<typeof useOrders>;

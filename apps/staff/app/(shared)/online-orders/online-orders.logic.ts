// apps/staff/app/(shared)/online-orders/online-orders.logic.ts — the Online orders page's state and actions: Waiting or
// Approved (the switch in the top bar); the app orders waiting for staff, which one is open, the lines staff unticked with
// their reasons, approving and rejecting; the approved orders on their way (online-orders.approved.ts). On a hybrid shop's
// PC also the app dishes the cloud approved that its database then refused to put on a bill (its APPROVAL CHECK): staff add
// them by hand or call the customer.
// Data only through useServices() (CLAUDE.md section 5). No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import type { OrderConflict, RejectedLine, WaitingOrder, WaitingOrders } from "@fasolya/services/online-orders";
import { useToast } from "@fasolya/ui/components/Toast";
import { useApproved } from "./online-orders.approved.ts";
import { onlineOrdersHelp } from "./online-orders.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for; anything else shows the general message (error.UNKNOWN). */
const KNOWN = ["PRODUCT_REMOVED", "NUMBER_TOO_BIG", "AMOUNT_DECIMALS", "QUANTITY_DECIMALS", "QUANTITY_WHOLE", "COST_MISSING", "PRICE_MISSING", "NEGATIVE_VALUE", "INVALID_VALUE", "ORDER_NOT_PENDING", "PRICE_CHANGED", "NOTE_REQUIRED", "CANCEL_NOTE_REQUIRED", "PRODUCT_UNAVAILABLE", "INSUFFICIENT_STOCK",
  "CUSTOMER_CANCELLED", "ORDER_EXPIRED", "BILL_CLOSED", "CLOUD_NOT_PAIRED", "CLOUD_LOGIN_REFUSED", "CLOUD_UNREACHABLE",
  "SERVER_REPLACED",
  "STATUS_ALREADY_CHANGED", "STATUS_NOT_ALLOWED", "REFUND_FIRST", "NOT_FOUND", "ALREADY_CANCELLED", "REQUEST_KEY_REUSED", "SAVED_WITH_EARLIER",
  "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "EMERGENCY_CLOSED"];
/** Answers after which the order is no longer waiting for this staff member (sql/RULES.md, Approval order). */
const LEFT_THE_LIST = ["ORDER_NOT_PENDING", "CUSTOMER_CANCELLED", "ORDER_EXPIRED", "BILL_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

const MINUTE = 60_000;

export function useOnlineOrders(t: T) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(onlineOrdersHelp);
  const { db } = useServices();
  const toast = useToast();
  const router = useRouter();
  const [data, setData] = useState<WaitingOrders | null>(null);
  // a hybrid shop's PC: the app dishes the cloud approved that could not go on a bill here (none on the cloud)
  const [conflicts, setConflicts] = useState<OrderConflict[]>([]);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [selected, setSelected] = useState<string | null>(null);
  // Waiting or Approved, as designed in parked/apple-design/studio.html
  const [view, setView] = useState<"waiting" | "approved">("waiting");
  const approvedPart = useApproved(t, view === "approved");
  // which orders the list shows, as designed in parked/apple-design/studio.html: all, at a table, takeaway, delivery
  const [filter, setFilter] = useState<"all" | WaitingOrder["orderType"]>("all");
  // the lines staff unticked, with their reasons, per order: kept when they look at another order and come back, and
  // when a request fails (CLAUDE.md section 9: never lose what the user typed)
  const [unticked, setUnticked] = useState<Record<string, Record<number, string>>>({});
  const [busy, setBusy] = useState<string | null>(null);              // the order being answered: one tap = one request
  const busyRef = useRef<string | null>(null);
  const setBusyNow = useCallback((v: string | null) => { busyRef.current = v; setBusy(v); }, []);
  const asked = useRef(0);
  const hasData = useRef(false);
  const [problem, setProblem] = useState<{ group: string; code: string } | null>(null);
  const [fresh, setFresh] = useState<Set<string>>(new Set());          // arrived while the page was open: they glow
  const [rejecting, setRejecting] = useState<{ order: WaitingOrder; from: DOMRect | null } | null>(null);
  const [rejectReason, setRejectReason] = useState("");
  const [now, setNow] = useState(() => Date.now());
  const known = useRef<Set<string> | null>(null);

  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    if (!quiet) { setLoadError(null); setData(null); hasData.current = false; }
    // the cards come with the list; a failed read keeps the cards already shown (the list says what went wrong)
    void withTimeout(db.onlineOrders.conflicts()).then((c) => { if (n === asked.current) setConflicts(c ?? []); }, () => undefined);
    try {
      const next = await withTimeout(db.onlineOrders.listWaiting());
      if (n !== asked.current) return;
      const groups = next.orders.map((o) => o.orderGroup);
      if (known.current) {
        const arrived = groups.filter((g) => !known.current!.has(g));
        if (arrived.length) { setFresh((f) => new Set([...f, ...arrived])); toast(t("toast.new_order")); }
      }
      known.current = new Set(groups);
      hasData.current = true;
      setData(next);
      setLoadError(null);
    } catch (e) {
      if (n === asked.current && (!quiet || !hasData.current)) setLoadError(errorKey(errorCode(e)));   // a failed quiet refresh keeps the list on screen
    }
  }, [db, toast, t]);

  useEffect(() => { void load(); }, [load]);
  useEffect(() => db.onlineOrders.watch(() => { void load(true); }), [db, load]);
  // the minutes waiting and left move on by themselves (this device's clock, only for those numbers)
  useEffect(() => { const h = setInterval(() => setNow(Date.now()), 5_000); return () => clearInterval(h); }, []);

  // Every order the database lists as waiting is shown: only the cloud ends an order (expire_waiting_orders, WAITING ORDER
  // TIMEOUT RULE), and the list is read again when it does. Never hidden by this device's own clock (2026-12-23). Why: a
  // tablet 12 minutes fast hid Sara's order of 20:00 (reservation_order_pending.created_at) at 20:18, the side menu still
  // counted it, and nobody could accept or reject it until it expired at 20:30
  const orders = useMemo(() => data?.orders ?? [], [data]);
  // an order this device's clock calls over is asked about again once a minute, in case its live update was missed
  const anyOver = orders.some((o) => o.expiresAt && o.expiresAt.getTime() <= now);
  useEffect(() => { if (!anyOver) return; const h = setInterval(() => void load(true), 60_000); return () => clearInterval(h); }, [anyOver, load]);
  const selectedOrder = orders.find((o) => o.orderGroup === selected) ?? null;
  const shown = useMemo(() => orders.filter((o) => filter === "all" || o.orderType === filter), [orders, filter]);
  const counts = useMemo(() => ({ all: orders.length, on_site: orders.filter((o) => o.orderType === "on_site").length,
    takeaway: orders.filter((o) => o.orderType === "takeaway").length, delivery: orders.filter((o) => o.orderType === "delivery").length }), [orders]);

  const minutesWaiting = (o: WaitingOrder) => Math.max(0, Math.floor((now - o.createdAt.getTime()) / MINUTE));
  // null for a gift: it has no 30-minute clock (GIFT WISH RULE)
  const minutesLeft = (o: WaitingOrder) => (o.expiresAt ? Math.max(0, Math.ceil((o.expiresAt.getTime() - now) / MINUTE)) : null);
  // how much of its 30 minutes the order has used, 0 to 1: the time ring around its icon in the list
  const usedShare = (o: WaitingOrder) => (o.expiresAt ? Math.min(1, Math.max(0, (now - o.createdAt.getTime()) / (o.expiresAt.getTime() - o.createdAt.getTime()))) : 0);
  const linesOf = (o: WaitingOrder) => unticked[o.orderGroup] ?? {};
  const isTicked = (o: WaitingOrder, id: number) => !(id in linesOf(o));
  const totalOf = (o: WaitingOrder) => o.lines.filter((l) => isTicked(o, l.id)).reduce((s, l) => s + l.priceShown * l.quantity, 0);
  const countOf = (o: WaitingOrder) => o.lines.filter((l) => isTicked(o, l.id)).reduce((n, l) => n + l.quantity, 0);
  const allUnticked = (o: WaitingOrder) => o.lines.every((l) => !isTicked(o, l.id));
  const missingReason = (o: WaitingOrder) => Object.values(linesOf(o)).some((r) => !r.trim());

  const toggleLine = useCallback((group: string, id: number) => {
    setUnticked((u) => {
      const lines = { ...(u[group] ?? {}) };
      if (id in lines) delete lines[id]; else lines[id] = "";
      return { ...u, [group]: lines };
    });
    setProblem((p) => (p?.group === group ? null : p));
  }, []);
  const setLineReason = useCallback((group: string, id: number, reason: string) => {
    setUnticked((u) => ({ ...u, [group]: { ...(u[group] ?? {}), [id]: reason } }));
    setProblem((p) => (p?.group === group ? null : p));
  }, []);

  // sends the answer; on success the order leaves the list, on failure everything typed stays
  const approvedReload = approvedPart.reload;
  const answer = useCallback(async (o: WaitingOrder, rejected: RejectedLine[]) => {
    if (busyRef.current) return false;
    setBusyNow(o.orderGroup);
    setProblem(null);
    try {
      const r = await withTimeout(db.onlineOrders.approve(o.orderGroup, rejected));
      const name = o.customerName || t("approved.no_name");
      // a gift goes on the giver's own bill, never a new one (GIFT WISH RULE): the message says whose
      toast(o.gift && r.idReservation !== null ? t("toast.gift", { from: o.gift.from || t("approved.no_name"), to: name })
        : t(r.idReservation === null ? "toast.rejected" : rejected.length ? "toast.approved_some" : "toast.approved", { name }));
      setData((d) => d && { ...d, orders: d.orders.filter((x) => x.orderGroup !== o.orderGroup) });
      setUnticked((u) => { const { [o.orderGroup]: _gone, ...rest } = u; return rest; });
      setSelected((s) => (s === o.orderGroup ? null : s));
      setRejecting(null);
      setRejectReason("");
      if (r.idReservation !== null) approvedReload();
      return true;
    } catch (e) {
      const code = errorCode(e);
      if (LEFT_THE_LIST.includes(code)) {
        // another tablet answered it, the customer cancelled it, it expired, or its table's bill closed: say so and refresh the list
        toast(t(`error.${code}`), "danger");
        setRejecting(null);
        void load(true);
      } else {
        setProblem({ group: o.orderGroup, code });
      }
      return false;
    } finally {
      setBusyNow(null);
    }
  }, [db, toast, t, load, approvedReload, setBusyNow]);

  const approve = useCallback((o: WaitingOrder) => {
    if (missingReason(o)) { setProblem({ group: o.orderGroup, code: "NOTE_REQUIRED" }); return; }
    void answer(o, Object.entries(linesOf(o)).map(([id, reason]) => ({ id: Number(id), reason: reason.trim() })));
  }, [answer, unticked]);   // linesOf reads unticked

  const openReject = useCallback((order: WaitingOrder, from: DOMRect | null) => { setRejecting({ order, from }); setRejectReason(""); setProblem(null); }, []);
  const closeReject = useCallback(() => { if (!busyRef.current) { setRejecting(null); setRejectReason(""); } }, []);
  const rejectAll = useCallback(() => {
    const o = rejecting?.order;
    if (!o || !rejectReason.trim()) return;
    void answer(o, o.lines.map((l) => ({ id: l.id, reason: rejectReason.trim() })));
  }, [rejecting, rejectReason, answer]);

  /** Open bill: the table's bill the dish was meant for, so staff can add it there by hand. */
  const openBill = useCallback((id: number) => router.push(`/bill/?id=${id}`), [router]);

  const pick = useCallback((group: string | null) => {
    setSelected(group);
    if (group) setFresh((f) => { const n = new Set(f); n.delete(group); return n; });
  }, []);

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void load(true); if (view === "approved") approvedPart.reload(); });
  return {
    loading: data === null && loadError === null, loadError, retry: () => void load(),
    currency: data?.currency ?? { code: "IQD" }, orders, shown, counts, filter, setFilter, selected, selectedOrder, pick, fresh,
    minutesWaiting, minutesLeft, usedShare, isTicked, totalOf, countOf, allUnticked, linesOf, toggleLine, setLineReason,
    busy, problem, approve, openReject, closeReject, rejecting, rejectReason,
    setRejectReason: (v: string) => { setRejectReason(v); setProblem((p) => (p?.group === rejecting?.order.orderGroup ? null : p)); }, rejectAll,
    view, setView, approved: approvedPart, conflicts, openBill,
  };
}
export type OnlineOrdersState = ReturnType<typeof useOnlineOrders>;

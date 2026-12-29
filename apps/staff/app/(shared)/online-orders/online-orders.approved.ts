// apps/staff/app/(shared)/online-orders/online-orders.approved.ts — the Approved part of the Online orders page, as designed in
// parked/apple-design/studio.html: the app's takeaway and delivery orders already on a bill and still on their way, as a
// table sorted by the column tapped (the database does it: list_app_orders, TABLE READ RULE); the order picked (the first
// until one is tapped) moved to its next step (Ready, On the way, Delivered or Picked up), one tap at a time; and cancelling
// one in its window (the reason the customer sees, whether the food was already made). Data only through useServices(). No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import { nextStep, type ApprovedOrder, type ApprovedPage, type ApprovedSort } from "@fasolya/services/online-orders";
import type { Sort } from "@fasolya/ui/components/Table";
import { useToast } from "@fasolya/ui/components/Toast";
import { RequestKeys } from "@fasolya/services/request-key";
import { errorKey } from "./online-orders.logic.ts";
import { joinPage, keepJoined } from "@fasolya/ui/table-pages";

type T = (key: string, vars?: Record<string, string | number>) => string;

export function useApproved(t: T, active: boolean) {
  const { db } = useServices();
  const toast = useToast();
  const [page, setPage] = useState<ApprovedPage | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [sort, setSort] = useState<Sort>({ by: "bill", descending: false });   // the oldest bill first, its arrow from the first load
  const asked = useRef(0);
  const moreSeq = useRef(0);
  const hasPage = useRef(false);
  const [picked, setPicked] = useState<number | null>(null);
  const [moving, setMoving] = useState(false);
  const movingRef = useRef(false);
  const [cancelling, setCancelling] = useState<{ order: ApprovedOrder; from: DOMRect | null } | null>(null);
  const [reason, setReason] = useState("");
  const [wasted, setWasted] = useState(false);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const setBusyNow = useCallback((v: boolean) => { busyRef.current = v; setBusy(v); }, []);
  const [problem, setProblem] = useState<string | null>(null);
  // REQUEST KEY RULE: one key per order cancelled, kept in memory until it is saved, also when its window is reopened; "Try again"
  // after a lost reply reuses it and gets the first result, never "already cancelled" (0251). A refusal for a changed
  // choice (REQUEST_KEY_REUSED) means the first try was saved: the list reloads to show it, and the next tap gets a new key.
  // FREEZE RULE: a lost answer freezes the cancel fields until retried or closed.
  const keys = useRef(new RequestKeys<number>());
  const keyFor = (id: number) => keys.current.key(id);
  const [frozen, setFrozen] = useState(false);

  const ask = useCallback((offset: number) => withTimeout(db.onlineOrders.approved({ sort: sort.by as ApprovedSort, descending: sort.descending, offset })),
    [db, sort]);
  // the first 50, or (quiet, after a change) as many as the screen had
  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    // another filter, search or sort: its placeholders until its own rows come, never the old list (CLAUDE.md section 9)
    if (!quiet) { moreSeq.current++; setLoadError(null); setMoreError(null); setLoadingMore(false); setPage(null); hasPage.current = false; }
    const had = page?.rows.length ?? 0;
    try {
      let p = await ask(0);
      const want = quiet ? Math.max(had, p.rows.length) : p.rows.length;
      while (p.rows.length < Math.min(want, p.total)) {
        const next = await ask(p.rows.length);
        if (next.rows.length === 0) break;
        p = joinPage(p.rows, next);
      }
      if (n === asked.current) { hasPage.current = true; setPage((prev) => (quiet ? keepJoined(p, prev?.rows ?? [], had) : p)); setLoadError(null); }
    } catch (e) { if (n === asked.current && (!quiet || !hasPage.current)) { setPage(null); setLoadError(errorKey(errorCode(e))); } }
  }, [ask, page?.rows.length]);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- shown, or a new sort: from the top
  useEffect(() => { if (active) void load(); }, [ask, active]);
  const loadRef = useRef(load);
  loadRef.current = load;
  // stay live while Approved is shown: a step moved or cancelled on another tablet updates at once
  useEffect(() => (active ? db.onlineOrders.watchApproved(() => { void loadRef.current(true); }) : undefined), [db, active]);
  const more = useCallback(async () => {
    if (!page || loadingMore || page.rows.length >= page.total) return;
    const n = asked.current;   // a filter, period or sort changed meanwhile: these 50 belong to the old list
    const m = ++moreSeq.current;
    setLoadingMore(true); setMoreError(null);
    try { const next = await ask(page.rows.length); if (n === asked.current) setPage((p) => p && joinPage(p.rows, next)); }
    catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { if (m === moreSeq.current) setLoadingMore(false); }
  }, [page, loadingMore, ask]);

  const rows = useMemo(() => page?.rows ?? [], [page]);
  const current = rows.find((o) => o.id === picked) ?? rows[0] ?? null;

  // the next step, saved at once; another tablet that moved it first refreshes the list (STATUS_ALREADY_CHANGED)
  const move = useCallback(async (o: ApprovedOrder) => {
    if (movingRef.current) return;
    movingRef.current = true; setMoving(true);
    const step = nextStep(o);
    try { await withTimeout(db.onlineOrders.setStep(o.id, step)); toast(t(`approved.toast.${step}`, { n: o.idBill })); }
    catch (e) { toast(t(errorKey(errorCode(e))), "danger"); }
    finally { await load(true); movingRef.current = false; setMoving(false); }
  }, [db, toast, t, load]);

  const openCancel = useCallback((order: ApprovedOrder, from: DOMRect | null) => {
    setProblem(null); setReason(""); setWasted(false); setCancelling({ order, from });
  }, []);
  useEffect(() => { if (!cancelling) keys.current.leave(); }, [cancelling]);
  const cancel = useCallback(async () => {
    if (!cancelling || busyRef.current) return;
    if (!reason.trim()) return setProblem("CANCEL_NOTE_REQUIRED");
    const id = cancelling.order.id, again = keys.current.left(id);
    setBusyNow(true); setProblem(null);
    try {
      await withTimeout(db.onlineOrders.cancelOrder(keyFor(id), id, reason, wasted));
      keys.current.delete(id); setFrozen(keys.current.frozen());
      if (again) setProblem("SAVED_WITH_EARLIER");
      else { toast(t("approved.toast.cancelled", { n: cancelling.order.idBill })); setCancelling(null); setPicked(null); }
    } catch (e) {
      const c = errorCode(e); setProblem(c);
      if (c === "REQUEST_KEY_REUSED") keys.current.delete(id); else keys.current.failed(id, c);
      setFrozen(keys.current.frozen());
    }
    finally { setBusyNow(false); await load(true); }
  }, [cancelling, reason, wasted, db, toast, t, load, setBusyNow]);

  return {
    rows, current, picked, pick: setPicked, loading: page === null && loadError === null, loadError, retry: () => void load(),
    reload: () => { if (hasPage.current || loadError !== null) void load(true); },
    sort, setSort, paging: { loaded: rows.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    moving, move, cancelling, openCancel, closeCancel: () => { if (!busyRef.current) { keys.current.cancel(); setFrozen(false); setCancelling(null); } }, reason, setReason: (v: string) => { setReason(v); setProblem(null); },
    wasted, setWasted, cancel, busy, problem, frozen,
  };
}

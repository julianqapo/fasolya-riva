"use client";
// apps/admin/app/businesses/businesses.logic.ts — the Businesses page's state: every business as a table read 20 at a time,
// filtered by type, status and a search, sorted by the heading tapped (the database sorts and counts: admin_list_businesses);
// the business picked, read on its own (admin_business_detail, with useRecord: a late answer never shows under another
// business); adding a paid month by hand until the payment gateway exists (admin_add_month, with its request key: a "Try
// again" never adds two months; FREEZE RULE), and taking back a month added by mistake (admin_reverse_month). Every change
// asks for a new code when the last is older than 10 minutes (fresh-code.tsx). Data only through useAdminServices(). No JSX.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useAdminServices } from "@fasolya/services/admin-services";
import type { BusinessFilter, BusinessSort, Month } from "@fasolya/services/admin";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import { RequestKeys } from "@fasolya/services/request-key";
import type { Sort } from "@fasolya/ui/components/Table";
import { useRecord } from "@fasolya/ui/record";
import { useToast } from "@fasolya/ui/components/Toast";
import { usePaged } from "../paged.ts";
import { CANCELLED, useFreshCode } from "../fresh-code.tsx";
import { useOnReturn } from "../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

const KNOWN = ["NO_PERMISSION", "EMAIL_LOGIN_NEEDED", "ADMIN_CODE_NEEDED", "LOGIN_AGAIN", "SYNC_LOCKDOWN", "INVALID_VALUE", "NOT_FOUND", "BUSINESS_CLOSED",
  "MONTH_PAID_ONLINE", "ADMIN_NOT_LATEST_MONTH", "REQUEST_KEY_REUSED", "REASON_REQUIRED", "PLAN_REQUIRED", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");
export const TYPES = ["restaurant", "hotel", "clinic", "retailer"];
export const STATUSES: BusinessFilter[] = ["all", "paid", "free", "unpaid", "closed", "active", "inactive"];
const REASON_MIN = 3;   // fn_admin_text_ok: a reason is 3 to 500 characters

export function useBusinesses(t: T) {
  const { db } = useAdminServices();
  const guard = useFreshCode();
  const toast = useToast();
  const [type, setType] = useState<string | null>(null);
  const [status, setStatus] = useState<BusinessFilter>("all");
  const [search, setSearch] = useState("");
  const [debouncedSearch, setDebouncedSearch] = useState("");
  useEffect(() => {
    const trimmed = search.trim();
    const h = setTimeout(() => setDebouncedSearch(trimmed), trimmed ? 300 : 0);
    return () => clearTimeout(h);
  }, [search]);
  const [sort, setSort] = useState<Sort>({ by: "created_at", descending: true });   // newest first, its arrow from the first load
  const query = { type, status, search: debouncedSearch, sort: sort.by as BusinessSort, descending: sort.descending };
  const list = usePaged(query, (offset) => db.businesses({ ...query, offset }), errorKey);

  // the business picked, and the window open on it
  const [picked, setPicked] = useState<number | null>(null);
  const [win, setWin] = useState<"detail" | "add" | "reverse" | null>(null);
  const detail = useRecord(picked, (id) => withTimeout(db.business(id)));

  // the two changes, each with its reason; the add with its request key (FREEZE RULE: a save that got no answer freezes)
  const keys = useRef(new RequestKeys<string>()).current;
  const [plan, setPlan] = useState("");
  const [reason, setReason] = useState("");
  const [month, setMonth] = useState<Month | null>(null);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const [problem, setProblem] = useState<string | null>(null);
  const addKey = picked === null ? "" : `add:${picked}`;

  const open = (id: number) => {
    if (busyRef.current) return;
    if (picked === id) void (detail.error ? detail.retry() : detail.reload());
    setPicked(id); setWin("detail"); setProblem(null);
  };

  const after = useCallback((text: string) => {
    toast(text); setWin("detail"); setReason(""); setPlan(""); setMonth(null);
    void detail.reload(); list.reload();
  }, [toast, detail, list]);

  const startAdd = () => { if (busyRef.current) return; setPlan(""); setReason(""); setProblem(null); setWin("add"); };
  const startReverse = (m: Month) => { if (busyRef.current) return; setMonth(m); setReason(""); setProblem(null); setWin("reverse"); };
  const backToDetail = () => { if (busyRef.current) return; keys.cancel((w) => w === addKey); setProblem(null); setWin("detail"); };
  const close = () => { if (busyRef.current) return; keys.cancel(); keys.leave(); setProblem(null); setWin(null); };

  const run = async (work: () => Promise<void>, what?: string) => {
    if (busyRef.current) return;
    busyRef.current = true; setBusy(true); setProblem(null);
    try { await guard(work); }
    catch (e) {
      const code = errorCode(e);
      // a closed "Confirm it's you" keeps the key as it was: the try before may have landed with its answer lost, and a new
      // key on the next tap would add the month twice (REQUEST KEY RULE)
      if (code === CANCELLED) return;
      if (what) keys.failed(what, code);
      if (code === "ADMIN_NOT_LATEST_MONTH" || code === "BUSINESS_CLOSED" || code === "REQUEST_KEY_REUSED") {
        void detail.reload(); list.reload();
      }
      setProblem(errorKey(code));
    } finally { busyRef.current = false; setBusy(false); }
  };

  useOnReturn(() => { list.reload(); if (picked !== null && win !== null) void detail.reload(); });

  const addMonth = () => {
    if (picked === null) return;
    if (!plan) { setProblem(errorKey("PLAN_REQUIRED")); return; }
    if (reason.trim().length < REASON_MIN) { setProblem(errorKey("REASON_REQUIRED")); return; }
    const what = addKey, id = picked, key = keys.key(what);
    void run(async () => {
      await withTimeout(db.addMonth(key, id, Number(plan), reason.trim()));
      keys.delete(what);
      after(t("added"));
    }, what);
  };
  const reverse = () => {
    if (!month) return;
    if (reason.trim().length < REASON_MIN) { setProblem(errorKey("REASON_REQUIRED")); return; }
    const id = month.id;
    void run(async () => { await withTimeout(db.reverseMonth(id, reason.trim())); after(t("reversed")); });
  };

  const typeOptions = useMemo(() => [{ value: "", label: t("type.all") }, ...TYPES.map((x) => ({ value: x, label: t(`type.${x}`) }))], [t]);
  return {
    type, setType, status, setStatus, search, setSearch, sort, setSort, typeOptions,
    rows: list.rows, loading: list.loading, loadError: list.error, retry: list.retry, paging: list.paging(t),
    picked, open, win, detail, detailError: detail.error ? errorKey(errorCode(detail.error)) : null, close, backToDetail, startAdd, startReverse,
    plan, setPlan, reason, setReason, month, busy, problem, addMonth, reverse,
    frozen: keys.frozen((w) => w === addKey),
  };
}
export type BusinessesState = ReturnType<typeof useBusinesses>;
